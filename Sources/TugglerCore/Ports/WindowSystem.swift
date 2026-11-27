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
    /// Moves the window to the rect over `duration` seconds with `Easing.expoOut`, reporting `.frameApplied`
    /// once, on arrival.
    case animateFrame(WindowID, Rect, duration: Double, path: AnimationPath = .straight)
    case setPosition(WindowID, Point)
    /// Moves the window to `through`, resizes it there and moves it to the rect's origin, reporting
    /// `.frameApplied` for the rect once.
    case setFrameThrough(WindowID, Rect, through: Point)
    /// Like `animateFrame`, keeping the window's size.
    case animatePosition(WindowID, Point, duration: Double, path: AnimationPath = .straight)
    case focus(WindowID)
    case close(WindowID)
}

@MainActor public protocol WindowSystem: AnyObject {
    func start(onEvent: @escaping @MainActor (WindowEvent) -> Void)  // enumerates running apps first
    func stop()
    func currentMonitors() -> [Monitor]
    func currentWindows() -> [WindowInfo]                            // last known, for recovery
    func perform(_ ops: [WindowOp])                                  // non-blocking; coalesced per window
    func focusSelf()                                                 // makes tuggler itself frontmost
    @discardableResult func performSync(_ ops: [WindowOp], deadline: Duration) -> Int  // completed count
}
