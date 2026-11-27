public struct CoreConfig: Equatable, Sendable {
    public var layout: LayoutSettings
    public var rules: RuleSet
    public var border: BorderSettings
    /// The workspaces the config defines. The lowest one is active at startup; all ten workspaces exist
    /// regardless.
    public var definedWorkspaces: Set<WorkspaceIndex>

    public init(
        layout: LayoutSettings, rules: RuleSet, border: BorderSettings = .defaults,
        definedWorkspaces: Set<WorkspaceIndex> = Set(WorkspaceIndex.all)
    ) {
        self.layout = layout
        self.rules = rules
        self.border = border
        self.definedWorkspaces = definedWorkspaces
    }
}

public struct HiddenWindowRecord: Equatable, Sendable, Codable {
    public var windowID: WindowID
    public var pid: ProcessID
    public var bundleID: String?
    public var parkedOrigin: Point
    public var restoreFrame: Rect

    public init(windowID: WindowID, pid: ProcessID, bundleID: String?, parkedOrigin: Point, restoreFrame: Rect) {
        self.windowID = windowID
        self.pid = pid
        self.bundleID = bundleID
        self.parkedOrigin = parkedOrigin
        self.restoreFrame = restoreFrame
    }
}

public enum LogLevel: Sendable { case debug, info, warning, error }

public enum Effect: Equatable, Sendable {
    /// Moves and resizes a window. With `animated` it eases into place when `[animation]` is enabled.
    case setFrame(WindowID, Rect, animated: Bool = true)
    /// Moves a window keeping its size (parking). With `animated` it eases into place when `[animation]` is
    /// enabled.
    case setPosition(WindowID, Point, animated: Bool = true)
    /// Resizes a parked window out of sight: it jumps to `through`, a corner where it grows and shrinks off
    /// screen, is resized there, and jumps to the rect's origin. Never animated.
    case setParkedFrame(WindowID, Rect, through: Point)
    case focus(WindowID)
    case close(WindowID)  // press the window's close button; the app decides (e.g. a save prompt)
    case focusNone  // no managed window should have focus; make tuggler itself frontmost
    case preselPreview(Rect?)
    case exec(String)
    case selectInputSource(String)
    case persistHidden([HiddenWindowRecord])
    case reloadConfig
    case log(level: LogLevel, String)
}

/// What `windowFocused` remembers while it refuses focus that would leave the active workspace.
struct FocusHold: Sendable {
    /// The app of the last refused window. A focus report for another app is the user's own choice.
    var refusedPID: ProcessID?
}

public struct WMCore: Sendable {
    /// Layout targets closer than this to the last request are not written again.
    static let layoutTolerance = 0.5
    /// Frame reports this close to a requested or observed frame are our own writes echoing back.
    static let feedbackTolerance = 2.0
    /// How often a shown window's target is re-applied after external changes before tuggler gives up, until
    /// the window is seen at its target again.
    static let reapplyBudget = 1
    /// Points of a parked window left on screen.
    static let parkReveal = 1.0
    /// Points of an unparked floating window kept inside the visible frame.
    static let minimumVisibleFloating = 40.0

    public internal(set) var state: WMState
    var config: CoreConfig
    /// The parked set last sent with `.persistHidden`; nil until the first one, so the first reconcile
    /// always overwrites what a previous run left in the hidden-state file.
    var persistedHidden: [HiddenWindowRecord]?
    /// The rect last sent with `.preselPreview`.
    var shownPreselPreview: Rect?
    /// Frames put back by `recover` for windows not managed yet. They replace the parked frame a window is
    /// first reported with, because the restore write may not have landed when it is enumerated.
    var recoveredFrames: [WindowID: Rect] = [:]
    /// Newly created windows a rule placed on an inactive workspace (windows found by enumeration are not
    /// included). Focus reports for them do not switch workspaces; focus is handed back to the active
    /// workspace instead, so a new window opens on its workspace while the user stays (bspwm-like). A window
    /// leaves the set when its workspace becomes active or when some window outside the set gets focus;
    /// from then on focusing it (e.g. Cmd+Tab) switches as usual.
    var openedInBackground: Set<WindowID> = []
    /// Windows whose clamped park was already logged; apps clamp the same way on every park.
    var clampLogged: Set<WindowID> = []
    /// Set when tuggler picks the focus itself because the focused window vanished or the active workspace was
    /// left empty. It makes `windowFocused` refuse the one stray activation macOS makes after the frontmost
    /// app quits (see `FocusHold`). Cleared by any command, a workspace switch, and focus reports that show
    /// the user is somewhere else, including the picked window's own focus report.
    var focusHold: FocusHold?
    /// The left mouse button and the window resize or move it drives.
    var pointer = PointerState()

    public init(config: CoreConfig, monitors: [Monitor]) {
        self.config = config
        let main = Self.mainMonitor(among: monitors)
        state = WMState()
        for index in WorkspaceIndex.all {
            state.workspaces[index] = Workspace(index: index, monitor: main?.id ?? MonitorID(rawValue: 0))
        }
        setMonitors(monitors)
    }

    public mutating func handle(_ event: WindowEvent) -> [Effect] {
        switch event {
        case .monitorsChanged(let monitors): monitorsChanged(monitors)
        case .appLaunched(_, let windows): windowsAppeared(windows, areNew: false)
        case .appTerminated(let pid): appTerminated(pid)
        case .windowCreated(let info): windowsAppeared([info], areNew: true)
        case .windowDestroyed(let id): windowDestroyed(id)
        case .windowFocused(let id): windowFocused(id)
        case .windowMinimized(let id, let isMinimized): windowMinimized(id, isMinimized)
        case .windowFrameChanged(let id, let frame): windowFrameChanged(id, frame)
        case .windowTitleChanged(let id, let title): windowTitleChanged(id, title)
        case .windowNativeFullscreenChanged(let id, let isFullscreen): windowNativeFullscreenChanged(id, isFullscreen)
        case .frameApplied(let id, let requested, let actual): frameApplied(id, requested: requested, actual: actual)
        }
    }

    /// Windows moved by the mouse, or snapped into place when it lets go, follow it without animation.
    public mutating func handle(_ event: PointerEvent) -> [Effect] {
        pointerEffects(event).map(Self.unanimated)
    }

    private mutating func pointerEffects(_ event: PointerEvent) -> [Effect] {
        switch event {
        case .buttonPressed(let point): buttonPressed(at: point)
        case .buttonDragged(let point): buttonDragged(to: point)
        case .buttonReleased(let point): buttonReleased(at: point)
        case .releaseSettled: pointer.isPressed ? [] : endMouseResize() + endDropGrace()
        case .moveBegan(let id, let point): beginMove(id, at: point)
        case .moveDragged(let point): dragMove(to: point)
        case .moveEnded(let point): endMove(at: point)
        case .cancelled: cancelPointer()
        }
    }

    private static func unanimated(_ effect: Effect) -> Effect {
        switch effect {
        case .setFrame(let id, let rect, _): .setFrame(id, rect, animated: false)
        case .setPosition(let id, let point, _): .setPosition(id, point, animated: false)
        default: effect
        }
    }

    public mutating func perform(_ command: Command) -> [Effect] {
        focusHold = nil
        return switch command {
        case .workspace(let index): switchWorkspace(to: index, emitFocus: true)
        case .sendToWorkspace(let index, let follow): send(to: index, follow: follow)
        case .exec(let command): [.exec(command)]
        case .selectInputSource(let id): [.selectInputSource(id)]
        case .reloadConfig: [.reloadConfig]
        case .focus(let direction): focusNeighbor(direction)
        case .swap(let direction): swapWithNeighbor(direction)
        case .resize(let direction, let delta): resizeFocused(direction, delta: delta)
        case .presel(let direction, let ratio): preselFocused(direction, ratio: ratio)
        case .preselCancel: cancelPresel()
        case .rotate(let rotation): transformActiveTree { $0.rotate(rotation) }
        case .flip(let axis): transformActiveTree { $0.flip(axis) }
        case .balance: transformActiveTree { $0.balance() }
        case .toggleFloat: toggleFloat()
        case .toggleFullscreen: toggleFullscreen()
        case .close: state.focused.flatMap { state.windows[$0] != nil ? [.close($0)] : nil } ?? []
        }
    }

    /// Relayout with new settings. Every frame and park position is written again, so this also
    /// re-establishes the layout after the windows were moved behind tuggler's back (e.g. after a pause).
    public mutating func apply(config: CoreConfig) -> [Effect] {
        self.config = config
        return reconcile(reassert: true)
    }

    /// Unpark all (quit/pause).
    public func restoreAllEffects() -> [Effect] {
        restoreParkedEffects()
    }

    public mutating func recover(from records: [HiddenWindowRecord], current: [WindowInfo]) -> [Effect] {
        recoverParked(records, current: current)
    }

    // MARK: - Reconciliation

    /// Brings the windows in line with the active workspace after a state change: unparks the active
    /// workspace's windows, writes changed layout frames, persists the parked set, parks windows of
    /// inactive workspaces and updates the presel preview. With `reassert`, every frame, park position,
    /// the parked set and the preview are emitted even when unchanged, after adopting where the shown
    /// windows actually are (see `adoptObservedFrames`).
    mutating func reconcile(reassert: Bool = false) -> [Effect] {
        guard let monitor = state.managedMonitor, let active = monitor.activeWorkspace else { return [] }
        if reassert {
            adoptObservedFrames()
            for (id, window) in state.windows where window.visibility == .shown {
                state.windows[id]?.lastRequested = nil
            }
        }
        unparkWindows(of: active, on: monitor.monitor)
        var effects = layoutEffects(for: active, on: monitor.monitor)
        let parks = parkWindows(outside: active, reparking: reassert)
        // The parked set is persisted before the park writes, so a crash never strands an unrecorded window.
        effects += persistHiddenEffects(force: reassert)
        effects += parks
        effects += preselPreviewEffects(for: active, on: monitor.monitor, force: reassert)
        return effects
    }

    /// Forgets writes still awaiting a read-back, which may never come (writes are dropped while paused),
    /// and makes a floating window that was moved since its last request keep its observed frame.
    mutating func adoptObservedFrames() {
        guard let monitor = state.managedMonitor?.monitor else { return }
        for id in state.windows.keys {
            guard var window = state.windows[id], window.isLaidOut else { continue }
            window.frameWrite = .settled
            if window.mode == .floating && !window.isWMFullscreen, let requested = window.lastRequested,
                !requested.isApproximatelyEqual(to: window.lastObserved, tolerance: Self.feedbackTolerance)
            {
                window.lastRequested = window.lastObserved
                window.floatingFrame = UnitRect(window.lastObserved, in: monitor.frame)
            }
            state.windows[id] = window
        }
    }

    /// Emits `.setFrame` for every laid-out window of the workspace whose target moved since its last request.
    /// Parked, minimized and natively fullscreen windows are never written here, nor is a window being moved
    /// with the mouse (modifier or title-bar drag): it follows the pointer until released.
    private mutating func layoutEffects(for index: WorkspaceIndex, on monitor: Monitor) -> [Effect] {
        var effects: [Effect] = []
        for (id, target) in layoutTargets(of: index, on: monitor).sorted(by: { $0.key < $1.key }) {
            guard var window = state.windows[id], window.isLaidOut, id != pointer.move?.window,
                id != pointer.titleDragging
            else { continue }
            if let last = window.lastRequested, last.isApproximatelyEqual(to: target, tolerance: Self.layoutTolerance) {
                continue
            }
            window.lastRequested = target
            window.reapplyBudget = Self.reapplyBudget
            window.frameWrite = .awaitingReadBack
            state.windows[id] = window
            // Windows following the mouse (a resize the layout follows) must keep up with it.
            effects.append(.setFrame(id, target, animated: !isPointerGestureActive))
        }
        return effects
    }

    /// Target frames of the workspace's tiled leaves, WM-fullscreen windows and floating windows.
    func layoutTargets(of index: WorkspaceIndex, on monitor: Monitor) -> [WindowID: Rect] {
        guard let workspace = state.workspaces[index] else { return [:] }
        var targets = tiledFrames(of: workspace.tree, on: monitor)
        for id in workspace.floating {
            if let unit = state.windows[id]?.floatingFrame { targets[id] = unit.denormalized(in: monitor.frame) }
        }
        for id in targets.keys where state.windows[id]?.isWMFullscreen == true {
            targets[id] = monitor.visibleFrame
        }
        return targets
    }

    func tiledFrames(of tree: BSPTree, on monitor: Monitor) -> [WindowID: Rect] {
        let area = LayoutEngine.tilingArea(visibleFrame: monitor.visibleFrame, padding: config.layout.padding)
        return LayoutEngine.frames(for: tree, in: area, gap: config.layout.windowGap)
    }

    private mutating func preselPreviewEffects(
        for index: WorkspaceIndex, on monitor: Monitor, force: Bool
    ) -> [Effect] {
        var preview: Rect?
        if let workspace = state.workspaces[index], let presel = workspace.presel,
            let leafRect = tiledFrames(of: workspace.tree, on: monitor)[presel.target]
        {
            preview = LayoutEngine.preselPreview(
                leafRect: leafRect, presel: presel, defaultRatio: config.layout.splitRatio,
                gap: config.layout.windowGap)
        }
        guard force || preview != shownPreselPreview else { return [] }
        shownPreselPreview = preview
        return [.preselPreview(preview)]
    }

    // MARK: - Monitors

    /// All workspaces are bound to the main monitor; the active workspace survives monitor changes.
    mutating func setMonitors(_ monitors: [Monitor]) {
        guard let main = Self.mainMonitor(among: monitors) else { return }
        let active = state.activeWorkspace ?? config.definedWorkspaces.min() ?? WorkspaceIndex.all[0]
        state.monitors = Dictionary(
            monitors.map { monitor in
                let isManaged = monitor.id == main.id
                return (
                    monitor.id,
                    MonitorState(
                        monitor: monitor, activeWorkspace: isManaged ? active : nil,
                        workspaceOrder: isManaged ? WorkspaceIndex.all : [])
                )
            },
            uniquingKeysWith: { first, _ in first })
        for index in WorkspaceIndex.all {
            state.workspaces[index]?.monitor = main.id
        }
    }

    private static func mainMonitor(among monitors: [Monitor]) -> Monitor? {
        monitors.first(where: \.isMain) ?? monitors.first
    }
}

extension ManagedWindow {
    /// Whether the window takes part in layout writes when its workspace is active.
    var isLaidOut: Bool { visibility == .shown && !isMinimized && !isNativeFullscreen }

    /// Whether the window is on screen in some form that parking would move (not minimized or in a native
    /// fullscreen space).
    var isParkable: Bool { !isMinimized && !isNativeFullscreen }
}
