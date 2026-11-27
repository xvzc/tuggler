import Testing
@testable import TugglerCore

/// Window 1 (pid 100) on workspace 1 and window 2 (pid 200) on workspace 2; workspace 2 is active and
/// window 2 is focused.
private func parkedWindowCore() -> WMCore {
    var core = Fixture.core(rules: [])
    _ = core.settle(core.handle(.windowCreated(Fixture.window(1, pid: 100))))
    _ = core.handle(.windowFocused(1))
    _ = core.settle(core.perform(.workspace(Fixture.ws2)))
    _ = core.settle(core.handle(.windowCreated(Fixture.window(2, pid: 200))))
    _ = core.handle(.windowFocused(2))
    return core
}

/// Workspace 2 emptied by quitting its only window's app, so the hold is active.
private func holdingCore() -> WMCore {
    var core = parkedWindowCore()
    #expect(core.handle(.appTerminated(200)).contains(.focusNone))
    return core
}

@Suite struct WMCoreEmptyWorkspaceTests {
    @Test func closingTheLastWindowAsksForNoFocus() {
        var core = parkedWindowCore()
        let effects = core.handle(.windowDestroyed(2))
        #expect(effects.contains(.focusNone))
        #expect(core.state.focused == nil)
    }

    @Test func switchingToAnEmptyWorkspaceByCommandAsksForNoFocus() {
        var core = parkedWindowCore()
        let effects = core.perform(.workspace(Fixture.ws3))
        #expect(effects.contains(.focusNone))
        #expect(core.state.focused == nil)
    }

    @Test func sendingTheOnlyWindowAwayAsksForNoFocus() {
        var core = parkedWindowCore()
        let effects = core.perform(.sendToWorkspace(Fixture.ws3))
        #expect(effects.contains(.focusNone))
        #expect(core.state.focused == nil)
    }

    @Test func closingANonLastWindowFocusesTheSuccessor() {
        var core = parkedWindowCore()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3, pid: 200))))
        _ = core.handle(.windowFocused(3))
        let effects = core.handle(.windowDestroyed(3))
        #expect(effects.focused == [2])
        #expect(!effects.contains(.focusNone))
    }

    /// Chrome on Cmd+Q: its main window closes while its floating "Hold to quit" bubble remains, macOS
    /// activates an app on another workspace, and only then does Chrome terminate.
    @Test func quittingAppWithAFloatingLeftoverStaysOnTheActiveWorkspace() {
        var core = parkedWindowCore()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3, pid: 200, traits: Fixture.dialog))))
        _ = core.handle(.windowFocused(2))
        #expect(core.handle(.windowDestroyed(2)).focused == [3])
        #expect(core.handle(.windowFocused(1)) == [.focus(3)])
        #expect(core.state.activeWorkspace == Fixture.ws2)
        #expect(core.handle(.appTerminated(200)).contains(.focusNone))
        #expect(core.state.activeWorkspace == Fixture.ws2)
    }

    /// Closing an app's only window on the active workspace while it has another window on another
    /// workspace: the platform reports the destroy before the app's focus moving to its other window.
    @Test func closingTheLastWindowOfAnAppWithAWindowElsewhereStaysOnTheEmptyWorkspace() {
        var core = Fixture.core(rules: [])
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1, pid: 100))))
        _ = core.handle(.windowFocused(1))
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(2, pid: 100))))
        _ = core.handle(.windowFocused(2))
        #expect(core.handle(.windowDestroyed(2)).contains(.focusNone))
        #expect(core.handle(.windowFocused(1)) == [.focusNone])
        #expect(core.state.activeWorkspace == Fixture.ws2)
        #expect(core.state.focused == nil)
    }

    /// Workspace 2 keeps another app's window: it becomes focused, and the closed window's app focusing its
    /// window on workspace 1 is refused.
    @Test func closingAFloatingWindowFocusesTheWindowFocusedBeforeIt() {
        // KakaoTalk: a floating chat window opened from the floating main window closes; the main window gets
        // focus back, not the tiled browser underneath.
        let floatRule = Rule(appID: "chat", title: nil, float: true, ignore: false, workspace: nil)
        var core = Fixture.core(rules: [floatRule])
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1, pid: 100))))
        _ = core.handle(.windowFocused(1))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(2, pid: 200, bundleID: "chat"))))
        _ = core.handle(.windowFocused(2))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3, pid: 200, bundleID: "chat"))))
        _ = core.handle(.windowFocused(3))
        let effects = core.handle(.windowDestroyed(3))
        _ = core.settle(effects)
        #expect(effects.focused == [2])
        #expect(core.handle(.windowFocused(2)).isEmpty)
        #expect(core.state.focused == 2)
    }

    @Test func closingAFloatingWindowFocusesATiledWindowFocusedBeforeIt() {
        let floatRule = Rule(appID: "chat", title: nil, float: true, ignore: false, workspace: nil)
        var core = Fixture.core(rules: [floatRule])
        _ = core.settle(core.handle(.windowCreated(Fixture.window(2, pid: 200, bundleID: "chat"))))
        _ = core.handle(.windowFocused(2))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1, pid: 100))))
        _ = core.handle(.windowFocused(1))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3, pid: 200, bundleID: "chat"))))
        _ = core.handle(.windowFocused(3))
        let effects = core.handle(.windowDestroyed(3))
        #expect(effects.focused == [1])
    }

    @Test func closingATiledWindowFocusesTheWindowFocusedBeforeIt() {
        // 3 was focused before 2; closing 2 hands focus back to 3 rather than to 1, which takes over 2's area.
        var core = Fixture.threeWindows(focused: 3)
        _ = core.handle(.windowFocused(2))
        let effects = core.handle(.windowDestroyed(2))
        #expect(effects.focused == [3])
    }

    @Test func closingAWindowOfAnAppWithAWindowElsewhereFocusesTheSuccessor() {
        var core = Fixture.core(rules: [])
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1, pid: 100))))
        _ = core.handle(.windowFocused(1))
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3, pid: 300))))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(2, pid: 100))))
        _ = core.handle(.windowFocused(2))
        let effects = core.handle(.windowDestroyed(2))
        _ = core.settle(effects)
        #expect(effects.focused == [3])
        #expect(core.handle(.windowFocused(1)) == [.focus(3)])
        #expect(core.state.activeWorkspace == Fixture.ws2)
        #expect(core.handle(.windowFocused(3)).isEmpty)
        #expect(core.state.activeWorkspace == Fixture.ws2)
        #expect(core.state.focused == 3)
    }

    @Test func successorsOwnFocusReportEndsTheHold() {
        var core = parkedWindowCore()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3, pid: 200, traits: Fixture.dialog))))
        _ = core.handle(.windowFocused(2))
        _ = core.handle(.windowDestroyed(2))
        _ = core.handle(.windowFocused(3))
        _ = core.handle(.windowFocused(1))
        #expect(core.state.activeWorkspace == Fixture.ws1)
    }

    @Test func focusOnAnotherWorkspaceIsRefusedWhileHolding() {
        var core = holdingCore()
        let effects = core.handle(.windowFocused(1))
        #expect(effects == [.focusNone])
        #expect(core.state.activeWorkspace == Fixture.ws2)
        #expect(core.state.focused == nil)
    }

    @Test func repeatFromTheRefusedAppIsRefusedAgain() {
        var core = holdingCore()
        _ = core.handle(.windowFocused(1))
        #expect(core.handle(.windowFocused(1)) == [.focusNone])
        #expect(core.state.activeWorkspace == Fixture.ws2)
    }

    @Test func focusFromAnotherAppAfterARefusalIsFollowed() {
        var core = holdingCore()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3, pid: 300))))
        _ = core.handle(.windowFocused(1))
        _ = core.settle(core.handle(.windowFocused(3)))
        #expect(core.state.activeWorkspace == Fixture.ws2)
        #expect(core.state.focused == 3)
        // The hold is gone: the first app is followed again.
        _ = core.handle(.windowFocused(1))
        #expect(core.state.activeWorkspace == Fixture.ws1)
    }

    @Test func tugglerBecomingFrontmostClearsTheHold() {
        var core = holdingCore()
        _ = core.handle(.windowFocused(nil))
        _ = core.handle(.windowFocused(1))
        #expect(core.state.activeWorkspace == Fixture.ws1)
    }

    @Test func aCommandClearsTheHold() {
        var core = holdingCore()
        _ = core.perform(.balance)
        _ = core.handle(.windowFocused(1))
        #expect(core.state.activeWorkspace == Fixture.ws1)
    }

    @Test func aWindowAppearingOnTheActiveWorkspaceClearsTheHold() {
        var core = holdingCore()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3, pid: 300))))
        _ = core.handle(.windowFocused(1))
        #expect(core.state.activeWorkspace == Fixture.ws1)
    }
}
