import TugglerConfig
import TugglerCore

/// Glue between the ports and the pure `WMCore`: feeds events and commands in, turns the returned effects
/// into port calls, and owns pause, config apply, crash recovery and shutdown.
@MainActor public final class WMController {
    /// Longest a blocking restore (pause, shutdown) may take.
    private static let restoreDeadline = Duration.seconds(2)

    private let windowSystem: WindowSystem
    private let overlay: OverlayPresenting
    private let border: BorderPresenting
    private let shell: ShellRunning
    private let inputSource: InputSourceSelecting
    private let hiddenStore: HiddenStateStoring
    private let keymapSink: KeymapSink
    private let clickGuardSink: ClickGuardSink
    private let windowDragSink: WindowDragSink
    private let logger: @Sendable (LogLevel, String) -> Void

    private var core: WMCore
    private var config: TugglerConfig
    private var isPaused = false
    private var isShutDown = false
    private var lastStatus: ControllerStatus?
    private var lastGuardedRects: [Rect]?
    private var lastDraggableWindows: Set<WindowID>?

    /// Records of a previous run whose app has not reported its windows yet. Each app's records are used
    /// when its `.appLaunched` arrives.
    private var pendingRecovery: [HiddenWindowRecord] = []
    /// The parked set the core last asked to persist.
    private var coreHidden: [HiddenWindowRecord] = []
    /// Windows moved into a parking corner, so the move that brings each back takes the parking orbit too.
    private var parkedByPosition: Set<WindowID> = []

    public private(set) var lastConfigError: ConfigErrorList? {
        didSet { notifyStatusIfChanged() }
    }

    public var onStatusChange: (@MainActor (ControllerStatus) -> Void)?

    /// Called for the `reload` command. The controller does not own file IO, so the app target re-reads the
    /// config and passes the result to `applyConfig`.
    public var onReloadRequested: (@MainActor () -> Void)?

    public init(
        windowSystem: WindowSystem, overlay: OverlayPresenting, border: BorderPresenting, shell: ShellRunning,
        inputSource: InputSourceSelecting, hiddenStore: HiddenStateStoring, keymapSink: KeymapSink,
        clickGuardSink: ClickGuardSink, windowDragSink: WindowDragSink, config: TugglerConfig,
        logger: @escaping @Sendable (LogLevel, String) -> Void
    ) {
        self.windowSystem = windowSystem
        self.overlay = overlay
        self.border = border
        self.shell = shell
        self.inputSource = inputSource
        self.hiddenStore = hiddenStore
        self.keymapSink = keymapSink
        self.clickGuardSink = clickGuardSink
        self.windowDragSink = windowDragSink
        self.logger = logger
        self.config = config
        core = WMCore(config: config.core, monitors: windowSystem.currentMonitors())
    }

    /// Loads the previous run's hidden records, enables the keymap and starts the window system. Recovery
    /// happens per app as each `.appLaunched` arrives, before the app's windows are adopted.
    public func start() {
        pendingRecovery = hiddenStore.load()
        pushKeymap()
        windowSystem.start { [weak self] event in self?.handle(event) }
        notifyStatusIfChanged()
    }

    public func handle(_ event: WindowEvent) {
        guard !isShutDown else { return }
        switch event {
        case .appLaunched(let app, let windows):
            recoverWindows(of: app.pid, current: windows)
        case .appTerminated(let pid):
            pendingRecovery.removeAll { $0.pid == pid }
        default:
            break
        }
        apply(core.handle(event))
        pushGuardedRects()
        pushDraggableWindows()
        pushBorder()
        notifyStatusIfChanged()
    }

    public func perform(_ command: Command) {
        guard !isShutDown else { return }
        apply(core.perform(command))
        pushGuardedRects()
        pushDraggableWindows()
        pushBorder()
        notifyStatusIfChanged()
    }

    /// Ignored while paused: no window is draggable then, and windows the user resizes are left alone.
    public func handle(_ event: PointerEvent) {
        guard !isShutDown, !isPaused else { return }
        apply(core.handle(event))
        pushGuardedRects()
        pushDraggableWindows()
        pushBorder()
        notifyStatusIfChanged()
    }

    /// Keeps the previous config and keymap on failure.
    public func applyConfig(_ result: Result<TugglerConfig, ConfigErrorList>) {
        guard !isShutDown else { return }
        switch result {
        case .success(let newConfig):
            config = newConfig
            lastConfigError = nil
            pushKeymap()
            apply(core.apply(config: newConfig.core))
            pushGuardedRects()
            pushDraggableWindows()
        case .failure(let errors):
            lastConfigError = errors
            logger(.warning, "config not applied: \(errors.errors.map(\.description).joined(separator: "; "))")
        }
        pushBorder()
        notifyStatusIfChanged()
    }

    /// Pausing hands keys back to the system and puts every parked window back on screen; workspace
    /// assignments are kept. Resuming reapplies the layout and parks the inactive workspaces again.
    public func setPaused(_ paused: Bool) {
        guard !isShutDown, paused != isPaused else { return }
        isPaused = paused
        pushKeymap()
        if paused {
            // Ends a mouse resize or window move in progress; its writes are dropped while paused.
            apply(core.handle(PointerEvent.cancelled))
            restoreParkedWindows()
            overlay.showPresel(nil)
        } else {
            apply(core.apply(config: config.core))
        }
        pushGuardedRects()
        pushDraggableWindows()
        pushBorder()
        notifyStatusIfChanged()
    }

    /// Synchronous restore of every parked window, then clears the hidden file. Idempotent.
    public func shutdown() {
        guard !isShutDown else { return }
        isShutDown = true
        restoreParkedWindows()
        hiddenStore.clear()
        keymapSink.update(keymap: nil, enabled: false)
        clickGuardSink.update(guardedRects: [])
        windowDragSink.update(draggableWindows: [])
        border.showBorder(nil)
    }

    // MARK: - Recovery

    private func recoverWindows(of pid: ProcessID, current: [WindowInfo]) {
        let records = pendingRecovery.filter { $0.pid == pid }
        guard !records.isEmpty else { return }
        pendingRecovery.removeAll { $0.pid == pid }
        apply(core.recover(from: records, current: current))
    }

    // MARK: - Effects


    /// While paused only bookkeeping effects run (persisting and logging); nothing writes to windows or the
    /// overlay. Writes the core marks `animated` ease into place when `[animation]` is enabled.
    private func apply(_ effects: [Effect]) {
        var ops: [WindowOp] = []
        var focusesSelf = false
        for effect in effects {
            switch effect {
            case .persistHidden(let records):
                coreHidden = records
                // Saves the core's parked set together with the records of apps that have not reported
                // yet, so those are not lost before their windows can be recovered.
                hiddenStore.save(coreHidden + pendingRecovery)
            case .log(let level, let message):
                logger(level, message)
            case .setFrame(let id, let rect, let animated):
                // Only position moves park a window, so a frame write is the one that brings it back.
                let returnsFromCorner = parkedByPosition.remove(id) != nil
                if !isPaused {
                    ops.append(
                        animated && config.animation.enabled
                            ? .animateFrame(
                                id, rect, duration: config.animation.duration,
                                path: returnsFromCorner ? .orbit : .straight)
                            : .setFrame(id, rect))
                }
            case .setPosition(let id, let point, let animated):
                parkedByPosition.insert(id)
                if !isPaused {
                    ops.append(
                        animated && config.animation.enabled
                            ? .animatePosition(
                                id, point, duration: config.animation.duration, path: .orbit)
                            : .setPosition(id, point))
                }
            case .setParkedFrame(let id, let rect, let through):
                if !isPaused { ops.append(.setFrameThrough(id, rect, through: through)) }
            case .focus(let id):
                if !isPaused { ops.append(.focus(id)) }
            case .close(let id):
                if !isPaused { ops.append(.close(id)) }
            case .focusNone:
                if !isPaused { focusesSelf = true }
            case .preselPreview(let rect):
                if !isPaused { overlay.showPresel(rect) }
            case .exec(let command):
                if !isPaused { shell.run(command) }
            case .selectInputSource(let id):
                if !isPaused { inputSource.select(id) }
            case .reloadConfig:
                if !isPaused { onReloadRequested?() }
            }
        }
        // Persisting precedes the writes, so a crash never strands an unrecorded parked window.
        if !ops.isEmpty { windowSystem.perform(ops) }
        if focusesSelf { windowSystem.focusSelf() }
    }

    private func restoreParkedWindows() {
        let ops: [WindowOp] = core.restoreAllEffects().compactMap { effect in
            if case .setFrame(let id, let rect, _) = effect { .setFrame(id, rect) } else { nil }
        }
        if !ops.isEmpty { windowSystem.performSync(ops, deadline: Self.restoreDeadline) }
    }

    // MARK: - Keymap and status

    private func pushKeymap() {
        keymapSink.update(keymap: isPaused ? nil : config.keymap, enabled: !isPaused)
    }

    /// Parked windows keep a sliver on screen; clicks there would focus them and pull the workspace along.
    private func pushGuardedRects() {
        let rects = isPaused ? [] : core.parkedRevealRects
        guard rects != lastGuardedRects else { return }
        lastGuardedRects = rects
        clickGuardSink.update(guardedRects: rects)
    }

    private func pushDraggableWindows() {
        let windows = isPaused ? [] : core.draggableWindows
        guard windows != lastDraggableWindows else { return }
        lastDraggableWindows = windows
        windowDragSink.update(draggableWindows: windows)
    }

    /// Pushed after every step even when unchanged: the presenter re-orders the border above its window each
    /// time, because that ordering does not stick across other windows' activity.
    private func pushBorder() {
        border.showBorder(isPaused ? nil : core.border)
    }

    private func notifyStatusIfChanged() {
        let status = ControllerStatus(
            paused: isPaused,
            activeWorkspace: core.state.monitors.values.first { $0.activeWorkspace != nil }?.activeWorkspace,
            workspaceNames: config.workspaceNames,
            configError: lastConfigError?.errors.first?.description)
        guard status != lastStatus else { return }
        lastStatus = status
        onStatusChange?(status)
    }
}
