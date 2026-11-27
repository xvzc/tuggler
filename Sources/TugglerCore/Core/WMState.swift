public struct MonitorState: Equatable, Sendable {
    public var monitor: Monitor
    public var activeWorkspace: WorkspaceIndex?
    public var workspaceOrder: [WorkspaceIndex]

    public init(monitor: Monitor, activeWorkspace: WorkspaceIndex?, workspaceOrder: [WorkspaceIndex]) {
        self.monitor = monitor
        self.activeWorkspace = activeWorkspace
        self.workspaceOrder = workspaceOrder
    }
}

public struct Workspace: Equatable, Sendable {
    public var index: WorkspaceIndex
    public var monitor: MonitorID
    public var tree: BSPTree
    public var floating: [WindowID]  // insertion order
    public var presel: Presel?
    public var lastFocused: WindowID?
    public var lastFocusedTiled: WindowID?
    /// The workspace's windows in the order they last had focus, most recent last.
    public var focusHistory: [WindowID] = []

    public init(
        index: WorkspaceIndex, monitor: MonitorID, tree: BSPTree = BSPTree(), floating: [WindowID] = [],
        presel: Presel? = nil, lastFocused: WindowID? = nil, lastFocusedTiled: WindowID? = nil
    ) {
        self.index = index
        self.monitor = monitor
        self.tree = tree
        self.floating = floating
        self.presel = presel
        self.lastFocused = lastFocused
        self.lastFocusedTiled = lastFocusedTiled
    }
}

public enum WindowMode: Equatable, Sendable { case tiled, floating }

public enum WindowVisibility: Equatable, Sendable {
    case shown
    case parked(origin: Point, restore: Rect)
}

public struct ManagedWindow: Equatable, Sendable {
    public var info: WindowInfo
    public var workspace: WorkspaceIndex
    public var mode: WindowMode
    public var isWMFullscreen: Bool
    public var isMinimized: Bool
    public var isNativeFullscreen: Bool
    public var floatingFrame: UnitRect?  // relative to monitor.frame
    public var lastRequested: Rect?
    public var lastObserved: Rect
    public var visibility: WindowVisibility
    /// Re-applies of the target frame still allowed after external changes; reset with each new target and
    /// whenever the window is seen settled at its target.
    var reapplyBudget = WMCore.reapplyBudget
    /// Where the write of `lastRequested` stands; decides whether frame reports and the read-back are trusted.
    var frameWrite = FrameWrite.settled
    /// The frame the window system last reported for the window (frame report, read-back, or adoption),
    /// whether or not tuggler adopted it.
    var reportedFrame: Rect
    /// The size of a parked window, as parked or last reported; its park origin and reveal depend on it.
    var parkedSize = Size(width: 0, height: 0)
    /// The park write of a window being parked is still on its way; on arrival the window is resized to its
    /// `restore` frame, where nobody sees it.
    var resizeOnArrival = false
    /// The size last requested for the parked window. An app that refuses it (a minimum size) is not asked
    /// again until the layout asks for another size.
    var parkResizeRequested: Size?

    public init(
        info: WindowInfo, workspace: WorkspaceIndex, mode: WindowMode, isWMFullscreen: Bool = false,
        isMinimized: Bool = false, isNativeFullscreen: Bool = false, floatingFrame: UnitRect? = nil,
        lastRequested: Rect? = nil, lastObserved: Rect, visibility: WindowVisibility = .shown
    ) {
        self.info = info
        self.workspace = workspace
        self.mode = mode
        self.isWMFullscreen = isWMFullscreen
        self.isMinimized = isMinimized
        self.isNativeFullscreen = isNativeFullscreen
        self.floatingFrame = floatingFrame
        self.lastRequested = lastRequested
        self.lastObserved = lastObserved
        self.visibility = visibility
        reportedFrame = lastObserved
    }
}

/// The progress of a shown window's latest frame write.
enum FrameWrite: Equatable, Sendable {
    /// No write awaits its read-back.
    case settled
    /// The write of `lastRequested` was emitted and its read-back has not arrived.
    case awaitingReadBack
    /// An external frame change was reported after the write was emitted, so its read-back is stale.
    case changedSinceWrite
}

public struct WMState: Equatable, Sendable {
    public var monitors: [MonitorID: MonitorState]
    public var workspaces: [WorkspaceIndex: Workspace]
    public var windows: [WindowID: ManagedWindow]
    public var ignored: Set<WindowID>
    public var focused: WindowID?

    public init(
        monitors: [MonitorID: MonitorState] = [:], workspaces: [WorkspaceIndex: Workspace] = [:],
        windows: [WindowID: ManagedWindow] = [:], ignored: Set<WindowID> = [], focused: WindowID? = nil
    ) {
        self.monitors = monitors
        self.workspaces = workspaces
        self.windows = windows
        self.ignored = ignored
        self.focused = focused
    }
}

extension WMState {
    /// The monitor holding the workspaces. Only the main monitor is managed in the MVP, and it is the only
    /// one with an active workspace.
    var managedMonitor: MonitorState? { monitors.values.first { $0.activeWorkspace != nil } }

    var activeWorkspace: WorkspaceIndex? { managedMonitor?.activeWorkspace }
}
