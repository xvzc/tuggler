import AppKit
import Synchronization
import TugglerCore

/// `WindowSystem` backed by the Accessibility API. Owns one `AppConnection` per regular app; all AX
/// work happens on those threads and only `Sendable` values come back to the main actor.
@MainActor
public final class AXWindowSystem: WindowSystem {
    private var onEvent: (@MainActor (WindowEvent) -> Void)?
    private var connections: [ProcessID: AppConnection] = [:]
    private var windowsByID: [WindowID: WindowInfo] = [:]
    private var notificationObservers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private let dumpsWindows = ProcessInfo.processInfo.environment["TUGGLER_DEBUG_DUMP"] == "1"

    public init() {}

    // MARK: - WindowSystem

    public func start(onEvent: @escaping @MainActor (WindowEvent) -> Void) {
        stop()
        self.onEvent = onEvent
        observeSystemNotifications()
        for app in NSWorkspace.shared.runningApplications where isObservable(app) {
            connect(app)
        }
    }

    public func stop() {
        for (center, token) in notificationObservers { center.removeObserver(token) }
        notificationObservers.removeAll()
        for connection in connections.values { connection.stop() }
        connections.removeAll()
        windowsByID.removeAll()
        onEvent = nil
    }

    public func currentMonitors() -> [Monitor] { Screens.monitors() }

    public func currentWindows() -> [WindowInfo] { Array(windowsByID.values) }

    public func perform(_ ops: [WindowOp]) {
        for (connection, connectionOps) in route(ops) { connection.enqueue(connectionOps) }
    }

    /// Activating tuggler's own process through AX first: plain `activate()` may be refused under cooperative
    /// activation.
    public func focusSelf() {
        let error = AXUIElementCreateApplication(ownPID).setBool(kAXFrontmostAttribute, true)
        if dumpsWindows { axLog.info("focusSelf AX result=\(error.rawValue)") }
        guard error != .success else { return }
        axLog.warning("AX frontmost failed for tuggler itself (\(error.rawValue)); falling back to activate()")
        NSApplication.shared.activate()
    }

    @discardableResult
    public func performSync(_ ops: [WindowOp], deadline: Duration) -> Int {
        let completed = CompletionCounter()
        let finished = DispatchGroup()
        for (connection, connectionOps) in route(ops) {
            finished.enter()
            connection.runNow(
                connectionOps,
                onOpCompleted: { completed.increment() },
                onFinished: { finished.leave() }
            )
        }
        let (seconds, attoseconds) = deadline.components
        let milliseconds = Int(seconds) * 1000 + Int(attoseconds / 1_000_000_000_000_000)
        _ = finished.wait(timeout: .now() + .milliseconds(milliseconds))
        return completed.value
    }

    // MARK: - Routing

    /// Groups ops by owning app. Ops for windows the system does not know are dropped.
    private func route(_ ops: [WindowOp]) -> [(AppConnection, [WindowOp])] {
        var grouped: [ProcessID: [WindowOp]] = [:]
        for op in ops {
            guard let pid = windowsByID[op.windowID]?.pid else { continue }
            grouped[pid, default: []].append(op)
        }
        return grouped.compactMap { pid, ops in connections[pid].map { ($0, ops) } }
    }

    // MARK: - Apps

    private func isObservable(_ app: NSRunningApplication) -> Bool {
        app.activationPolicy == .regular && app.processIdentifier != ownPID && !app.isTerminated
    }

    private func connect(_ app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard connections[pid] == nil else { return }
        let connection = AppConnection(
            app: AppInfo(pid: pid, bundleID: app.bundleIdentifier, name: app.localizedName),
            emit: { [weak self] connection, event in
                // Per-source FIFO; `assumeIsolated` is valid because the block runs on the main queue.
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.deliver(event, from: connection) } }
            },
            activateFallback: { pid in
                DispatchQueue.main.async { _ = NSRunningApplication(processIdentifier: pid)?.activate() }
            },
            onSetupFailed: { [weak self] connection in
                // Release the thread and let the next activation reconnect.
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.connections[connection.app.pid] === connection else { return }
                        self.connections[connection.app.pid] = nil
                        connection.stop()
                    }
                }
            }
        )
        connections[pid] = connection
        connection.start()
    }

    private func observeSystemNotifications() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        func observe(
            _ center: NotificationCenter, _ name: Notification.Name,
            _ handler: @escaping @MainActor (Notification) -> Void
        ) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { note in
                // Delivered on the main queue, so the notification never leaves the main thread.
                nonisolated(unsafe) let note = note
                MainActor.assumeIsolated { handler(note) }
            }
            notificationObservers.append((center, token))
        }
        observe(workspaceCenter, NSWorkspace.didLaunchApplicationNotification) { [weak self] note in
            guard let app = Self.application(in: note), let self, self.isObservable(app) else { return }
            self.connect(app)
        }
        observe(workspaceCenter, NSWorkspace.didTerminateApplicationNotification) { [weak self] note in
            guard let pid = Self.application(in: note)?.processIdentifier else { return }
            self?.disconnect(pid: pid)
        }
        observe(workspaceCenter, NSWorkspace.didActivateApplicationNotification) { [weak self] note in
            guard let app = Self.application(in: note), let self else { return }
            // Covers apps that became `.regular` after launch.
            if self.connections[app.processIdentifier] == nil, self.isObservable(app) { self.connect(app) }
            if let connection = self.connections[app.processIdentifier] {
                connection.reportFocusedWindow()
            } else {
                // An app tuggler does not manage (including tuggler itself) is frontmost: no window has focus.
                self.deliver(.windowFocused(nil))
            }
        }
        observe(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] _ in
            guard let self else { return }
            self.deliver(.monitorsChanged(self.currentMonitors()))
        }
    }

    private static func application(in note: Notification) -> NSRunningApplication? {
        note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    }

    private func disconnect(pid: ProcessID) {
        guard let connection = connections.removeValue(forKey: pid) else { return }
        connection.stop()
        deliver(.appTerminated(pid))
    }

    // MARK: - Event delivery

    /// Event summary for `TUGGLER_DEBUG_DUMP`, without window titles.
    private static func debugDescription(_ event: WindowEvent) -> String {
        switch event {
        case .appLaunched(let app, let windows): "appLaunched pid=\(app.pid) windows=\(windows.map(\.id))"
        case .windowCreated(let info):
            "windowCreated \(info.id) pid=\(info.pid) \(info.bundleID ?? "?") frame=\(info.frame) "
                + "role=\(info.traits.role ?? "?") subrole=\(info.traits.subrole ?? "?")"
        case .windowTitleChanged(let id, _): "windowTitleChanged \(id)"
        default: String(describing: event)
        }
    }

    /// Forwards a connection's event unless that connection was disconnected or replaced meanwhile.
    private func deliver(_ event: WindowEvent, from connection: AppConnection) {
        guard connections[connection.app.pid] === connection else { return }
        deliver(event)
    }

    /// Updates the `currentWindows()` cache, then forwards the event.
    private func deliver(_ event: WindowEvent) {
        guard let onEvent else { return }
        if dumpsWindows { axLog.info("event \(Self.debugDescription(event), privacy: .public)") }
        switch event {
        case .appLaunched(_, let windows):
            for window in windows { windowsByID[window.id] = window }
            if dumpsWindows {
                for window in windows {
                    axLog.info("window \(window.id) pid=\(window.pid) \(window.bundleID ?? "?", privacy: .public) role=\(window.traits.role ?? "?", privacy: .public) subrole=\(window.traits.subrole ?? "?", privacy: .public) \(window.title, privacy: .private)")
                }
            }
        case .appTerminated(let pid):
            windowsByID = windowsByID.filter { $0.value.pid != pid }
        case .windowCreated(let info):
            windowsByID[info.id] = info
        case .windowDestroyed(let id):
            windowsByID[id] = nil
        case .windowMinimized(let id, let minimized):
            windowsByID[id]?.isMinimized = minimized
        case .windowFrameChanged(let id, let frame):
            windowsByID[id]?.frame = frame
        case .windowTitleChanged(let id, let title):
            windowsByID[id]?.title = title
        case .windowNativeFullscreenChanged(let id, let isFullscreen):
            windowsByID[id]?.isNativeFullscreen = isFullscreen
        case .frameApplied(let id, _, let actual):
            if let actual { windowsByID[id]?.frame = actual }
        case .monitorsChanged, .windowFocused:
            break
        }
        onEvent(event)
    }
}

/// Counts completed ops from several connection threads; read once when `performSync` stops waiting.
private final class CompletionCounter: Sendable {
    private let count = Mutex(0)
    func increment() { count.withLock { $0 += 1 } }
    var value: Int { count.withLock { $0 } }
}
