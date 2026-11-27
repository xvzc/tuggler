import Testing
@testable import TugglerCore

@Suite struct WMCoreClassificationTests {
    @Test func standardWindowTiles() {
        let core = Fixture.core()
        #expect(core.classify(Fixture.window(1)) == .managed(.tiled, Fixture.ws1))
    }

    @Test func nonWindowRoleIsUnmanagedAndRemembered() {
        var core = Fixture.core()
        var traits = Fixture.standard
        traits.role = "AXSheet"
        let effects = core.handle(.windowCreated(Fixture.window(1, traits: traits)))
        // The first reconcile always persists the (empty) parked set.
        #expect(effects == [.persistHidden([])])
        #expect(core.state.windows[1] == nil)
        #expect(core.state.ignored.contains(1))
    }

    @Test(arguments: [
        WindowTraits(
            role: "AXWindow", subrole: "AXDialog", isSizeSettable: true, hasFullscreenButton: true,
            hasZoomButton: true, isModal: false),
        WindowTraits(
            role: "AXWindow", subrole: "AXStandardWindow", isSizeSettable: false, hasFullscreenButton: true,
            hasZoomButton: true, isModal: false),
        WindowTraits(
            role: "AXWindow", subrole: "AXStandardWindow", isSizeSettable: true, hasFullscreenButton: false,
            hasZoomButton: false, isModal: false),
        WindowTraits(
            role: "AXWindow", subrole: "AXStandardWindow", isSizeSettable: true, hasFullscreenButton: true,
            hasZoomButton: true, isModal: true),
    ])
    func heuristicsFloat(traits: WindowTraits) {
        #expect(Fixture.core().classify(Fixture.window(1, traits: traits)) == .managed(.floating, Fixture.ws1))
    }

    /// Firefox creates a 33pt toolbar window at the top of the screen when it enters native fullscreen.
    @Test func windowInsideTheMenuBarStripIsIgnored() {
        var core = Fixture.core()
        let strip = Rect(x: 0, y: 0, width: Fixture.visible.width, height: Fixture.visible.minY)
        _ = core.handle(.windowCreated(Fixture.window(1, frame: strip, traits: Fixture.dialog)))
        #expect(core.state.ignored.contains(1))
        #expect(core.state.windows[1] == nil)
    }

    @Test func ruleIgnoreWinsOverHeuristics() throws {
        let rule = Rule(appID: "com.example.app", title: nil, float: nil, ignore: true, workspace: nil)
        var core = Fixture.core(rules: [rule])
        _ = core.handle(.windowCreated(Fixture.window(1)))
        #expect(core.state.ignored.contains(1))
        #expect(core.state.windows[1] == nil)
    }

    @Test func ruleFloatOverridesHeuristicsBothWays() {
        let floatRule = Rule(appID: "a", title: nil, float: true, ignore: false, workspace: nil)
        let tileRule = Rule(appID: "b", title: nil, float: false, ignore: false, workspace: nil)
        let core = Fixture.core(rules: [floatRule, tileRule])
        #expect(core.classify(Fixture.window(1, bundleID: "a")) == .managed(.floating, Fixture.ws1))
        #expect(
            core.classify(Fixture.window(2, bundleID: "b", traits: Fixture.dialog)) == .managed(.tiled, Fixture.ws1))
    }
}

@Suite struct WMCoreLifecycleTests {
    @Test func firstWindowFillsVisibleFrame() {
        var core = Fixture.core()
        let effects = core.handle(.windowCreated(Fixture.window(1)))
        #expect(effects == [.setFrame(1, Fixture.visible), .persistHidden([])])
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [1])
    }

    @Test func secondWindowSplitsAndOnlyChangedFramesAreWritten() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1)))
        let effects = core.handle(.windowCreated(Fixture.window(2)))
        #expect(effects.setFrames == [1: Fixture.left, 2: Fixture.right])

        // Inserting into the largest leaf (window 1, portrait) splits it vertically; window 2 is untouched.
        let third = core.handle(.windowCreated(Fixture.window(3)))
        #expect(
            third.setFrames == [
                1: Rect(x: 0, y: 25, width: 720, height: 438), 3: Rect(x: 0, y: 463, width: 720, height: 437),
            ])
    }

    @Test func destroyRelayoutsRemainingWindows() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1)))
        _ = core.handle(.windowCreated(Fixture.window(2)))
        let effects = core.handle(.windowDestroyed(1))
        #expect(effects == [.setFrame(2, Fixture.visible)])
        #expect(core.state.windows[1] == nil)
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [2])
    }

    @Test func destroyOfUnknownOrIgnoredWindowDoesNothing() {
        var core = Fixture.core()
        var traits = Fixture.standard
        traits.role = nil
        _ = core.handle(.windowCreated(Fixture.window(5, traits: traits)))
        #expect(core.handle(.windowDestroyed(5)).isEmpty)
        #expect(!core.state.ignored.contains(5))
        #expect(core.handle(.windowDestroyed(42)).isEmpty)
    }

    @Test func floatingWindowKeepsItsFrame() {
        var core = Fixture.core()
        let frame = Rect(x: 200, y: 200, width: 300, height: 200)
        let effects = core.handle(.windowCreated(Fixture.window(1, frame: frame, traits: Fixture.dialog)))
        #expect(effects.setFrames.isEmpty)
        #expect(core.state.workspaces[Fixture.ws1]?.floating == [1])
        #expect(core.state.windows[1]?.floatingFrame == UnitRect(frame, in: Fixture.frame))
    }

    @Test func appLaunchedAdoptsInAscendingIDOrderAndSkipsKnownWindows() {
        var core = Fixture.core()
        let effects = core.handle(
            .appLaunched(
                AppInfo(pid: 100, bundleID: "com.example.app", name: nil),
                windows: [Fixture.window(9), Fixture.window(4)]))
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [4, 9])
        #expect(effects.setFrames == [4: Fixture.left, 9: Fixture.right])
        #expect(core.handle(.windowCreated(Fixture.window(4))).isEmpty)
    }

    @Test func appTerminatedRemovesAllItsWindows() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1, pid: 10)))
        _ = core.handle(.windowCreated(Fixture.window(2, pid: 20)))
        _ = core.handle(.windowCreated(Fixture.window(3, pid: 10)))
        let effects = core.handle(.appTerminated(10))
        #expect(effects == [.setFrame(2, Fixture.visible)])
        #expect(Set(core.state.windows.keys) == [2])
    }

    @Test func destroyingFocusedWindowFocusesWindowTakingItsArea() {
        var core = Fixture.threeWindows(focused: 1)
        let effects = core.handle(.windowDestroyed(1))
        #expect(effects.setFrames == [3: Fixture.left])
        #expect(effects.last == .focus(3))
        #expect(core.state.focused == 3)
    }

    @Test func destroyingUnfocusedWindowKeepsFocus() {
        var core = Fixture.threeWindows(focused: 2)
        #expect(core.handle(.windowDestroyed(1)).focused.isEmpty)
        #expect(core.state.focused == 2)
    }

    @Test func destroyingLastFocusedTiledWindowFocusesFloatingWindow() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1)))
        _ = core.handle(.windowCreated(Fixture.window(2, traits: Fixture.dialog)))
        _ = core.handle(.windowFocused(1))
        #expect(core.handle(.windowDestroyed(1)).focused == [2])
    }

    @Test func terminatingFocusedAppFocusesSuccessor() {
        var core = Fixture.threeWindows(focused: 1, pids: [1: 10, 3: 10])
        let effects = core.handle(.appTerminated(10))
        #expect(effects.setFrames == [2: Fixture.visible])
        #expect(effects.last == .focus(2))
        #expect(core.state.focused == 2)
    }

    @Test func minimizeLeavesTreeAndUnminimizeReinserts() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1)))
        _ = core.handle(.windowCreated(Fixture.window(2)))
        let minimized = core.handle(.windowMinimized(2, true))
        #expect(minimized == [.setFrame(1, Fixture.visible)])
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [1])

        let restored = core.handle(.windowMinimized(2, false))
        #expect(restored.setFrames == [1: Fixture.left, 2: Fixture.right])
    }

    @Test func nativeFullscreenLeavesTreeAndReturns() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1)))
        _ = core.handle(.windowCreated(Fixture.window(2)))
        #expect(core.handle(.windowNativeFullscreenChanged(1, true)) == [.setFrame(2, Fixture.visible)])
        // No layout write reaches the fullscreen window.
        #expect(core.handle(.windowFrameChanged(1, Fixture.frame)).isEmpty)
        let back = core.handle(.windowNativeFullscreenChanged(1, false))
        #expect(back.setFrames.keys.sorted() == [1, 2])
    }

    @Test func minimizedWindowAtCreationStaysOutOfTree() {
        var core = Fixture.core()
        let effects = core.handle(.windowCreated(Fixture.window(1, minimized: true)))
        #expect(effects == [.persistHidden([])])
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [])
        #expect(core.handle(.windowMinimized(1, false)) == [.setFrame(1, Fixture.visible)])
    }

    @Test func titleChangeIsRecordedWithoutRuleReevaluation() {
        let rule = Rule(appID: nil, title: try! TitlePattern("^Secret"), float: nil, ignore: true, workspace: nil)
        var core = Fixture.core(rules: [rule])
        _ = core.handle(.windowCreated(Fixture.window(1, title: "Loading")))
        #expect(core.handle(.windowTitleChanged(1, "Secret")).isEmpty)
        #expect(core.state.windows[1]?.info.title == "Secret")
        #expect(core.state.windows[1] != nil)
    }

    @Test func preselIsHonouredOnInsertionAndConsumed() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1)))
        core.state.workspaces[Fixture.ws1]?.presel = Presel(target: 1, direction: .west, ratio: 0.25)
        let shown = core.apply(config: CoreConfig(layout: Fixture.layout(), rules: RuleSet(rules: [])))
        #expect(shown.preselPreviews == [Rect(x: 0, y: 25, width: 360, height: 875)])

        let effects = core.handle(.windowCreated(Fixture.window(2)))
        #expect(
            effects.setFrames == [
                2: Rect(x: 0, y: 25, width: 360, height: 875), 1: Rect(x: 360, y: 25, width: 1080, height: 875),
            ])
        #expect(core.state.workspaces[Fixture.ws1]?.presel == nil)
        #expect(effects.preselPreviews == [nil])
    }

    @Test func destroyingPreselTargetCancelsPresel() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1)))
        _ = core.handle(.windowCreated(Fixture.window(2)))
        core.state.workspaces[Fixture.ws1]?.presel = Presel(target: 2, direction: .south, ratio: nil)
        _ = core.handle(.windowDestroyed(2))
        #expect(core.state.workspaces[Fixture.ws1]?.presel == nil)
    }

    @Test func focusTracksLastFocusedWindows() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1)))
        #expect(core.handle(.windowFocused(1)).isEmpty)
        #expect(core.state.focused == 1)
        #expect(core.state.workspaces[Fixture.ws1]?.lastFocusedTiled == 1)
        #expect(core.handle(.windowFocused(nil)).isEmpty)
        #expect(core.state.focused == nil)
    }

    @Test func execAndReloadPassThrough() {
        var core = Fixture.core()
        #expect(core.perform(.exec("open -a  Terminal")) == [.exec("open -a  Terminal")])
        #expect(core.perform(.reloadConfig) == [.reloadConfig])
    }
}
