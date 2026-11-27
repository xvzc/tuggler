import Testing
@testable import TugglerCore

private func isClose(_ a: Rect?, _ b: Rect) -> Bool {
    guard let a else { return false }
    return a.isApproximatelyEqual(to: b, tolerance: 0.001)
}

/// Windows 1 and 2 tiled side by side on workspace 1, writes applied, window 2 focused.
private func twoWindowCore(rules: [Rule] = []) -> WMCore {
    var core = Fixture.core(rules: rules)
    _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
    _ = core.settle(core.handle(.windowCreated(Fixture.window(2))))
    _ = core.handle(.windowFocused(2))
    return core
}

/// Windows coming back on screen, focus reports and rule-placed windows across workspaces.
@Suite struct WMCoreWorkspaceEdgeCaseTests {
    @Test func nativeFullscreenExitOnInactiveWorkspaceWhileFocusedSwitchesInsteadOfParking() {
        var core = twoWindowCore()
        _ = core.settle(core.handle(.windowNativeFullscreenChanged(2, true)))
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        _ = core.handle(.windowFocused(nil))  // tuggler took focus on the empty workspace
        // The focus report arrives while window 2 is still in its fullscreen space and cannot switch.
        _ = core.handle(.windowFocused(2))
        #expect(core.state.activeWorkspace == Fixture.ws2)
        let effects = core.handle(.windowNativeFullscreenChanged(2, false))
        #expect(core.state.activeWorkspace == Fixture.ws1)
        #expect(!core.isParked(2))
        #expect(effects.setPositions[2] == nil)
        #expect(effects.setFrames == [1: Fixture.left, 2: Fixture.right])
        #expect(core.state.focused == 2)
    }

    @Test(arguments: [true, false])
    func focusThenUnminimizeOnInactiveWorkspaceShowsWindow(focusFirst: Bool) {
        var core = twoWindowCore()
        _ = core.settle(core.handle(.windowMinimized(2, true)))
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        _ = core.handle(.windowFocused(nil))  // tuggler took focus on the empty workspace
        if focusFirst {
            _ = core.settle(core.handle(.windowFocused(2)))
            _ = core.settle(core.handle(.windowMinimized(2, false)))
        } else {
            _ = core.settle(core.handle(.windowMinimized(2, false)))
            _ = core.settle(core.handle(.windowFocused(2)))
        }
        #expect(core.state.activeWorkspace == Fixture.ws1)
        #expect(!core.isParked(2))
        #expect(core.state.workspaces[Fixture.ws1]?.tree.contains(2) == true)
        #expect(core.state.windows[2]?.lastRequested == Fixture.right)
    }

    @Test func minimizingParkedWindowThenActivatingItsWorkspaceDoesNotUnpark() {
        var core = twoWindowCore()
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        _ = core.handle(.windowMinimized(1, true))
        let effects = core.perform(.workspace(Fixture.ws1))
        #expect(effects.setFrames == [2: Fixture.visible])
        #expect(core.isParked(1))
        _ = core.settle(effects)
        let restored = core.handle(.windowMinimized(1, false))
        #expect(!core.isParked(1))
        #expect(restored.setFrames[1] != nil)
    }

    private static let chatRule = Rule(
        appID: "com.example.chat", title: nil, float: nil, ignore: false, workspace: Fixture.ws3)

    @Test func ruleWorkspaceWindowFocusedOnCreateHandsFocusBack() {
        var core = twoWindowCore(rules: [Self.chatRule])
        _ = core.settle(core.handle(.windowCreated(Fixture.window(7, bundleID: "com.example.chat"))))
        #expect(core.isParked(7))
        #expect(core.handle(.windowFocused(7)) == [.focus(2)])
        #expect(core.state.activeWorkspace == Fixture.ws1)
        #expect(core.state.focused == 2)
        // The echo of the handed-back focus ends the suppression; the next Cmd+Tab to window 7 switches.
        #expect(core.handle(.windowFocused(2)).isEmpty)
        #expect(core.handle(.windowFocused(7)).setFrames == [7: Fixture.visible])
        #expect(core.state.activeWorkspace == Fixture.ws3)
    }

    @Test func ruleWorkspaceWindowHandsFocusToCandidateWhenFocusIsElsewhere() {
        var core = twoWindowCore(rules: [Self.chatRule])
        _ = core.handle(.windowFocused(nil))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(7, bundleID: "com.example.chat"))))
        #expect(core.handle(.windowFocused(7)) == [.focus(2)])
    }

    @Test func ruleWorkspaceWindowOnEmptyActiveWorkspaceHandsNoFocus() {
        var core = Fixture.core(rules: [Self.chatRule])
        _ = core.settle(core.handle(.windowCreated(Fixture.window(7, bundleID: "com.example.chat"))))
        #expect(core.handle(.windowFocused(7)).isEmpty)
        #expect(core.state.activeWorkspace == Fixture.ws1)
    }

    @Test func enumeratedRuleWorkspaceWindowSwitchesOnFocus() {
        var core = Fixture.core(rules: [Self.chatRule])
        let app = AppInfo(pid: 100, bundleID: nil, name: nil)
        let windows = [Fixture.window(1), Fixture.window(7, bundleID: "com.example.chat")]
        _ = core.settle(core.handle(.appLaunched(app, windows: windows)))
        #expect(core.isParked(7))
        // At startup the user's focused window may be one a rule parks; its focus is followed.
        let effects = core.handle(.windowFocused(7))
        #expect(core.state.activeWorkspace == Fixture.ws3)
        #expect(effects.setFrames == [7: Fixture.visible])
    }

    @Test func ruleWorkspaceWindowFocusedLaterSwitches() {
        var core = twoWindowCore(rules: [Self.chatRule])
        _ = core.settle(core.handle(.windowCreated(Fixture.window(7, bundleID: "com.example.chat"))))
        _ = core.handle(.windowFocused(7))
        // The user works on in another window, then Cmd+Tabs to the new one.
        _ = core.handle(.windowFocused(1))
        let effects = core.handle(.windowFocused(7))
        #expect(core.state.activeWorkspace == Fixture.ws3)
        #expect(effects.setFrames == [7: Fixture.visible])
        #expect(core.state.focused == 7)
    }

    @Test func visitingRuleWorkspaceEndsBackgroundFocusSuppression() {
        var core = twoWindowCore(rules: [Self.chatRule])
        _ = core.settle(core.handle(.windowCreated(Fixture.window(7, bundleID: "com.example.chat"))))
        _ = core.settle(core.perform(.workspace(Fixture.ws3)))
        _ = core.settle(core.perform(.workspace(Fixture.ws1)))
        _ = core.handle(.windowFocused(7))
        #expect(core.state.activeWorkspace == Fixture.ws3)
    }
}

/// Persisting the parked set, WM-fullscreen floating frames, recovery and monitor changes.
@Suite struct WMCoreParkingEdgeCaseTests {
    @Test func reassertAfterRestoreAllReemitsPersistHidden() {
        var core = twoWindowCore()
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        let parked = core.persistHiddenEffects().persisted
        #expect(parked == nil)  // nothing changed since the switch persisted it
        _ = core.restoreAllEffects()  // pause: the windows come back behind the core's back
        let resumed = core.apply(config: CoreConfig(layout: Fixture.layout(), rules: RuleSet(rules: [])))
        #expect(resumed.persisted?.map(\.windowID) == [1, 2])
    }

    @Test func firstReconcileOverwritesStaleHiddenFile() {
        var core = Fixture.core()
        let effects = core.handle(.appLaunched(AppInfo(pid: 100, bundleID: nil, name: nil), windows: []))
        #expect(effects == [.persistHidden([])])
        #expect(core.handle(.appLaunched(AppInfo(pid: 101, bundleID: nil, name: nil), windows: [])).isEmpty)
    }

    @Test func wmFullscreenFloatingWindowKeepsFloatingFrameAcrossWorkspaceSwitch() {
        var core = Fixture.core()
        let frame = Rect(x: 100, y: 500, width: 300, height: 200)
        _ = core.settle(core.handle(.windowCreated(Fixture.window(4, frame: frame, traits: Fixture.dialog))))
        _ = core.handle(.windowFocused(4))
        _ = core.settle(core.perform(.toggleFullscreen))
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        #expect(isClose(core.state.windows[4]?.floatingFrame?.denormalized(in: Fixture.frame), frame))
        let back = core.perform(.workspace(Fixture.ws1))
        #expect(back.setFrames == [4: Fixture.visible])
        _ = core.settle(back)
        #expect(isClose(core.perform(.toggleFullscreen).setFrames[4], frame))
    }

    @Test func recoverThenAppLaunchedForTiledWindowWritesOnlyLayoutFrame() {
        var core = Fixture.core()
        let restore = Rect(x: 100, y: 100, width: 600, height: 400)
        let origin = Point(x: 1439, y: 100)
        let parked = Fixture.window(1, frame: Rect(origin: origin, size: restore.size))
        let record = HiddenWindowRecord(
            windowID: 1, pid: 100, bundleID: nil, parkedOrigin: origin, restoreFrame: restore)
        #expect(core.recover(from: [record], current: [parked]) == [.setFrame(1, restore, animated: false)])
        let effects = core.handle(.appLaunched(AppInfo(pid: 100, bundleID: nil, name: nil), windows: [parked]))
        #expect(effects.setFrames == [1: Fixture.visible])
        #expect(effects.setPositions.isEmpty)
        #expect(core.state.windows[1]?.lastObserved == restore)
    }

    @Test func monitorsChangedRepositionsParkedWindowsAndScalesShownFloating() {
        let chatRule = Rule(appID: "com.example.chat", title: nil, float: nil, ignore: false, workspace: Fixture.ws2)
        var core = Fixture.core(rules: [chatRule])
        let floating = Rect(x: 144, y: 90, width: 432, height: 270)
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(2, frame: floating, traits: Fixture.dialog))))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3, bundleID: "com.example.chat"))))
        #expect(core.isParked(3))

        let bigFrame = Rect(x: 0, y: 0, width: 2880, height: 1800)
        let bigVisible = Rect(x: 0, y: 25, width: 2880, height: 1775)
        let big = Monitor(id: MonitorID(rawValue: 2), frame: bigFrame, visibleFrame: bigVisible, isMain: true)
        let effects = core.handle(.monitorsChanged([big]))
        // Window 3's slot grew with the monitor: it is resized where it is parked, at once.
        #expect(effects.setPositions.isEmpty)
        #expect(
            effects.setParkedFrames
                == [3: Rect(origin: Fixture.parkedOriginRight(in: bigVisible), size: bigVisible.size)])
        #expect(effects.setFrames[1] == bigVisible)
        #expect(isClose(effects.setFrames[2], Rect(x: 288, y: 180, width: 864, height: 540)))
    }
}

/// Frame reports that race with tuggler's own writes.
@Suite struct WMCoreWriteRaceTests {
    @Test func floatingWindowIgnoresIntermediateFrameOfOwnResize() {
        var core = Fixture.core()
        let frame = Rect(x: 100, y: 500, width: 300, height: 200)
        _ = core.settle(core.handle(.windowCreated(Fixture.window(4, frame: frame, traits: Fixture.dialog))))
        _ = core.handle(.windowFocused(4))
        _ = core.settle(core.perform(.toggleFullscreen))
        let target = core.perform(.toggleFullscreen).setFrames[4]!
        // The write moves the window first; the report still carries the fullscreen size.
        let intermediate = Rect(origin: target.origin, size: Fixture.visible.size)
        #expect(core.handle(.windowFrameChanged(4, intermediate)).isEmpty)
        #expect(isClose(core.state.windows[4]?.floatingFrame?.denormalized(in: Fixture.frame), frame))
        _ = core.handle(.frameApplied(4, requested: target, actual: target))
        #expect(core.state.windows[4]?.lastObserved == target)
        // Once the write is read back, a real move is adopted again.
        let dragged = Rect(x: 600, y: 300, width: 300, height: 200)
        #expect(core.handle(.windowFrameChanged(4, dragged)).isEmpty)
        #expect(core.state.windows[4]?.floatingFrame == UnitRect(dragged, in: Fixture.frame))
    }

    @Test func floatingWindowAdoptsReadBackThatMissedTarget() {
        var core = Fixture.core()
        let frame = Rect(x: 100, y: 500, width: 300, height: 200)
        _ = core.settle(core.handle(.windowCreated(Fixture.window(4, frame: frame, traits: Fixture.dialog))))
        _ = core.handle(.windowFocused(4))
        _ = core.settle(core.perform(.toggleFullscreen))
        let target = core.perform(.toggleFullscreen).setFrames[4]!
        let enforced = Rect(origin: target.origin, size: Size(width: 350, height: 200))  // app minimum width
        _ = core.handle(.frameApplied(4, requested: target, actual: enforced))
        #expect(core.state.windows[4]?.lastRequested == enforced)
        #expect(core.state.windows[4]?.floatingFrame == UnitRect(enforced, in: Fixture.frame))
    }

    /// A floating window 4 that was WM-fullscreen and is being written back to `frame`; returns that write.
    private func floatingWriteInFlight(_ core: inout WMCore, frame: Rect) -> Rect {
        _ = core.settle(core.handle(.windowCreated(Fixture.window(4, frame: frame, traits: Fixture.dialog))))
        _ = core.handle(.windowFocused(4))
        _ = core.settle(core.perform(.toggleFullscreen))
        return core.perform(.toggleFullscreen).setFrames[4]!
    }

    @Test func failedWriteLetsFloatingWindowAdoptMovesAgain() {
        var core = Fixture.core()
        let target = floatingWriteInFlight(&core, frame: Rect(x: 100, y: 500, width: 300, height: 200))
        #expect(core.handle(.frameApplied(4, requested: target, actual: nil)).logs.count == 1)
        let dragged = Rect(x: 600, y: 300, width: 300, height: 200)
        _ = core.handle(.windowFrameChanged(4, dragged))
        #expect(core.state.windows[4]?.floatingFrame == UnitRect(dragged, in: Fixture.frame))
    }

    @Test func reportAtTargetStandsInForLostReadBack() {
        var core = Fixture.core()
        let target = floatingWriteInFlight(&core, frame: Rect(x: 100, y: 500, width: 300, height: 200))
        #expect(core.handle(.windowFrameChanged(4, target)).isEmpty)
        let dragged = Rect(x: 600, y: 300, width: 300, height: 200)
        _ = core.handle(.windowFrameChanged(4, dragged))
        #expect(core.state.windows[4]?.floatingFrame == UnitRect(dragged, in: Fixture.frame))
    }

    @Test func reassertKeepsFloatingWindowMovedWhileItsWriteHadNoReadBack() {
        var core = Fixture.core()
        _ = floatingWriteInFlight(&core, frame: Rect(x: 100, y: 500, width: 300, height: 200))
        // Paused: the write was dropped and never read back; the user moves the window meanwhile.
        let moved = Rect(x: 600, y: 300, width: 300, height: 200)
        #expect(core.handle(.windowFrameChanged(4, moved)).isEmpty)
        let resumed = core.apply(config: CoreConfig(layout: Fixture.layout(), rules: RuleSet(rules: [])))
        #expect(isClose(resumed.setFrames[4], moved))
        #expect(isClose(core.state.windows[4]?.floatingFrame?.denormalized(in: Fixture.frame), moved))
        #expect(core.state.windows[4]?.frameWrite == .awaitingReadBack)
    }

    @Test func dragEventsBeforeReadBackDoNotLeaveObservedAtTarget() {
        var core = Fixture.core()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        let firstDrag = Rect(x: 50, y: 75, width: 1440, height: 875)
        let laterDrag = Rect(x: 80, y: 105, width: 1440, height: 875)
        #expect(core.handle(.windowFrameChanged(1, firstDrag)) == [.setFrame(1, Fixture.visible, animated: false)])
        // The drag goes on before the re-applied write's read-back arrives.
        #expect(core.handle(.windowFrameChanged(1, laterDrag)).isEmpty)
        #expect(core.handle(.frameApplied(1, requested: Fixture.visible, actual: Fixture.visible)).isEmpty)
        #expect(core.state.windows[1]?.lastObserved == laterDrag)
        #expect(core.state.windows[1]?.reapplyBudget == 0)
        // The user won this drag: the window is not fought over again.
        #expect(core.handle(.windowFrameChanged(1, Rect(x: 120, y: 145, width: 1440, height: 875))).isEmpty)
    }
}
