import ApplicationServices
import Dispatch
import Foundation
import Synchronization
import TugglerCore
import os

private let logger = Logger(subsystem: "io.github.xvzc.tuggler", category: "EventTap")

/// Owns a session event tap on a dedicated thread so a busy main thread cannot cause
/// `tapDisabledByTimeout`. The callback only does an O(1) keymap lookup under a mutex and hands
/// matched commands to the main thread. Left-button activity goes to the main thread as `PointerEvent`s; only a
/// press with the move modifiers looks up the window under the pointer, in the window server's list.
@MainActor
public final class EventTapService: KeymapSink, ClickGuardSink, WindowDragSink {
    /// Called on the main actor for every matched keybinding.
    public var onCommand: (@MainActor (Command) -> Void)?
    /// Called on the main actor for left-button activity. Of a press's drags only the latest pending point is
    /// delivered.
    public var onPointer: (@MainActor (PointerEvent) -> Void)?
    /// Called on the main actor for every event of a Dock trackpad swipe (Mission Control, App Exposé, Show
    /// Desktop, Spaces): true while it runs, false once it ends.
    public var onSystemGesture: (@MainActor (Bool) -> Void)?

    private let context: TapContext
    private var thread: Thread?
    private var retryTimer: Timer?

    public init() {
        context = TapContext()
        context.deliver = { [weak self] command in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.onCommand?(command) }
            }
        }
        context.deliverSystemGesture = { [weak self] active in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.onSystemGesture?(active) }
            }
        }
        context.deliverPointer = { [weak self] event, delay in
            let block: @Sendable () -> Void = {
                MainActor.assumeIsolated {
                    if let event = event() { self?.onPointer?(event) }
                }
            }
            // `async` keeps undelayed events in order with each other; `asyncAfter` alone does not promise that.
            if delay > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: block)
            } else {
                DispatchQueue.main.async(execute: block)
            }
        }
    }

    public func update(keymap: Keymap?, enabled: Bool) {
        context.state.withLock {
            $0.keymap = keymap
            $0.enabled = enabled && keymap != nil
        }
    }

    public func update(guardedRects: [Rect]) {
        context.state.withLock { $0.clickGuard.rects = guardedRects }
    }

    public func update(draggableWindows: Set<WindowID>) {
        context.state.withLock { $0.pointerGesture.draggable = draggableWindows }
    }

    public var isRunning: Bool { thread != nil }

    /// Creates the tap if it does not exist yet. When creation fails (Input Monitoring or
    /// Accessibility missing), requests Input Monitoring access and retries every 2 seconds.
    /// `onNeedsInputMonitoring` is called with `true` while waiting and `false` once running.
    public func start(onNeedsInputMonitoring: @escaping @MainActor (Bool) -> Void) {
        guard !isRunning else { return }
        if startTap() {
            onNeedsInputMonitoring(false)
            return
        }
        logger.error("Event tap creation failed; requesting Input Monitoring access")
        _ = CGRequestListenEventAccess()
        onNeedsInputMonitoring(true)
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.startTap() {
                    self.retryTimer?.invalidate()
                    self.retryTimer = nil
                    onNeedsInputMonitoring(false)
                } else {
                    _ = CGRequestListenEventAccess()
                }
            }
        }
    }

    public func stop() {
        retryTimer?.invalidate()
        retryTimer = nil
        guard thread != nil else { return }
        thread = nil
        context.stopRunLoop()
    }

    private func startTap() -> Bool {
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
            | mouseEventTypes.reduce(0) { $0 | (1 << $1.rawValue) }
            | (1 << DockGesture.eventType)
        let refcon = Unmanaged.passUnretained(context).toOpaque()
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: mask, callback: tapCallback, userInfo: refcon)
        else { return false }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            logger.error("Could not create run loop source for event tap")
            CFMachPortInvalidate(tap)
            return false
        }
        context.tap = tap
        let context = self.context
        let box = RunLoopSourceBox(source: source, tap: tap)
        let runLoopPublished = DispatchSemaphore(value: 0)
        let thread = Thread {
            let runLoop = CFRunLoopGetCurrent()
            context.runLoop = runLoop
            CFRunLoopAddSource(runLoop, box.source, .commonModes)
            CGEvent.tapEnable(tap: box.tap, enable: true)
            runLoopPublished.signal()
            CFRunLoopRun()
            CFRunLoopRemoveSource(runLoop, box.source, .commonModes)
            CGEvent.tapEnable(tap: box.tap, enable: false)
            CFMachPortInvalidate(box.tap)
        }
        thread.name = "tuggler.eventtap"
        thread.qualityOfService = Foundation.QualityOfService.userInteractive
        thread.start()
        // `stop()` needs the run loop, so do not return before the tap thread has published it.
        runLoopPublished.wait()
        self.thread = thread
        logger.info("Event tap started")
        return true
    }
}

private let mouseEventTypes: [CGEventType] = [
    .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged,
    .otherMouseDown, .otherMouseUp, .otherMouseDragged,
]

private struct RunLoopSourceBox: @unchecked Sendable {
    let source: CFRunLoopSource
    let tap: CFMachPort
}

/// How long after a passed-through release `.releaseSettled` follows. Longer than `AppConnection`'s frame
/// report debounce, so the reports of a resize that trail the release arrive first.
private let releaseSettleDelay = 0.4

private struct TapState {
    var keymap: Keymap?
    var enabled = false
    /// Key codes whose keyDown was swallowed; their keyUp is swallowed too.
    var swallowedKeyUps: Set<UInt16> = []
    /// Not gated by `enabled`: the rects are empty whenever the guard should not act.
    var clickGuard = ClickGuard()
    /// Not gated by `enabled` either: no window is draggable whenever moves should not start.
    var pointerGesture = PointerGesture()
    /// The latest drag of the current press not yet taken by the main thread; nil when no delivery is pending.
    /// One slot serves both kinds of press, since a press is either a window move or passed through.
    var pendingDrag: PointerEvent?
    /// Counts passed-through presses, so a `.releaseSettled` is dropped once a newer press began.
    var pressCount = 0
}

private struct TapHolder: @unchecked Sendable {
    var tap: CFMachPort?
}

private struct RunLoopHolder: @unchecked Sendable {
    var runLoop: CFRunLoop?
}

/// Shared between the main actor and the tap thread; every mutable field is lock-protected or
/// written before the tap thread can observe it.
private final class TapContext: @unchecked Sendable {
    let state = Mutex(TapState())
    private let tapHolder = Mutex(TapHolder())
    nonisolated(unsafe) var deliver: (@Sendable (Command) -> Void)?
    /// Builds the event on the main thread after the delay (seconds) and delivers it unless it is nil.
    nonisolated(unsafe) var deliverPointer: (@Sendable (@escaping @Sendable () -> PointerEvent?, Double) -> Void)?
    nonisolated(unsafe) var deliverSystemGesture: (@Sendable (Bool) -> Void)?
    private let runLoopHolder = Mutex(RunLoopHolder())

    var tap: CFMachPort? {
        get { tapHolder.withLock { $0.tap } }
        set { tapHolder.withLock { $0.tap = newValue } }
    }

    var runLoop: CFRunLoop? {
        get { runLoopHolder.withLock { $0.runLoop } }
        set { runLoopHolder.withLock { $0.runLoop = newValue } }
    }

    /// Also forgets pressed buttons; a window move or press in progress is reported as cancelled.
    func clearSwallowedKeyUps() {
        let wasPressed = state.withLock {
            $0.swallowedKeyUps.removeAll()
            $0.clickGuard.reset()
            $0.pendingDrag = nil
            return $0.pointerGesture.reset()
        }
        if wasPressed { deliverPointer?({ .cancelled }, 0) }
    }

    /// Cleared here rather than by the exiting thread so a later tap thread's run loop is never
    /// overwritten.
    func stopRunLoop() {
        runLoopHolder.withLock {
            if let runLoop = $0.runLoop {
                // Queued rather than a direct `CFRunLoopStop`: a stop issued before the thread
                // enters `CFRunLoopRun()` would be reset on entry and lost.
                CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
                    CFRunLoopStop(CFRunLoopGetCurrent())
                }
                CFRunLoopWakeUp(runLoop)
            }
            $0.runLoop = nil
        }
    }

    func handle(type: CGEventType, event: CGEvent) -> Bool {
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        switch type {
        case .keyDown:
            let modifiers = FlagMapping.modifiers(fromCGEventFlagsRawValue: event.flags.rawValue)
            let binding: KeyBinding? = state.withLock { state in
                let binding = state.enabled ? state.keymap?.match(keyCode: keyCode, modifiers: modifiers) : nil
                if let binding, !binding.passthrough {
                    state.swallowedKeyUps.insert(keyCode)
                } else {
                    // A passed-through keyDown owns its keyUp.
                    state.swallowedKeyUps.remove(keyCode)
                }
                return binding
            }
            guard let binding else { return false }
            // Autorepeat keyDowns re-run the command by design.
            deliver?(binding.command)
            return !binding.passthrough
        case .keyUp:
            return state.withLock { $0.swallowedKeyUps.remove(keyCode) != nil }
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp,
            .rightMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged:
            return handleMouse(type: type, location: event.location, flags: event.flags)
        default:
            // Observed only; never swallowed.
            if type.rawValue == DockGesture.eventType, let active = DockGesture.isActive(event) {
                deliverSystemGesture?(active)
            }
            return false
        }
    }

    private func handleMouse(type: CGEventType, location: CGPoint, flags: CGEventFlags) -> Bool {
        let phase: MousePhase
        let button: MouseButton
        switch type {
        case .leftMouseDown: (phase, button) = (.down, .left)
        case .leftMouseDragged: (phase, button) = (.dragged, .left)
        case .leftMouseUp: (phase, button) = (.up, .left)
        case .rightMouseDown: (phase, button) = (.down, .right)
        case .rightMouseDragged: (phase, button) = (.dragged, .right)
        case .rightMouseUp: (phase, button) = (.up, .right)
        case .otherMouseDown: (phase, button) = (.down, .other)
        case .otherMouseDragged: (phase, button) = (.dragged, .other)
        default: (phase, button) = (.up, .other)
        }
        let point = Point(x: location.x, y: location.y)
        let modifiers = FlagMapping.modifiers(fromCGEventFlagsRawValue: flags.rawValue)
        // Looked up outside the lock, and only when the press could start a move.
        let windowAtPointer =
            button == .left && phase == .down && PointerGesture.startsMove(modifiers)
                && state.withLock({ !$0.pointerGesture.draggable.isEmpty })
            ? Self.topmostWindow(at: point) : nil
        let (guarded, action, pressCount, schedulesDrag) = state.withLock {
            state -> (Bool, PointerGesture.Action, Int, Bool) in
            if state.clickGuard.shouldSwallow(phase, button: button, at: point) {
                return (true, .pass, state.pressCount, false)
            }
            guard button == .left else { return (false, .pass, state.pressCount, false) }
            let action = state.pointerGesture.handle(phase, modifiers: modifiers, windowAtPointer: windowAtPointer)
            var schedulesDrag = false
            switch action {
            case .pressed: state.pressCount += 1
            case .moveDragged, .dragged:
                schedulesDrag = state.pendingDrag == nil
                state.pendingDrag = action == .dragged ? .buttonDragged(to: point) : .moveDragged(to: point)
            // The release carries its own point; a drag still pending must not arrive after it.
            case .moveEnded, .released: state.pendingDrag = nil
            case .pass, .moveBegan: break
            }
            return (false, action, state.pressCount, schedulesDrag)
        }
        if guarded {
            if phase == .down { logger.info("Swallowed a click on a parked window") }
            return true
        }
        switch action {
        case .pass: break
        case .pressed: deliverPointer?({ .buttonPressed(at: point) }, 0)
        case .released:
            deliverPointer?({ .buttonReleased(at: point) }, 0)
            deliverPointer?(
                { [self] in state.withLock { $0.pressCount == pressCount } ? .releaseSettled : nil },
                releaseSettleDelay)
        case .moveBegan(let id): deliverPointer?({ .moveBegan(id, at: point) }, 0)
        case .moveDragged, .dragged:
            // Coalesced: one delivery is pending at a time, and it takes the latest drag.
            if schedulesDrag {
                deliverPointer?(
                    { [self] in
                        state.withLock { state in
                            defer { state.pendingDrag = nil }
                            return state.pendingDrag
                        }
                    }, 0)
            }
        case .moveEnded: deliverPointer?({ .moveEnded(at: point) }, 0)
        }
        return action.swallows
    }

    /// The frontmost normal-level window (other than tuggler's own) containing the point, from the window server's
    /// front-to-back list. Unlike the core's frames this knows the stacking order, and unlike an AX hit test it
    /// needs no app to answer, so it is safe on the tap thread. Windows above the normal level (panels, menus,
    /// overlays) are skipped, so they never block a move of the window below.
    private static func topmostWindow(at point: Point) -> WindowID? {
        guard
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                (info[kCGWindowOwnerPID as String] as? Int32) != ownPID,
                (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                let number = info[kCGWindowNumber as String] as? WindowID,
                let boundsDictionary = info[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDictionary as CFDictionary)
            else { continue }
            if bounds.contains(CGPoint(x: point.x, y: point.y)) { return number }
        }
        return nil
    }
}

private func tapCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let context = Unmanaged<TapContext>.fromOpaque(refcon).takeUnretainedValue()
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
        logger.error("Event tap disabled by system (\(type.rawValue)); re-enabling")
        // Key releases may have been lost while disabled, so stale entries must not swallow later keyUps.
        context.clearSwallowedKeyUps()
        if let tap = context.tap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    default:
        return context.handle(type: type, event: event) ? nil : Unmanaged.passUnretained(event)
    }
}
