import ApplicationServices
import Foundation
import TugglerCore

/// One observed application: a dedicated thread running a CFRunLoop that owns every AX object of the app.
///
/// Thread-confinement invariant: `appElement`, `observer`, `windows`, `fullscreen`, `pendingFrameOps`,
/// `pendingFocus` and `drainScheduled` are touched only on this connection's thread. The main thread
/// reaches them solely through `submit`, passing `Sendable` values (WindowID, Rect, WindowOp). This is
/// what makes `@unchecked Sendable` sound. A hung app blocks only its own thread.
final class AppConnection: @unchecked Sendable {
    private static let messagingTimeout: Float = 1.0
    // Exponential backoff, ~30s in total: slow starters (Electron, Xcode, JetBrains) must still be managed.
    private static let setupRetryDelays: [TimeInterval] = [0.5, 1, 2, 4, 8, 15]
    // A drag streams moved/resized notifications; report the frame once the stream pauses.
    private static let frameChangeDebounce: TimeInterval = 0.15
    // A window moved or resized while the left button is held is the user dragging it or its edge: report it
    // at this pace instead, so the layout follows live.
    private static let liveDragInterval: TimeInterval = 0.05
    /// Step interval of frame animations; each step is as many AX writes as the app answers in time.
    private static let animationStepInterval: TimeInterval = 1.0 / 120
    private static let fullscreenRecheckDelay: TimeInterval = 1.0
    private static let attributeRetryDelay: TimeInterval = 0.05
    private static let attributeRetryCount = 2

    let app: AppInfo
    /// Receives the emitting connection so the receiver can drop events from a disconnected one.
    private let emit: @Sendable (AppConnection, WindowEvent) -> Void
    private let activateFallback: @Sendable (ProcessID) -> Void
    private let onSetupFailed: @Sendable (AppConnection) -> Void

    // Written once on the connection thread before `ready` is signaled; read after waiting on it.
    private var runLoop: CFRunLoop!
    private let ready = DispatchSemaphore(value: 0)

    // Connection-thread-only state.
    private var appElement: AXUIElement!
    private var observer: AXObserver?
    private var windows: [WindowID: AXUIElement] = [:]
    private var fullscreen: [WindowID: Bool] = [:]
    private var frameChangeTimers: [WindowID: CFRunLoopTimer] = [:]
    /// Windows whose pending frame report is paced by `liveDragInterval` rather than debounced.
    private var liveFrameChanges: Set<WindowID> = []
    private var fullscreenRecheckTimers: [WindowID: CFRunLoopTimer] = [:]
    private var pendingFrameOps: [WindowID: WindowOp] = [:]
    /// Windows easing into place, all stepped by one timer.
    private var animations: [WindowID: FrameAnimation] = [:]
    private var animationTimer: CFRunLoopTimer?
    private var pendingFocus: WindowID?
    private var pendingCloses: [WindowID] = []
    private var drainScheduled = false
    private var stopped = false
    /// True once `.appLaunched` is emitted; no other window event is emitted before it.
    private var announced = false

    init(
        app: AppInfo,
        emit: @escaping @Sendable (AppConnection, WindowEvent) -> Void,
        activateFallback: @escaping @Sendable (ProcessID) -> Void,
        onSetupFailed: @escaping @Sendable (AppConnection) -> Void
    ) {
        self.app = app
        self.emit = emit
        self.activateFallback = activateFallback
        self.onSetupFailed = onSetupFailed
    }

    // MARK: - Main-thread API (non-blocking, Sendable arguments only)

    /// Spawns the thread, then observes the app and emits `.appLaunched` once windows are enumerated.
    func start() {
        let thread = Thread { [self] in
            runLoop = CFRunLoopGetCurrent()
            // A run loop with no sources returns from CFRunLoopRun immediately; keep it alive.
            let keepAlive = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + 1e9, 0, 0, 0) { _ in }
            CFRunLoopAddTimer(runLoop, keepAlive, .defaultMode)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "tuggler.ax.\(app.pid)"
        thread.start()
        ready.wait()
        submit { [self] in
            appElement = AXUIElementCreateApplication(app.pid)
            AXUIElementSetMessagingTimeout(appElement, Self.messagingTimeout)
            attemptSetup(attempt: 0)
        }
    }

    func stop() {
        submit { [self] in
            stopped = true
            if let observer {
                CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer), .defaultMode)
            }
            observer = nil
            windows.removeAll()
            for timer in frameChangeTimers.values { CFRunLoopTimerInvalidate(timer) }
            frameChangeTimers.removeAll()
            liveFrameChanges.removeAll()
            animations.removeAll()
            stopAnimationTimer()
            for timer in fullscreenRecheckTimers.values { CFRunLoopTimerInvalidate(timer) }
            fullscreenRecheckTimers.removeAll()
            CFRunLoopStop(CFRunLoopGetCurrent())
        }
    }

    /// Queues ops. A newer frame op replaces an older one for the same window that has not run yet.
    /// Focus is tracked separately so it never discards a pending frame write; the last focus wins.
    func enqueue(_ ops: [WindowOp]) {
        submit { [self] in
            for op in ops {
                switch op {
                case .setFrame(let id, _), .animateFrame(let id, _, _, _), .setPosition(let id, _), .animatePosition(let id, _, _, _),
                    .setFrameThrough(let id, _, _):
                    pendingFrameOps[id] = op
                case .focus(let id): pendingFocus = id
                case .close(let id): pendingCloses.append(id)
                }
            }
            scheduleDrain()
        }
    }

    /// Runs ops immediately (shutdown/pause), bypassing coalescing and without `.frameApplied` events.
    /// `onOpCompleted` fires per op that ran; `onFinished` fires once after the last one.
    func runNow(
        _ ops: [WindowOp],
        onOpCompleted: @escaping @Sendable () -> Void,
        onFinished: @escaping @Sendable () -> Void
    ) {
        submit { [self] in
            for op in ops {
                pendingFrameOps[op.windowID] = nil
                if execute(op, reportFrame: false) { onOpCompleted() }
            }
            onFinished()
        }
    }

    /// Emits `.windowFocused` for this app's focused window (used when the app becomes active).
    func reportFocusedWindow() {
        submit { [self] in
            guard !stopped, announced else { return }
            reportFocus()
        }
    }

    // MARK: - Run loop plumbing

    private func submit(_ block: @escaping @Sendable () -> Void) {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue, block)
        CFRunLoopWakeUp(runLoop)
    }

    private func send(_ event: WindowEvent) { emit(self, event) }

    /// A pending live report is kept, since it reads the frame when it fires; anything else restarts the
    /// debounce, or starts a live report while the left button is held.
    private func scheduleFrameChange(_ id: WindowID) {
        if !liveFrameChanges.contains(id) {
            if let timer = frameChangeTimers.removeValue(forKey: id) { CFRunLoopTimerInvalidate(timer) }
            let isLive = CGEventSource.buttonState(.combinedSessionState, button: .left)
            if isLive { liveFrameChanges.insert(id) }
            frameChangeTimers[id] = after(isLive ? Self.liveDragInterval : Self.frameChangeDebounce) { [self] in
                frameChangeTimers[id] = nil
                liveFrameChanges.remove(id)
                guard !stopped, let frame = windows[id]?.frame else { return }
                checkFullscreen(id)
                send(.windowFrameChanged(id, frame))
            }
        }
        // The fullscreen attribute flips only when the transition animation ends, which can be after the
        // last resize notification.
        if let timer = fullscreenRecheckTimers[id] { CFRunLoopTimerInvalidate(timer) }
        fullscreenRecheckTimers[id] = after(Self.fullscreenRecheckDelay) { [self] in
            fullscreenRecheckTimers[id] = nil
            guard !stopped else { return }
            checkFullscreen(id)
        }
    }

    /// Reports a change of the window's native fullscreen state. There is no fullscreen notification.
    private func checkFullscreen(_ id: WindowID) {
        guard let element = windows[id] else { return }
        let isFullscreen = element.bool(axFullScreenAttribute) ?? false
        if fullscreen[id] != isFullscreen {
            fullscreen[id] = isFullscreen
            send(.windowNativeFullscreenChanged(id, isFullscreen))
        }
    }

    private func cancelFrameChange(_ id: WindowID) {
        if let timer = frameChangeTimers.removeValue(forKey: id) { CFRunLoopTimerInvalidate(timer) }
        liveFrameChanges.remove(id)
        if let timer = fullscreenRecheckTimers.removeValue(forKey: id) { CFRunLoopTimerInvalidate(timer) }
    }

    /// Connection thread only.
    @discardableResult
    private func after(_ delay: TimeInterval, _ block: @escaping @Sendable () -> Void) -> CFRunLoopTimer {
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + delay, 0, 0, 0) { _ in block() }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .defaultMode)
        return timer!
    }

    // MARK: - Setup and enumeration (connection thread)

    private func attemptSetup(attempt: Int) {
        guard !stopped else { return }
        if observeApp(), let existing = appElement.elements(kAXWindowsAttribute) {
            let infos = existing.compactMap(register)
            announced = true
            send(.appLaunched(app, windows: infos))
            // Focus changes seen during retries were suppressed; report the current one now.
            if appElement.bool(kAXFrontmostAttribute) == true { reportFocus() }
            return
        }
        if attempt < Self.setupRetryDelays.count {
            after(Self.setupRetryDelays[attempt]) { [self] in attemptSetup(attempt: attempt + 1) }
        } else {
            axLog.error("AX setup failed for pid \(self.app.pid) (\(self.app.bundleID ?? "?", privacy: .public))")
            onSetupFailed(self)
        }
    }

    private func observeApp() -> Bool {
        if observer == nil {
            var created: AXObserver?
            guard AXObserverCreate(app.pid, axObserverCallback, &created) == .success, let created else { return false }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(created), .defaultMode)
            observer = created
        }
        return [kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification].allSatisfy {
            addNotification($0, to: appElement)
        }
    }

    @discardableResult
    private func addNotification(_ name: String, to element: AXUIElement) -> Bool {
        guard let observer else { return false }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let error = AXObserverAddNotification(observer, element, name as CFString, refcon)
        return error == .success || error == .notificationAlreadyRegistered
    }

    /// Starts tracking a window. Returns nil if it has no usable window ID or is already tracked.
    private func register(_ element: AXUIElement) -> WindowInfo? {
        guard let id = element.windowID, windows[id] == nil else { return nil }
        var traits = element.windowTraits()
        // Some apps (Electron) create windows before role/subrole settle.
        for _ in 0..<Self.attributeRetryCount where traits.role == nil || traits.subrole == nil {
            Thread.sleep(forTimeInterval: Self.attributeRetryDelay)
            traits = element.windowTraits()
        }
        guard let frame = element.frame else { return nil }
        let isFullscreen = element.bool(axFullScreenAttribute) ?? false
        windows[id] = element
        fullscreen[id] = isFullscreen
        for name in [
            kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification,
            kAXWindowDeminiaturizedNotification, kAXWindowMovedNotification,
            kAXWindowResizedNotification, kAXTitleChangedNotification,
        ] {
            addNotification(name, to: element)
        }
        return WindowInfo(
            id: id, pid: app.pid, bundleID: app.bundleID, appName: app.name,
            title: element.string(kAXTitleAttribute) ?? "", frame: frame, traits: traits,
            isMinimized: element.bool(kAXMinimizedAttribute) ?? false, isNativeFullscreen: isFullscreen
        )
    }

    // MARK: - Notifications (connection thread)

    fileprivate func handle(notification name: String, element: AXUIElement) {
        guard !stopped, announced else { return }
        switch name {
        case kAXWindowCreatedNotification:
            if let info = register(element) { send(.windowCreated(info)) }
        case kAXUIElementDestroyedNotification:
            // The element is already dead, so its window ID cannot be read; match by identity. A window already
            // reported destroyed by `reportDestroyedWindows` is no longer tracked, so it is not reported twice.
            if let id = windows.first(where: { CFEqual($0.value, element) })?.key { forget(id) }
        case kAXFocusedWindowChangedNotification:
            // Only the frontmost app's focus is reported; background apps change focus silently.
            guard appElement.bool(kAXFrontmostAttribute) == true else { return }
            reportDestroyedWindows()
            reportFocus()
        case kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification:
            if let id = trackedID(element) {
                send(.windowMinimized(id, name == kAXWindowMiniaturizedNotification))
            }
        case kAXWindowMovedNotification, kAXWindowResizedNotification:
            // tuggler's own animation steps; the arrival is reported as `.frameApplied`.
            guard let id = trackedID(element), animations[id] == nil else { return }
            // Entering or leaving fullscreen resizes the window; it is checked now and again later.
            checkFullscreen(id)
            scheduleFrameChange(id)
        case kAXTitleChangedNotification:
            if let id = trackedID(element) { send(.windowTitleChanged(id, element.string(kAXTitleAttribute) ?? "")) }
        default:
            break
        }
    }

    /// Emits `.windowFocused` for the focused window, announcing it first if it is not yet tracked.
    private func reportFocus() {
        guard let window = appElement.element(kAXFocusedWindowAttribute), let id = window.windowID else {
            send(.windowFocused(nil))
            return
        }
        if windows[id] == nil {
            guard let info = register(window) else { return }
            send(.windowCreated(info))
        }
        send(.windowFocused(id))
    }

    /// Closing the focused window posts the focus change to its sibling before the closed window's destroyed
    /// notification. Reported in that order, the sibling's focus looks like the user's choice and can switch
    /// workspaces; so windows already gone are reported destroyed first. By the time an AX read is answered
    /// the app has finished the close, so the closed window's element is already invalid.
    private func reportDestroyedWindows() {
        for (id, element) in windows.sorted(by: { $0.key < $1.key }) where element.isDestroyed {
            forget(id)
        }
    }

    private func forget(_ id: WindowID) {
        windows[id] = nil
        cancelFrameChange(id)
        fullscreen[id] = nil
        pendingFrameOps[id] = nil
        animations[id] = nil
        send(.windowDestroyed(id))
    }

    private func trackedID(_ element: AXUIElement) -> WindowID? {
        guard let id = element.windowID, windows[id] != nil else { return nil }
        return id
    }

    // MARK: - Coalesced writes (connection thread)

    private func scheduleDrain() {
        guard !drainScheduled else { return }
        drainScheduled = true
        // Queued behind any already-submitted enqueue blocks, so their ops coalesce first.
        submit { [self] in drain() }
    }

    private func drain() {
        drainScheduled = false
        let frameOps = pendingFrameOps
        let focus = pendingFocus
        let closes = pendingCloses
        pendingFrameOps = [:]
        pendingFocus = nil
        pendingCloses = []
        for op in frameOps.values { execute(op, reportFrame: true) }
        if let focus { execute(.focus(focus), reportFrame: false) }
        for id in closes { execute(.close(id), reportFrame: false) }
    }

    /// Returns whether the op ran against a tracked window (not whether the app accepted it).
    @discardableResult
    private func execute(_ op: WindowOp, reportFrame: Bool) -> Bool {
        guard !stopped, let element = windows[op.windowID] else { return false }
        // Any newer write for the window supersedes its animation.
        if case .focus = op {} else if case .close = op {} else { animations[op.windowID] = nil }
        switch op {
        case .animateFrame(let id, let rect, let duration, let path):
            animate(id, element, to: rect, duration: duration, path: path, reportFrame: reportFrame)
        case .animatePosition(let id, let point, let duration, let path):
            guard let size = element.size else { return execute(.setPosition(id, point), reportFrame: reportFrame) }
            animate(
                id, element, to: Rect(origin: point, size: size), duration: duration, path: path,
                reportFrame: reportFrame)
        case .setFrame(let id, let rect):
            let actual = writeFrame(rect, to: element)
            if reportFrame { send(.frameApplied(id, requested: rect, actual: actual)) }
        case .setFrameThrough(let id, let rect, let through):
            let actual = withEnhancedUserInterfaceDisabled { () -> Rect? in
                var ok = element.setPosition(through) == .success
                ok = element.setSize(rect.size) == .success && ok
                ok = element.setPosition(rect.origin) == .success && ok
                return ok ? element.frame : nil
            }
            if reportFrame { send(.frameApplied(id, requested: rect, actual: actual)) }
        case .setPosition(let id, let point):
            let actual = writePosition(point, to: element)
            if reportFrame {
                let requested = Rect(origin: point, size: actual?.size ?? element.size ?? Size(width: 0, height: 0))
                send(.frameApplied(id, requested: requested, actual: actual))
            }
        case .focus:
            focus(element)
        case .close(let id):
            close(id, element)
        }
        return true
    }

    /// Presses the window's close button. Windows without one (e.g. WezTerm with
    /// `window_decorations = "RESIZE"`) get the app's Cmd+W menu item instead, but only while they are the
    /// app's focused window, since that item acts on the focused window. Like pressing Cmd+W, that may close
    /// a tab rather than the window.
    private func close(_ id: WindowID, _ window: AXUIElement) {
        if let button = window.element(kAXCloseButtonAttribute) {
            let error = AXUIElementPerformAction(button, kAXPressAction as CFString)
            if error != .success { axLog.warning("close: pressing window \(id)'s close button failed (\(error.rawValue))") }
            return
        }
        guard let focused = appElement.element(kAXFocusedWindowAttribute), CFEqual(focused, window) else {
            axLog.info("close: window \(id) has no close button and is not its app's focused window")
            return
        }
        guard let item = appElement.element(kAXMenuBarAttribute).flatMap({ Self.commandWMenuItem(in: $0, depth: 0) })
        else {
            axLog.info("close: window \(id) has no close button and its app has no Cmd+W menu item")
            return
        }
        let error = AXUIElementPerformAction(item, kAXPressAction as CFString)
        if error != .success { axLog.warning("close: pressing the Cmd+W menu item for window \(id) failed (\(error.rawValue))") }
    }

    /// The enabled menu item whose shortcut is plain Cmd+W, searched through the menu bar's menus.
    private static func commandWMenuItem(in element: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth < 4 else { return nil }
        for child in element.elements(kAXChildrenAttribute) ?? [] {
            if child.string(kAXRoleAttribute) == kAXMenuItemRole,
                child.string(kAXMenuItemCmdCharAttribute)?.uppercased() == "W",
                (child.copyAttribute(kAXMenuItemCmdModifiersAttribute) as? NSNumber)?.intValue == 0,
                child.bool(kAXEnabledAttribute) != false
            {
                return child
            }
            if let found = commandWMenuItem(in: child, depth: depth + 1) { return found }
        }
        return nil
    }

    // MARK: - Frame animations (connection thread)

    /// Starts easing the window to `rect`. Only queued writes animate; immediate ones (pause, shutdown) and
    /// windows already there jump.
    private func animate(
        _ id: WindowID, _ element: AXUIElement, to rect: Rect, duration: Double, path: AnimationPath,
        reportFrame: Bool
    ) {
        guard reportFrame, let from = element.frame, !from.isApproximatelyEqual(to: rect, tolerance: 0.5) else {
            let actual = writeFrame(rect, to: element)
            if reportFrame { send(.frameApplied(id, requested: rect, actual: actual)) }
            return
        }
        cancelFrameChange(id)
        animations[id] = FrameAnimation(
            from: from, to: rect, start: CFAbsoluteTimeGetCurrent(), duration: duration, path: path)
        startAnimationTimer()
    }

    private func startAnimationTimer() {
        guard animationTimer == nil else { return }
        let timer = CFRunLoopTimerCreateWithHandler(
            nil, CFAbsoluteTimeGetCurrent(), Self.animationStepInterval, 0, 0
        ) { [self] _ in stepAnimations() }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .defaultMode)
        animationTimer = timer
    }

    private func stopAnimationTimer() {
        if let timer = animationTimer { CFRunLoopTimerInvalidate(timer) }
        animationTimer = nil
    }

    /// Writes each animating window's frame for the current time. Steps the app answers slowly are simply
    /// skipped: the next step is computed from the clock, so the animation keeps its duration.
    private func stepAnimations() {
        guard !stopped else { return stopAnimationTimer() }
        let now = CFAbsoluteTimeGetCurrent()
        withEnhancedUserInterfaceDisabled {
            for (id, animation) in animations.sorted(by: { $0.key < $1.key }) {
                guard let element = windows[id] else {
                    animations[id] = nil
                    continue
                }
                let t = (now - animation.start) / animation.duration
                if t >= 1 {
                    animations[id] = nil
                    let actual = writeFrame(animation.to, to: element)
                    send(.frameApplied(id, requested: animation.to, actual: actual))
                } else {
                    let progress = Easing.expoOut(t)
                    let rect =
                        switch animation.path {
                        case .straight: Easing.interpolate(animation.from, animation.to, progress)
                        case .orbit: Easing.orbit(animation.from, animation.to, progress)
                        }
                    writeStep(rect, animation, element)
                }
            }
        }
        if animations.isEmpty { stopAnimationTimer() }
    }

    /// One intermediate frame, without read-backs. A move between equal sizes writes only the position.
    private func writeStep(_ rect: Rect, _ animation: FrameAnimation, _ element: AXUIElement) {
        let sameSize =
            abs(animation.from.width - animation.to.width) <= 0.5
            && abs(animation.from.height - animation.to.height) <= 0.5
        if !sameSize { _ = element.setSize(rect.size) }
        _ = element.setPosition(rect.origin)
    }

    /// Returns the read-back frame, or nil when a write or the read-back failed.
    private func writeFrame(_ rect: Rect, to window: AXUIElement) -> Rect? {
        withEnhancedUserInterfaceDisabled {
            var ok = true
            let current = window.size
            let sizeUnchanged = current.map {
                abs($0.width - rect.width) <= 0.5 && abs($0.height - rect.height) <= 0.5
            } ?? false
            if sizeUnchanged {
                ok = window.setPosition(rect.origin) == .success
            } else {
                // A narrower window is resized before it moves and a wider one after, so neither step shows
                // more of it than the end state does: a window parked off the left edge stays off screen.
                let narrower = current.map { rect.width < $0.width - 0.5 } ?? false
                if narrower {
                    ok = window.setSize(rect.size) == .success
                    ok = window.setPosition(rect.origin) == .success && ok
                } else {
                    ok = window.setPosition(rect.origin) == .success
                    ok = window.setSize(rect.size) == .success && ok
                }
                // Resizing can move the window (e.g. clamped against a screen edge); correct it.
                if let position = window.position, position != rect.origin {
                    ok = window.setPosition(rect.origin) == .success && ok
                }
            }
            return ok ? window.frame : nil
        }
    }

    private func writePosition(_ point: Point, to window: AXUIElement) -> Rect? {
        withEnhancedUserInterfaceDisabled {
            window.setPosition(point) == .success ? window.frame : nil
        }
    }

    /// Apps with `AXEnhancedUserInterface` animate or ignore AX resizes; switch it off around writes.
    private func withEnhancedUserInterfaceDisabled<T>(_ body: () -> T) -> T {
        let wasEnabled = appElement.bool(axEnhancedUserInterfaceAttribute) == true
        if wasEnabled { _ = appElement.setBool(axEnhancedUserInterfaceAttribute, false) }
        defer { if wasEnabled { _ = appElement.setBool(axEnhancedUserInterfaceAttribute, true) } }
        return body()
    }

    private func focus(_ window: AXUIElement) {
        let frontmost = appElement.setBool(kAXFrontmostAttribute, true) == .success
        _ = window.setBool(kAXMainAttribute, true)
        _ = AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        if !frontmost { activateFallback(app.pid) }
    }
}

/// C callback for every `AXObserver`; runs on the owning connection's thread. The connection stays
/// alive because its thread retains it until `stop()`.
private func axObserverCallback(
    _ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    Unmanaged<AppConnection>.fromOpaque(refcon).takeUnretainedValue()
        .handle(notification: notification as String, element: element)
}

/// A window easing from `from` to `to` over `duration` seconds from `start`.
private struct FrameAnimation {
    var from: Rect
    var to: Rect
    var start: CFAbsoluteTime
    var duration: Double
    var path: AnimationPath
}
