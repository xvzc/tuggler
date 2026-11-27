import TugglerConfig
import TugglerCore

@MainActor final class FakeWindowSystem: WindowSystem {
    var monitors: [Monitor]
    var onEvent: (@MainActor (WindowEvent) -> Void)?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var focusSelfCount = 0
    /// Every non-blocking batch, in call order.
    private(set) var performed: [[WindowOp]] = []
    /// Every blocking batch with its deadline.
    private(set) var performedSync: [(ops: [WindowOp], deadline: Duration)] = []

    init(monitors: [Monitor]) { self.monitors = monitors }

    var allPerformedOps: [WindowOp] { performed.flatMap { $0 } }

    func clearRecording() {
        performed = []
        performedSync = []
    }

    func emit(_ event: WindowEvent) { onEvent?(event) }

    func start(onEvent: @escaping @MainActor (WindowEvent) -> Void) {
        startCount += 1
        self.onEvent = onEvent
    }
    func stop() { stopCount += 1 }
    func currentMonitors() -> [Monitor] { monitors }
    func currentWindows() -> [WindowInfo] { [] }
    func perform(_ ops: [WindowOp]) { performed.append(ops) }
    func focusSelf() { focusSelfCount += 1 }
    func performSync(_ ops: [WindowOp], deadline: Duration) -> Int {
        performedSync.append((ops, deadline))
        return ops.count
    }
}

@MainActor final class FakeOverlay: OverlayPresenting {
    private(set) var shown: [Rect?] = []
    func showPresel(_ rect: Rect?) { shown.append(rect) }
}

@MainActor final class FakeBorder: BorderPresenting {
    private(set) var shown: [BorderTarget?] = []
    func showBorder(_ target: BorderTarget?) { shown.append(target) }
}

@MainActor final class FakeShell: ShellRunning {
    private(set) var commands: [String] = []
    func run(_ command: String) { commands.append(command) }
}

@MainActor final class FakeInputSource: InputSourceSelecting {
    private(set) var selected: [String] = []
    func select(_ id: String) { selected.append(id) }
}

@MainActor final class FakeHiddenStore: HiddenStateStoring {
    var records: [HiddenWindowRecord]
    private(set) var saves: [[HiddenWindowRecord]] = []
    private(set) var clearCount = 0

    init(records: [HiddenWindowRecord] = []) { self.records = records }

    func load() -> [HiddenWindowRecord] { records }
    func save(_ records: [HiddenWindowRecord]) {
        saves.append(records)
        self.records = records
    }
    func clear() {
        clearCount += 1
        records = []
    }
}

@MainActor final class FakeKeymapSink: KeymapSink {
    private(set) var updates: [(keymap: Keymap?, enabled: Bool)] = []
    func update(keymap: Keymap?, enabled: Bool) { updates.append((keymap, enabled)) }
}

@MainActor final class FakeClickGuardSink: ClickGuardSink {
    private(set) var updates: [[Rect]] = []
    func update(guardedRects: [Rect]) { updates.append(guardedRects) }
}

@MainActor final class FakeWindowDragSink: WindowDragSink {
    private(set) var updates: [Set<WindowID>] = []
    func update(draggableWindows: Set<WindowID>) { updates.append(draggableWindows) }
}
