public enum WindowEvent: Equatable, Sendable {
    case monitorsChanged([Monitor])
    case appLaunched(AppInfo, windows: [WindowInfo])  // emitted after observer setup + enumeration
    case appTerminated(ProcessID)
    case windowCreated(WindowInfo)
    case windowDestroyed(WindowID)
    case windowFocused(WindowID?)                      // focused window of frontmost app
    case windowMinimized(WindowID, Bool)
    case windowFrameChanged(WindowID, Rect)            // moved or resized
    case windowTitleChanged(WindowID, String)
    case windowNativeFullscreenChanged(WindowID, Bool)
    case frameApplied(WindowID, requested: Rect, actual: Rect?)  // actual nil => write failed
}

public enum WindowOp: Equatable, Sendable {
    case setFrame(WindowID, Rect)
    case setPosition(WindowID, Point)
    case focus(WindowID)
    case close(WindowID)
}

@MainActor public protocol WindowSystem: AnyObject {
    func start(onEvent: @escaping @MainActor (WindowEvent) -> Void)  // enumerates running apps first
    func stop()
    func currentMonitors() -> [Monitor]
    func currentWindows() -> [WindowInfo]                            // last known, for recovery
    func perform(_ ops: [WindowOp])                                  // non-blocking; coalesced per window
    func focusSelf()                                                 // makes tile itself frontmost
    @discardableResult func performSync(_ ops: [WindowOp], deadline: Duration) -> Int  // completed count
}
