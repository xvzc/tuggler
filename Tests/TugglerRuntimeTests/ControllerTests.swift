import Testing
import TugglerConfig
import TugglerCore

@testable import TugglerRuntime

@MainActor
private struct Harness {
    static let frame = Rect(x: 0, y: 0, width: 1440, height: 900)
    static let monitor = Monitor(
        id: MonitorID(rawValue: 1), frame: frame, visibleFrame: Rect(x: 0, y: 25, width: 1440, height: 875),
        isMain: true)
    static let traits = WindowTraits(
        role: "AXWindow", subrole: "AXStandardWindow", isSizeSettable: true, hasFullscreenButton: true,
        hasZoomButton: true, isModal: false)
    static let altA = KeyCombo(keyCode: 0, modifiers: .alt)
    static let ws1 = WorkspaceIndex(1)!
    static let ws2 = WorkspaceIndex(2)!
    static let ws3 = WorkspaceIndex(3)!

    let windowSystem = FakeWindowSystem(monitors: [monitor])
    let overlay = FakeOverlay()
    let border = FakeBorder()
    let shell = FakeShell()
    let store: FakeHiddenStore
    let inputSource = FakeInputSource()
    let sink = FakeKeymapSink()
    let clickGuardSink = FakeClickGuardSink()
    let windowDragSink = FakeWindowDragSink()
    let controller: WMController

    static var config: TugglerConfig {
        TugglerConfig(core: ConfigLoader.defaults.core, keymap: Keymap(bindings: [altA: KeyBinding(command: .workspace(ws2))]))
    }

    init(records: [HiddenWindowRecord] = [], config: TugglerConfig = Harness.config) {
        store = FakeHiddenStore(records: records)
        controller = WMController(
            windowSystem: windowSystem, overlay: overlay, border: border, shell: shell, inputSource: inputSource, hiddenStore: store, keymapSink: sink,
            clickGuardSink: clickGuardSink, windowDragSink: windowDragSink,
            config: config, logger: { _, _ in })
    }

    static func app(_ pid: ProcessID) -> AppInfo { AppInfo(pid: pid, bundleID: "com.example.\(pid)", name: nil) }

    static func window(
        _ id: WindowID, pid: ProcessID = 100, frame: Rect = Rect(x: 100, y: 100, width: 400, height: 300)
    ) -> WindowInfo {
        WindowInfo(
            id: id, pid: pid, bundleID: "com.example.\(pid)", appName: nil, title: "", frame: frame,
            traits: traits, isMinimized: false, isNativeFullscreen: false)
    }

    /// Started controller with windows 1...3 of pid 100 adopted and the recording cleared.
    static func withThreeWindows(config: TugglerConfig = Harness.config) -> Harness {
        let harness = Harness(config: config)
        harness.controller.start()
        harness.windowSystem.emit(.appLaunched(app(100), windows: [window(1), window(2), window(3)]))
        harness.windowSystem.clearRecording()
        return harness
    }

    var setFrameIDs: Set<WindowID> {
        Set(windowSystem.allPerformedOps.compactMap { if case .setFrame(let id, _) = $0 { id } else { nil } })
    }

    var setPositionIDs: Set<WindowID> {
        Set(windowSystem.allPerformedOps.compactMap { if case .setPosition(let id, _) = $0 { id } else { nil } })
    }
}

@MainActor
@Test func startupWithThreeWindowsWritesFrames() {
    let harness = Harness()
    harness.controller.start()
    harness.windowSystem.emit(
        .appLaunched(Harness.app(100), windows: [Harness.window(1), Harness.window(2), Harness.window(3)]))
    #expect(harness.windowSystem.startCount == 1)
    #expect(harness.setFrameIDs == [1, 2, 3])
    #expect(harness.sink.updates.last?.enabled == true)
    #expect(harness.sink.updates.last?.keymap == Harness.config.keymap)
}

@MainActor
@Test func recoveryRestoresParkedWindowOfLaunchedAppOnly() {
    let parkedOrigin = Point(x: 1439, y: 100)
    let restore = Rect(x: 200, y: 200, width: 400, height: 300)
    let records = [
        HiddenWindowRecord(windowID: 1, pid: 100, bundleID: nil, parkedOrigin: parkedOrigin, restoreFrame: restore),
        HiddenWindowRecord(windowID: 9, pid: 200, bundleID: nil, parkedOrigin: parkedOrigin, restoreFrame: restore),
    ]
    let harness = Harness(records: records)
    harness.controller.start()
    let parkedFrame = Rect(origin: parkedOrigin, size: Size(width: 400, height: 300))

    harness.windowSystem.emit(.appLaunched(Harness.app(100), windows: [Harness.window(1, frame: parkedFrame)]))
    // Recovery writes come before the adoption writes.
    #expect(harness.windowSystem.performed.first?.first == .setFrame(1, restore))
    #expect(harness.windowSystem.allPerformedOps.contains(.setFrame(9, restore)) == false)

    // The record was consumed: the same app reporting again restores nothing a second time.
    harness.windowSystem.clearRecording()
    harness.windowSystem.emit(.appLaunched(Harness.app(100), windows: [Harness.window(1, frame: parkedFrame)]))
    #expect(harness.windowSystem.allPerformedOps.contains(.setFrame(1, restore)) == false)
}

@MainActor
@Test func pendingRecordsSurviveCorePersistenceUntilTheirAppTerminates() {
    let record = HiddenWindowRecord(
        windowID: 9, pid: 200, bundleID: nil, parkedOrigin: Point(x: 1439, y: 100),
        restoreFrame: Rect(x: 0, y: 0, width: 10, height: 10))
    let harness = Harness(records: [record])
    harness.controller.start()
    harness.windowSystem.emit(.appLaunched(Harness.app(100), windows: [Harness.window(1), Harness.window(2)]))
    harness.controller.perform(.workspace(Harness.ws2))
    let saved = harness.store.saves.last
    #expect(saved?.contains(record) == true)
    #expect(saved?.contains { $0.pid == 100 } == true)

    harness.windowSystem.emit(.appTerminated(200))
    harness.controller.perform(.workspace(Harness.ws1))
    harness.controller.perform(.workspace(Harness.ws2))
    #expect(harness.store.saves.last?.contains(record) == false)
}

@MainActor
@Test func workspaceSwitchParksWindows() {
    let harness = Harness.withThreeWindows()
    harness.controller.perform(.workspace(Harness.ws2))
    #expect(harness.setPositionIDs == [1, 2, 3])
    #expect(harness.store.saves.last?.count == 3)
}

@MainActor
@Test func pauseRestoresParkedWindowsAndBlocksWrites() {
    let harness = Harness.withThreeWindows()
    harness.controller.perform(.workspace(Harness.ws2))
    harness.windowSystem.clearRecording()

    harness.controller.setPaused(true)
    let sync = harness.windowSystem.performedSync
    #expect(sync.count == 1)
    #expect(sync.first?.deadline == .seconds(2))
    let restoredIDs = (sync.first?.ops ?? []).compactMap { op -> WindowID? in
        if case .setFrame(let id, _) = op { id } else { nil }
    }
    #expect(Set(restoredIDs) == [1, 2, 3])
    #expect(harness.sink.updates.last?.enabled == false)
    #expect(harness.sink.updates.last?.keymap == nil)
    #expect(harness.windowSystem.stopCount == 0)

    harness.controller.perform(.workspace(Harness.ws1))
    harness.windowSystem.emit(.windowCreated(Harness.window(4)))
    #expect(harness.windowSystem.performed.isEmpty)

    harness.controller.setPaused(false)
    #expect(harness.sink.updates.last?.enabled == true)
    #expect(harness.sink.updates.last?.keymap == Harness.config.keymap)
    #expect(harness.setFrameIDs == [1, 2, 3, 4])
}

@MainActor
@Test func resumeParksInactiveWorkspaces() {
    let harness = Harness.withThreeWindows()
    harness.controller.perform(.workspace(Harness.ws2))
    harness.controller.setPaused(true)
    harness.windowSystem.clearRecording()
    harness.controller.setPaused(false)
    #expect(harness.setPositionIDs == [1, 2, 3])
    #expect(harness.windowSystem.startCount == 1)
}

@MainActor
@Test func shutdownRestoresAllAndClearsStoreOnce() {
    let harness = Harness.withThreeWindows()
    harness.controller.perform(.workspace(Harness.ws2))
    harness.controller.shutdown()
    harness.controller.shutdown()
    #expect(harness.windowSystem.performedSync.count == 1)
    #expect(harness.windowSystem.performedSync.first?.ops.count == 3)
    #expect(harness.store.clearCount == 1)
    #expect(harness.store.records.isEmpty)
    #expect(harness.sink.updates.last?.enabled == false)
}

@MainActor
@Test func badConfigKeepsKeymapAndSetsError() {
    let harness = Harness.withThreeWindows()
    var statuses: [ControllerStatus] = []
    harness.controller.onStatusChange = { statuses.append($0) }
    let updatesBefore = harness.sink.updates.count

    let errors = ConfigErrorList(errors: [ConfigError(path: "keys.alt-q", message: "bad")])
    harness.controller.applyConfig(.failure(errors))

    #expect(harness.controller.lastConfigError == errors)
    #expect(harness.sink.updates.count == updatesBefore)
    #expect(harness.sink.updates.last?.keymap == Harness.config.keymap)
    #expect(statuses.last?.configError == "keys.alt-q: bad")

    let newKeymap = Keymap(bindings: [KeyCombo(keyCode: 1, modifiers: .cmd): KeyBinding(command: .balance)])
    harness.controller.applyConfig(.success(TugglerConfig(core: ConfigLoader.defaults.core, keymap: newKeymap)))
    #expect(harness.controller.lastConfigError == nil)
    #expect(harness.sink.updates.last?.keymap == newKeymap)
    #expect(statuses.last?.configError == nil)
}

@MainActor
@Test func execIsRoutedToShell() {
    let harness = Harness.withThreeWindows()
    harness.controller.perform(.exec("open -a Terminal"))
    #expect(harness.shell.commands == ["open -a Terminal"])
}

@MainActor
@Test func selectInputSourceIsRoutedToTheSelector() {
    let harness = Harness.withThreeWindows()
    harness.controller.perform(.selectInputSource("com.apple.keylayout.ABC"))
    #expect(harness.inputSource.selected == ["com.apple.keylayout.ABC"])
}

@MainActor
@Test func reloadInvokesCallback() {
    let harness = Harness.withThreeWindows()
    var reloads = 0
    harness.controller.onReloadRequested = { reloads += 1 }
    harness.controller.perform(.reloadConfig)
    #expect(reloads == 1)
}

@MainActor
@Test func statusReportsActiveWorkspace() {
    let harness = Harness()
    var statuses: [ControllerStatus] = []
    harness.controller.onStatusChange = { statuses.append($0) }
    harness.controller.start()
    harness.controller.perform(.workspace(Harness.ws3))
    #expect(statuses.first?.activeWorkspace == Harness.ws1)
    #expect(statuses.last?.activeWorkspace == Harness.ws3)
}

@MainActor
@Test func statusReportsWorkspaceNamesOfAppliedConfig() {
    let harness = Harness()
    var statuses: [ControllerStatus] = []
    harness.controller.onStatusChange = { statuses.append($0) }
    harness.controller.start()
    #expect(statuses.last?.workspaceNames == TugglerConfig.defaultWorkspaceNames)

    let names = [Harness.ws1: "I", Harness.ws3: "chat"]
    harness.controller.applyConfig(
        .success(TugglerConfig(core: ConfigLoader.defaults.core, keymap: Keymap(bindings: [:]), workspaceNames: names)))
    #expect(statuses.last?.workspaceNames == names)

    let errors = ConfigErrorList(errors: [ConfigError(path: "workspaces", message: "bad")])
    harness.controller.applyConfig(.failure(errors))
    #expect(statuses.last?.workspaceNames == names)
}

@MainActor
@Test func focusNoneReachesWindowSystemUnlessPaused() {
    let harness = Harness.withThreeWindows()
    harness.controller.perform(.workspace(Harness.ws2))
    #expect(harness.windowSystem.focusSelfCount == 1)

    harness.controller.setPaused(true)
    harness.controller.perform(.workspace(Harness.ws3))
    #expect(harness.windowSystem.focusSelfCount == 1)
}

@MainActor
@Test func guardedRectsFollowParkingPauseAndSkipUnchangedSets() {
    let harness = Harness.withThreeWindows()
    #expect(harness.clickGuardSink.updates.last == [])
    harness.controller.perform(.workspace(Harness.ws2))
    let parked = harness.clickGuardSink.updates.last ?? []
    #expect(parked.count == 3)
    #expect(parked.allSatisfy { $0.width == 1 && $0.height == 1 })

    let count = harness.clickGuardSink.updates.count
    harness.controller.perform(.workspace(Harness.ws2))
    #expect(harness.clickGuardSink.updates.count == count)

    harness.controller.setPaused(true)
    #expect(harness.clickGuardSink.updates.last == [])
    harness.controller.setPaused(false)
    #expect(harness.clickGuardSink.updates.last == parked)
}

@MainActor
@Test func draggableWindowsFollowTheActiveWorkspaceAndPause() {
    let harness = Harness.withThreeWindows()
    #expect(harness.windowDragSink.updates.last == [1, 2, 3])
    harness.controller.perform(.workspace(Harness.ws2))
    #expect(harness.windowDragSink.updates.last == [])
    harness.controller.perform(.workspace(Harness.ws1))
    #expect(harness.windowDragSink.updates.last == [1, 2, 3])

    harness.controller.setPaused(true)
    #expect(harness.windowDragSink.updates.last == [])
    harness.controller.setPaused(false)
    #expect(harness.windowDragSink.updates.last == [1, 2, 3])
}

@MainActor
@Test func pointerEventsMoveWindowsUnlessPaused() {
    let harness = Harness.withThreeWindows()
    harness.controller.handle(.moveBegan(1, at: Point(x: 200, y: 200)))
    harness.controller.handle(.moveDragged(to: Point(x: 250, y: 220)))
    #expect(harness.windowSystem.allPerformedOps.contains(.focus(1)))
    #expect(harness.setFrameIDs == [1])

    harness.controller.setPaused(true)
    harness.windowSystem.clearRecording()
    harness.controller.handle(.moveBegan(2, at: Point(x: 1000, y: 200)))
    harness.controller.handle(.moveDragged(to: Point(x: 1050, y: 220)))
    #expect(harness.windowSystem.performed.isEmpty)
}

// MARK: - Border

@MainActor
private func borderConfig(width: Double = 4) -> TugglerConfig {
    var core = ConfigLoader.defaults.core
    core.border = BorderSettings(enabled: true, style: BorderStyle(width: width, color: .accent, radius: 10))
    return TugglerConfig(core: core, keymap: Harness.config.keymap)
}

@MainActor
@Test func borderIsPushedAfterEveryEntryPoint() {
    let harness = Harness.withThreeWindows()
    var count = harness.border.shown.count
    func expectPush(_ sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(harness.border.shown.count == count + 1, sourceLocation: sourceLocation)
        count = harness.border.shown.count
    }
    harness.controller.applyConfig(.success(borderConfig()))
    expectPush()
    harness.windowSystem.emit(.windowFocused(1))
    expectPush()
    #expect(harness.border.shown.last??.window == 1)
    // Pushed again although unchanged, so the presenter re-orders the border.
    harness.windowSystem.emit(.windowTitleChanged(1, "x"))
    expectPush()
    harness.controller.perform(.focus(.east))
    expectPush()
    harness.controller.handle(.buttonPressed(at: Point(x: 5, y: 5)))
    expectPush()
    harness.controller.applyConfig(.failure(ConfigErrorList(errors: [ConfigError(path: "x", message: "y")])))
    expectPush()
    harness.controller.setPaused(true)
    expectPush()
    harness.controller.setPaused(false)
    expectPush()
}

@MainActor
@Test func borderIsHiddenWhilePausedAndRecomputedOnResume() {
    let harness = Harness.withThreeWindows()
    harness.controller.applyConfig(.success(borderConfig()))
    harness.windowSystem.emit(.windowFocused(2))
    let shown = harness.border.shown.last ?? nil
    #expect(shown?.window == 2)

    harness.controller.setPaused(true)
    #expect(harness.border.shown.last == .some(nil))
    harness.windowSystem.emit(.windowFocused(1))
    #expect(harness.border.shown.last == .some(nil))

    harness.controller.setPaused(false)
    #expect(harness.border.shown.last??.window == 1)
}

@MainActor
@Test func borderIsHiddenOnShutdown() {
    let harness = Harness.withThreeWindows()
    harness.controller.applyConfig(.success(borderConfig()))
    harness.windowSystem.emit(.windowFocused(1))
    harness.controller.shutdown()
    #expect(harness.border.shown.last == .some(nil))
    let count = harness.border.shown.count
    harness.windowSystem.emit(.windowFocused(2))
    #expect(harness.border.shown.count == count)
}

@MainActor
@Test func reloadChangesBorderStyleAndFailedReloadKeepsIt() {
    let harness = Harness.withThreeWindows()
    harness.controller.applyConfig(.success(borderConfig()))
    harness.windowSystem.emit(.windowFocused(1))
    #expect(harness.border.shown.last??.style.width == 4)

    harness.controller.applyConfig(.success(borderConfig(width: 7)))
    #expect(harness.border.shown.last??.style.width == 7)

    harness.controller.applyConfig(.failure(ConfigErrorList(errors: [ConfigError(path: "x", message: "y")])))
    #expect(harness.border.shown.last??.style.width == 7)

    harness.controller.applyConfig(.success(Harness.config))
    #expect(harness.border.shown.last == .some(nil))
}

// MARK: - Animation

@MainActor
private func animatedHarness(enabled: Bool) -> Harness {
    var config = Harness.config
    config.animation = AnimationSettings(enabled: enabled, duration: 0.2)
    let harness = Harness.withThreeWindows(config: config)
    harness.windowSystem.emit(.windowFocused(1))
    harness.windowSystem.clearRecording()
    return harness
}

private func isAnimated(_ op: WindowOp) -> Bool {
    switch op {
    case .animateFrame(_, _, let duration, _), .animatePosition(_, _, let duration, _): duration == 0.2
    default: false
    }
}

private func isMove(_ op: WindowOp) -> Bool {
    switch op {
    case .setFrame, .setPosition, .animateFrame, .animatePosition: true
    default: false
    }
}

@MainActor
private func moves(_ harness: Harness) -> [WindowOp] { harness.windowSystem.allPerformedOps.filter(isMove) }

@MainActor
@Test func commandsAnimateTheirMovesWhenEnabled() {
    for command: Command in [.swap(.east), .rotate(.cw90), .workspace(Harness.ws2), .sendToWorkspace(Harness.ws2)] {
        let harness = animatedHarness(enabled: true)
        harness.controller.perform(command)
        #expect(!moves(harness).isEmpty, "\(command)")
        #expect(moves(harness).allSatisfy(isAnimated), "\(command)")
    }
}

@MainActor
@Test func workspaceSwitchAnimatesParking() {
    let harness = animatedHarness(enabled: true)
    harness.controller.perform(.workspace(Harness.ws2))
    #expect(moves(harness).contains { if case .animatePosition = $0 { true } else { false } })
}

@MainActor
@Test func movesJumpWhenAnimationIsDisabled() {
    let harness = animatedHarness(enabled: false)
    harness.controller.perform(.swap(.east))
    #expect(!moves(harness).isEmpty)
    #expect(!moves(harness).contains(where: isAnimated))
}

@MainActor
@Test func windowsOpeningAndClosingAnimateTheLayout() {
    let harness = animatedHarness(enabled: true)
    harness.windowSystem.emit(.windowCreated(Harness.window(4)))
    #expect(!moves(harness).isEmpty)
    #expect(moves(harness).allSatisfy(isAnimated))
    harness.windowSystem.clearRecording()
    harness.windowSystem.emit(.windowDestroyed(4))
    #expect(!moves(harness).isEmpty)
    #expect(moves(harness).allSatisfy(isAnimated))
}

@MainActor
@Test func mouseGesturesDoNotAnimate() {
    let harness = animatedHarness(enabled: true)
    harness.controller.handle(.moveBegan(1, at: Point(x: 100, y: 100)))
    harness.controller.handle(.moveDragged(to: Point(x: 900, y: 120)))
    harness.controller.handle(.moveEnded(at: Point(x: 900, y: 120)))
    #expect(!moves(harness).isEmpty)
    #expect(!moves(harness).contains(where: isAnimated))
}

@MainActor
@Test func layoutFollowingAMouseResizeDoesNotAnimate() {
    let harness = animatedHarness(enabled: true)
    harness.controller.handle(.buttonPressed(at: Point(x: 700, y: 400)))
    harness.windowSystem.clearRecording()
    // Window 1 resized from its edge while the button is held.
    harness.windowSystem.emit(.windowFrameChanged(1, Rect(x: 8, y: 33, width: 900, height: 859)))
    #expect(!moves(harness).contains(where: isAnimated))
}

@MainActor
@Test func parkedWindowCrossingSidesJumpsEvenWhenAnimating() {
    let harness = animatedHarness(enabled: true)
    // Window 1 goes to workspace 2, which lies after workspace 1: it parks on the right.
    harness.controller.perform(.sendToWorkspace(Harness.ws2))
    harness.windowSystem.clearRecording()
    // From workspace 3, workspace 2 lies before: window 1 crosses to the left without sliding over the screen.
    harness.controller.perform(.workspace(Harness.ws3))
    let ops = harness.windowSystem.allPerformedOps
    #expect(ops.contains { if case .setPosition(1, _) = $0 { true } else { false } })
    #expect(!ops.contains { if case .animatePosition(1, _, _, _) = $0 { true } else { false } })
}

@MainActor
@Test func parkingOrbitsIntoTheCornerAndBackOut() {
    let harness = animatedHarness(enabled: true)
    harness.controller.perform(.sendToWorkspace(Harness.ws2))
    #expect(moves(harness).contains { if case .animatePosition(1, _, _, .orbit) = $0 { true } else { false } })
    // The windows left on workspace 1 retile in straight lines.
    #expect(!moves(harness).contains { if case .animateFrame(_, _, _, let path) = $0 { path != .straight } else { false } })
    harness.windowSystem.clearRecording()

    harness.controller.perform(.workspace(Harness.ws2))
    #expect(moves(harness).contains { if case .animateFrame(1, _, _, .orbit) = $0 { true } else { false } })
    harness.windowSystem.clearRecording()

    // Back in place, window 1 moves straight again.
    harness.controller.perform(.workspace(Harness.ws1))
    harness.controller.perform(.workspace(Harness.ws2))
    harness.windowSystem.clearRecording()
    harness.controller.perform(.swap(.east))
    #expect(!moves(harness).contains { if case .animateFrame(_, _, _, let path) = $0 { path != .straight } else { false } })
}
