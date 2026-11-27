import Testing
@testable import TugglerCore

private func isClose(_ a: Rect?, _ b: Rect) -> Bool {
    guard let a else { return false }
    return a.isApproximatelyEqual(to: b, tolerance: 0.001)
}

@Suite struct WMCoreWorkspaceTests {
    /// Windows 1 and 2 tiled side by side on workspace 1, writes applied, window 2 focused.
    private func twoWindowCore() -> WMCore {
        var core = Fixture.core()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(2))))
        _ = core.handle(.windowFocused(2))
        return core
    }

    @Test func startsOnWorkspace1WhenAllAreDefined() {
        let core = Fixture.core()
        #expect(core.state.activeWorkspace == Fixture.ws1)
    }

    @Test func startsOnLowestDefinedWorkspaceAndAdoptsStartupWindowsThere() throws {
        let ws9 = try #require(WorkspaceIndex(9))
        let config = CoreConfig(
            layout: Fixture.layout(), rules: RuleSet(rules: []), definedWorkspaces: [ws9, Fixture.ws2])
        var core = WMCore(config: config, monitors: [Fixture.main])
        #expect(core.state.activeWorkspace == Fixture.ws2)

        let app = AppInfo(pid: 100, bundleID: "com.example.app", name: nil)
        _ = core.settle(core.handle(.appLaunched(app, windows: [Fixture.window(1), Fixture.window(2)])))
        #expect(core.state.windows[1]?.workspace == Fixture.ws2)
        #expect(core.state.windows[2]?.workspace == Fixture.ws2)
        #expect(!core.isParked(1) && !core.isParked(2))
    }

    @Test func reloadKeepsTheActiveWorkspace() {
        var core = Fixture.core()
        _ = core.perform(.workspace(Fixture.ws3))
        _ = core.apply(
            config: CoreConfig(
                layout: Fixture.layout(), rules: RuleSet(rules: []), definedWorkspaces: [Fixture.ws1]))
        #expect(core.state.activeWorkspace == Fixture.ws3)
    }

    @Test func switchParksPreviousWorkspaceAfterPersistingIt() {
        var core = Fixture.core()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        let effects = core.perform(.workspace(Fixture.ws2))
        let origin = Fixture.parkedOrigin(width: Fixture.visible.width)
        let record = HiddenWindowRecord(
            windowID: 1, pid: 100, bundleID: "com.example.app", parkedOrigin: origin, restoreFrame: Fixture.visible)
        #expect(effects == [.persistHidden([record]), .setPosition(1, origin), .focusNone])
        #expect(core.state.activeWorkspace == Fixture.ws2)
        #expect(core.state.focused == nil)
    }

    @Test func switchBackUnparksAndFocusesLastFocused() {
        var core = twoWindowCore()
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        let effects = core.perform(.workspace(Fixture.ws1))
        #expect(effects == [
            .setFrame(1, Fixture.left), .setFrame(2, Fixture.right), .persistHidden([]), .focus(2),
        ])
        #expect(!core.isParked(1) && !core.isParked(2))
    }

    @Test func switchToActiveWorkspaceDoesNothing() {
        var core = twoWindowCore()
        #expect(core.perform(.workspace(Fixture.ws1)).isEmpty)
    }

    @Test func floatingFrameIsRestoredAfterSwitchingAway() {
        var core = Fixture.core()
        let frame = Rect(x: 144, y: 90, width: 432, height: 270)
        _ = core.handle(.windowCreated(Fixture.window(1, frame: frame, traits: Fixture.dialog)))
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        #expect(core.isParked(1))
        let back = core.perform(.workspace(Fixture.ws1))
        #expect(isClose(back.setFrames[1], frame))
    }

    @Test func floatingFrameIsRestoredProportionallyOnAChangedMonitor() {
        var core = Fixture.core()
        _ = core.handle(
            .windowCreated(Fixture.window(1, frame: Rect(x: 144, y: 90, width: 432, height: 270), traits: Fixture.dialog)))
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        let big = Rect(x: 0, y: 0, width: 2880, height: 1800)
        let bigVisible = Rect(x: 0, y: 50, width: 2880, height: 1750)
        _ = core.handle(.monitorsChanged([Monitor(id: MonitorID(rawValue: 1), frame: big, visibleFrame: bigVisible, isMain: true)]))
        let back = core.perform(.workspace(Fixture.ws1))
        #expect(isClose(back.setFrames[1], Rect(x: 288, y: 180, width: 864, height: 540)))
    }

    @Test func unparkedFloatingWindowStaysReachable() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1, frame: Rect(x: 100, y: 100, width: 400, height: 300), traits: Fixture.dialog)))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 1430, y: 100, width: 400, height: 300)))  // dragged mostly off
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        let back = core.perform(.workspace(Fixture.ws1))
        #expect(isClose(back.setFrames[1], Rect(x: 1400, y: 100, width: 400, height: 300)))
    }

    @Test func ruleWorkspaceParksNewWindowOnCreate() {
        let rule = Rule(appID: "com.example.chat", title: nil, float: nil, ignore: false, workspace: Fixture.ws3)
        var core = Fixture.core(rules: [rule])
        let frame = Rect(x: 100, y: 100, width: 400, height: 300)
        let effects = core.handle(.windowCreated(Fixture.window(7, bundleID: "com.example.chat", frame: frame)))
        let origin = Fixture.parkedOriginRight()
        #expect(effects.setFrames.isEmpty)
        #expect(effects.setPositions == [7: origin])
        #expect(effects.persisted?.map(\.windowID) == [7])
        #expect(core.state.windows[7]?.workspace == Fixture.ws3)
        #expect(core.state.workspaces[Fixture.ws3]?.tree.leaves == [7])
        // Parked at its own size; its restore frame is its slot on workspace 3.
        #expect(core.state.windows[7]?.visibility == .parked(origin: origin, restore: Fixture.visible))

        #expect(core.perform(.workspace(Fixture.ws3)).setFrames == [7: Fixture.visible])
    }

    @Test func sendMovesFocusedWindowAndFocusesSuccessor() {
        var core = twoWindowCore()
        let effects = core.perform(.sendToWorkspace(Fixture.ws2))
        #expect(effects.setFrames == [1: Fixture.visible])
        #expect(effects.setPositions == [2: Fixture.parkedOriginRight()])
        #expect(effects.focused == [1])
        #expect(core.state.focused == 1)
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [1])
        #expect(core.state.workspaces[Fixture.ws2]?.tree.leaves == [2])
        #expect(core.state.workspaces[Fixture.ws2]?.lastFocused == 2)

        let shown = core.perform(.workspace(Fixture.ws2))
        #expect(shown.setFrames == [2: Fixture.visible])
        #expect(shown.focused == [2])
    }

    @Test func sendWithFollowSwitchesAndFocusesTheMovedWindow() {
        var core = twoWindowCore()
        let effects = core.perform(.sendToWorkspace(Fixture.ws2, follow: true))
        #expect(core.state.activeWorkspace == Fixture.ws2)
        #expect(effects.setFrames == [2: Fixture.visible])
        #expect(effects.setPositions.keys.sorted() == [1])
        #expect(effects.focused == [2])
        #expect(core.state.focused == 2)
        #expect(core.state.workspaces[Fixture.ws2]?.tree.leaves == [2])
    }

    @Test func sendInsertsIntoTargetWorkspaceTree() {
        var core = twoWindowCore()
        _ = core.settle(core.perform(.sendToWorkspace(Fixture.ws2)))  // window 2 → workspace 2
        _ = core.handle(.windowFocused(1))
        _ = core.settle(core.perform(.sendToWorkspace(Fixture.ws2)))  // window 1 → workspace 2
        #expect(core.state.workspaces[Fixture.ws1]?.tree.root == nil)
        #expect(core.state.workspaces[Fixture.ws2]?.tree.leaves == [2, 1])
        #expect(core.state.focused == nil)
    }

    @Test func sendWithoutFocusOrToOwnWorkspaceDoesNothing() {
        var core = twoWindowCore()
        #expect(core.perform(.sendToWorkspace(Fixture.ws1)).isEmpty)
        _ = core.handle(.windowFocused(nil))
        #expect(core.perform(.sendToWorkspace(Fixture.ws2)).isEmpty)
    }

    @Test func externalFocusOnHiddenWorkspaceSwitchesWithoutFocusEffect() {
        var core = twoWindowCore()
        _ = core.settle(core.perform(.sendToWorkspace(Fixture.ws2)))
        let effects = core.handle(.windowFocused(2))
        #expect(core.state.activeWorkspace == Fixture.ws2)
        #expect(effects.setFrames == [2: Fixture.visible])
        #expect(effects.setPositions.keys.sorted() == [1])
        #expect(effects.focused.isEmpty)
        #expect(core.state.focused == 2)
    }

    @Test func unminimizingOnHiddenWorkspaceParksTheWindow() {
        var core = twoWindowCore()
        _ = core.handle(.windowMinimized(2, true))
        _ = core.settle(core.perform(.sendToWorkspace(Fixture.ws2)))  // focus is window 2's; moves window 2
        #expect(!core.isParked(2))
        let effects = core.handle(.windowMinimized(2, false))
        #expect(effects.setFrames.isEmpty)
        #expect(effects.setPositions.keys.sorted() == [2])
        #expect(core.isParked(2))
    }

    @Test func preselPreviewFollowsActiveWorkspace() {
        var core = Fixture.core()
        let rule = Rule(appID: "x", title: nil, float: nil, ignore: false, workspace: Fixture.ws2)
        _ = core.apply(config: CoreConfig(layout: Fixture.layout(), rules: RuleSet(rules: [rule])))
        _ = core.handle(.windowCreated(Fixture.window(5, bundleID: "x")))
        core.state.workspaces[Fixture.ws2]?.presel = Presel(target: 5, direction: .east, ratio: nil)
        #expect(core.perform(.workspace(Fixture.ws2)).preselPreviews == [Fixture.right])
        #expect(core.perform(.workspace(Fixture.ws1)).preselPreviews == [nil])
    }

    /// Property check: over a scripted sequence, a `.setFrame` never targets a window that is parked, and a
    /// `.setPosition` only targets parked windows; parked windows are exactly the visible windows of
    /// inactive workspaces.
    @Test func parkedWindowsNeverGetFrameWrites() {
        let chatRule = Rule(appID: "com.example.chat", title: nil, float: nil, ignore: false, workspace: Fixture.ws3)
        var core = Fixture.core(rules: [chatRule])
        let wide = Monitor(
            id: MonitorID(rawValue: 1), frame: Rect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: Rect(x: 0, y: 25, width: 1920, height: 1055), isMain: true)
        let steps: [(inout WMCore) -> [Effect]] = [
            { $0.handle(.windowCreated(Fixture.window(1))) },
            { $0.handle(.windowCreated(Fixture.window(2))) },
            { $0.handle(.windowCreated(Fixture.window(3, traits: Fixture.dialog))) },
            { $0.handle(.windowFocused(2)) },
            { $0.perform(.sendToWorkspace(Fixture.ws3)) },
            { $0.handle(.windowCreated(Fixture.window(4, bundleID: "com.example.chat"))) },
            { $0.handle(.windowFrameChanged(2, Rect(x: 5, y: 5, width: 50, height: 50))) },
            { $0.handle(.windowFocused(3)) },
            { $0.perform(.sendToWorkspace(Fixture.ws2)) },
            { $0.perform(.workspace(Fixture.ws3)) },
            { $0.handle(.windowCreated(Fixture.window(5))) },
            { $0.handle(.windowMinimized(5, true)) },
            { $0.perform(.workspace(Fixture.ws2)) },
            { $0.handle(.windowMinimized(5, false)) },
            { $0.apply(config: CoreConfig(layout: Fixture.layout(gap: 8), rules: RuleSet(rules: [chatRule]))) },
            { $0.handle(.monitorsChanged([wide])) },
            { $0.handle(.windowFrameChanged(4, Rect(x: 0, y: 0, width: 10, height: 10))) },
            { $0.handle(.windowFocused(1)) },
            { $0.handle(.windowDestroyed(2)) },
            { $0.handle(.windowNativeFullscreenChanged(3, true)) },
            { $0.perform(.workspace(Fixture.ws3)) },
            { $0.handle(.windowNativeFullscreenChanged(3, false)) },
            { $0.handle(.appTerminated(100)) },
        ]
        for (number, step) in steps.enumerated() {
            let effects = step(&core)
            let all = effects + core.settle(effects)
            for id in all.setFrames.keys {
                #expect(!core.isParked(id), "step \(number): setFrame for parked window \(id)")
            }
            for id in all.setPositions.keys {
                #expect(core.isParked(id), "step \(number): setPosition for shown window \(id)")
            }
            for (id, window) in core.state.windows where window.isParkable {
                #expect(
                    core.isParked(id) == (window.workspace != core.state.activeWorkspace),
                    "step \(number): window \(id) visibility does not match its workspace")
            }
        }
        #expect(core.state.windows.isEmpty)
    }
}
