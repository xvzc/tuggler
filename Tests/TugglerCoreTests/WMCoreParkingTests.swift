import Testing
@testable import TugglerCore

@Suite struct WMCoreParkingTests {
    private static let parkedOrigin = Fixture.parkedOrigin(width: Fixture.visible.width)

    /// Window 1 tiled on workspace 1, then parked by switching to workspace 2 (park write not yet applied).
    private func parkedCore() -> WMCore {
        var core = Fixture.core()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1, bundleID: "com.example.clamps"))))
        _ = core.perform(.workspace(Fixture.ws2))
        return core
    }

    @Test func clampedParkUpdatesParkedOriginAndPersists() {
        var core = parkedCore()
        let requested = Rect(origin: Self.parkedOrigin, size: Fixture.visible.size)
        // macOS keeps part of the window on screen.
        let clampedOrigin = Point(x: Self.parkedOrigin.x + 60, y: Self.parkedOrigin.y)
        let actual = Rect(origin: clampedOrigin, size: Fixture.visible.size)
        let effects = core.handle(.frameApplied(1, requested: requested, actual: actual))
        #expect(core.state.windows[1]?.visibility == .parked(origin: clampedOrigin, restore: Fixture.visible))
        #expect(effects.persisted?.first?.parkedOrigin == clampedOrigin)
        #expect(effects.logs.count == 1)
        #expect(effects.logs.first?.contains("clamped") == true)
        #expect(effects.logs.first?.contains("com.example.clamps") == true)
    }

    @Test func revealRectIsTheOnScreenCornerOfAParkedWindow() {
        let core = parkedCore()
        #expect(core.parkedRevealRects == [Rect(x: 0, y: Fixture.visible.maxY - 1, width: 1, height: 1)])
    }

    @Test func revealRectGrowsWhenAnAppClampsTheParkedWindow() {
        var core = parkedCore()
        let requested = Rect(origin: Self.parkedOrigin, size: Fixture.visible.size)
        let clampedOrigin = Point(x: Self.parkedOrigin.x + 60, y: Self.parkedOrigin.y)
        _ = core.handle(.frameApplied(1, requested: requested, actual: Rect(origin: clampedOrigin, size: requested.size)))
        #expect(core.parkedRevealRects == [Rect(x: 0, y: Fixture.visible.maxY - 1, width: 61, height: 1)])
    }

    @Test func noRevealRectsWhenNothingIsParked() {
        var core = Fixture.core()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        #expect(core.parkedRevealRects.isEmpty)
    }

    @Test func clampIsLoggedOncePerWindow() {
        var core = parkedCore()
        let requested = Rect(origin: Self.parkedOrigin, size: Fixture.visible.size)
        let actual = Rect(origin: Point(x: Self.parkedOrigin.x, y: Self.parkedOrigin.y - 31), size: Fixture.visible.size)
        #expect(core.handle(.frameApplied(1, requested: requested, actual: actual)).logs.count == 1)
        _ = core.settle(core.perform(.workspace(Fixture.ws1)))
        _ = core.perform(.workspace(Fixture.ws2))
        let again = core.handle(.frameApplied(1, requested: requested, actual: actual))
        #expect(again.logs.isEmpty)
        #expect(core.state.windows[1]?.visibility == .parked(origin: actual.origin, restore: Fixture.visible))
    }

    @Test func parkWithinToleranceChangesNothing() {
        var core = parkedCore()
        let requested = Rect(origin: Self.parkedOrigin, size: Fixture.visible.size)
        let actual = Rect(x: Self.parkedOrigin.x + 1.5, y: Self.parkedOrigin.y, width: 1440, height: 875)
        #expect(core.handle(.frameApplied(1, requested: requested, actual: actual)).isEmpty)
        #expect(core.state.windows[1]?.visibility == .parked(origin: Self.parkedOrigin, restore: Fixture.visible))
    }

    @Test func staleLayoutReadBackOfParkedWindowIsIgnored() {
        var core = parkedCore()
        #expect(core.handle(.frameApplied(1, requested: Fixture.visible, actual: Fixture.visible)).isEmpty)
        #expect(core.isParked(1))
    }

    @Test func parksEarlierWorkspacesLeftAndLaterOnesRight() {
        var core = Fixture.core()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        _ = core.settle(core.perform(.workspace(Fixture.ws3)))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3))))
        let effects = core.perform(.workspace(Fixture.ws2))
        // Window 1 already sits on the left, where workspace 1 belongs, so only window 3 is written.
        #expect(effects.contains(.setPosition(3, Fixture.parkedOriginRight(), animated: true)))
        #expect(effects.setPositions.keys.sorted() == [3])
        #expect(core.state.windows[1]?.visibility == .parked(origin: Self.parkedOrigin, restore: Fixture.visible))
    }

    @Test func parkedWindowChangingSidesMovesWithoutAnimation() {
        var core = Fixture.core()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(2))))
        _ = core.settle(core.perform(.workspace(Fixture.ws3)))
        #expect(core.state.windows[2]?.visibility == .parked(origin: Self.parkedOrigin, restore: Fixture.visible))
        // Workspace 2 now lies after the active one: its parked window jumps to the right corner.
        let effects = core.perform(.workspace(Fixture.ws1))
        #expect(effects.contains(.setPosition(2, Fixture.parkedOriginRight(), animated: false)))
        #expect(effects.setPositions.keys.sorted() == [2])
    }

    @Test func parkSideMovesRightWhenAMonitorIsOnTheLeft() {
        let other = Monitor(
            id: MonitorID(rawValue: 2), frame: Rect(x: -1920, y: 0, width: 1920, height: 1080),
            visibleFrame: Rect(x: -1920, y: 0, width: 1920, height: 1080), isMain: false)
        var core = Fixture.core(monitors: [Fixture.main, other])
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        let effects = core.perform(.workspace(Fixture.ws2))
        #expect(effects.setPositions == [1: Point(x: Fixture.visible.maxX - 1, y: Fixture.visible.maxY - 1)])
    }

    @Test func restoreAllUnparksEveryParkedWindowInsideVisibleFrame() {
        var core = Fixture.core()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        let floating = Rect(x: 144, y: 90, width: 432, height: 270)
        _ = core.handle(.windowCreated(Fixture.window(2, frame: floating, traits: Fixture.dialog)))
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        // A tiled restore frame partly outside the visible frame is moved back inside.
        if case .parked(let origin, _) = core.state.windows[1]!.visibility {
            core.state.windows[1]!.visibility = .parked(
                origin: origin, restore: Rect(x: 1200, y: 0, width: 400, height: 300))
        }
        let effects = core.restoreAllEffects()
        #expect(effects.count == 2)
        #expect(effects.setFrames[1] == Rect(x: 1040, y: 25, width: 400, height: 300))
        #expect(effects.setFrames[2]!.isApproximatelyEqual(to: floating, tolerance: 0.001))
        #expect(core.isParked(1))  // non-mutating
    }

    @Test func restoreAllWithNothingParkedIsEmpty() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1)))
        #expect(core.restoreAllEffects().isEmpty)
    }

    @Test func applyConfigRelayoutsAndRewritesParkPositions() {
        let rule = Rule(appID: "x", title: nil, float: nil, ignore: false, workspace: Fixture.ws2)
        var core = Fixture.core(rules: [rule])
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(2))))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3, bundleID: "x"))))
        let newRule = Rule(appID: "y", title: nil, float: nil, ignore: false, workspace: Fixture.ws3)
        let effects = core.apply(
            config: CoreConfig(layout: Fixture.layout(gap: 10), rules: RuleSet(rules: [rule, newRule])))
        #expect(effects.setFrames == [
            1: Rect(x: 0, y: 25, width: 715, height: 875), 2: Rect(x: 725, y: 25, width: 715, height: 875),
        ])
        #expect(effects.setPositions.keys.sorted() == [3])
        #expect(effects.preselPreviews == [nil])
        // New rules apply to windows created from now on.
        _ = core.handle(.windowCreated(Fixture.window(4, bundleID: "y")))
        #expect(core.state.windows[4]?.workspace == Fixture.ws3)
    }
}

@Suite struct WMCoreRecoveryTests {
    private let restore = Rect(x: 100, y: 100, width: 600, height: 400)
    private let origin = Point(x: 1439, y: 100)

    private func record(_ id: WindowID, pid: ProcessID = 100) -> HiddenWindowRecord {
        HiddenWindowRecord(windowID: id, pid: pid, bundleID: nil, parkedOrigin: origin, restoreFrame: restore)
    }

    private func current(_ id: WindowID, pid: ProcessID = 100, at point: Point) -> WindowInfo {
        Fixture.window(id, pid: pid, frame: Rect(origin: point, size: restore.size), traits: Fixture.dialog)
    }

    @Test func recoversWindowsStillAtParkedOrigin() {
        var core = Fixture.core()
        let effects = core.recover(
            from: [record(1)], current: [current(1, at: Point(x: origin.x + 1.5, y: origin.y - 1))])
        #expect(effects == [.setFrame(1, restore, animated: false)])
    }

    @Test func ignoresWindowsNotAtParkedOrigin() {
        var core = Fixture.core()
        let effects = core.recover(from: [record(1)], current: [current(1, at: Point(x: 500, y: 100))])
        #expect(effects.setFrames.isEmpty)
    }

    @Test func ignoresMissingWindowsAndReusedIDsFromOtherProcesses() {
        var core = Fixture.core()
        let effects = core.recover(
            from: [record(1), record(2)], current: [current(2, pid: 999, at: origin)])
        #expect(effects.isEmpty)
    }

    @Test func clampsRestoreFrameIntoVisibleFrame() {
        var core = Fixture.core()
        var offscreen = record(1)
        offscreen.restoreFrame = Rect(x: 1300, y: 0, width: 600, height: 400)
        let effects = core.recover(from: [offscreen], current: [current(1, at: origin)])
        #expect(effects == [.setFrame(1, Rect(x: 840, y: 25, width: 600, height: 400), animated: false)])
    }

    @Test func laterAdoptionUsesRecoveredFrameInsteadOfParkedOne() {
        var core = Fixture.core()
        let parked = current(1, at: origin)
        _ = core.recover(from: [record(1)], current: [parked])
        let effects = core.handle(.appLaunched(AppInfo(pid: 100, bundleID: nil, name: nil), windows: [parked]))
        #expect(effects.setFrames.isEmpty)
        #expect(core.state.windows[1]?.lastObserved == restore)
        #expect(core.state.windows[1]?.floatingFrame == UnitRect(restore, in: Fixture.frame))
    }
}

/// Parked windows take their slot's size off screen, so they reappear without resizing.
@Suite struct WMCoreParkedSizeTests {
    /// Windows 1 and 2 tiled side by side on workspace 1, settled, with 2 focused.
    private func twoWindows() -> WMCore {
        var core = Fixture.core()
        for id: WindowID in [1, 2] { _ = core.settle(core.handle(.windowCreated(Fixture.window(id)))) }
        _ = core.handle(.windowFocused(2))
        return core
    }

    private func slots(_ core: WMCore, _ workspace: WorkspaceIndex) -> [WindowID: Rect] {
        core.layoutTargets(of: workspace, on: Fixture.main)
    }

    @Test func sentWindowParksAtItsSizeThenResizesAfterArrival() {
        var core = twoWindows()
        let before = core.state.windows[2]!.lastObserved
        let effects = core.perform(.sendToWorkspace(Fixture.ws2))
        #expect(effects.setPositions[2] == Fixture.parkedOriginRight())
        #expect(effects.setParkedFrames.isEmpty)
        #expect(core.state.windows[2]?.parkedSize == before.size)

        let arrival = core.settle(effects)
        #expect(arrival.setParkedFrames == [2: Rect(origin: Fixture.parkedOriginRight(), size: Fixture.visible.size)])
        #expect(core.state.windows[2]?.visibility == .parked(origin: Fixture.parkedOriginRight(), restore: Fixture.visible))
        // Settled at its slot size: nothing more is written.
        #expect(core.settle(arrival).isEmpty)
        // Back on workspace 2 only the position changes.
        #expect(core.perform(.workspace(Fixture.ws2)).setFrames[2] == Fixture.visible)
    }

    @Test func noResizeWhenTheSizeAlreadyMatches() {
        var core = twoWindows()
        let effects = core.perform(.workspace(Fixture.ws2))
        #expect(Set(effects.setPositions.keys) == [1, 2])
        let arrival = core.settle(effects)
        #expect(arrival.setParkedFrames.isEmpty)
        #expect(arrival.setPositions.isEmpty)
    }

    @Test func parkedWindowsResizeWhenAWindowJoinsTheirWorkspace() throws {
        var core = twoWindows()
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3))))
        _ = core.handle(.windowFocused(3))
        // Window 3 joins workspace 1, which lies before workspace 2: everything parks on the left.
        let effects = core.perform(.sendToWorkspace(Fixture.ws1))
        let slots = slots(core, Fixture.ws1)
        #expect(slots.count == 3)
        for id: WindowID in [1, 2] where core.state.windows[id]!.parkedSize != slots[id]!.size {
            let slot = try #require(slots[id])
            #expect(effects.setParkedFrames[id] == Rect(origin: Fixture.parkedOrigin(width: slot.width), size: slot.size))
        }
        #expect(!effects.setParkedFrames.isEmpty)
        #expect(effects.setPositions[3] != nil)
    }

    @Test func leftOriginUsesTheTargetWidth() throws {
        var core = twoWindows()
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        // Alone on workspace 2, window 3 fills the screen.
        _ = core.settle(core.handle(.windowCreated(Fixture.window(3))))
        _ = core.handle(.windowFocused(3))
        let effects = core.perform(.sendToWorkspace(Fixture.ws1))
        // Slides away at its own width...
        #expect(effects.setPositions[3] == Fixture.parkedOrigin(width: Fixture.visible.width))
        // ...and is resized on arrival, its origin moved so the same sliver stays on screen.
        let slot = try #require(slots(core, Fixture.ws1)[3])
        #expect(slot.width < Fixture.visible.width)
        let arrival = core.settle(effects)
        #expect(arrival.setParkedFrames[3] == Rect(origin: Fixture.parkedOrigin(width: slot.width), size: slot.size))
        // Resized in the bottom-right corner, where it grows and shrinks out of sight, then put back.
        #expect(arrival.contains { if case .setParkedFrame(3, _, through: Fixture.parkedOriginRight()) = $0 { true } else { false } })
        #expect(core.parkedRevealRects.contains(Rect(x: 0, y: Fixture.visible.maxY - 1, width: 1, height: 1)))
    }

    @Test func parkedWindowsResizeWhenAWindowLeavesTheirWorkspace() {
        var core = twoWindows()
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        let effects = core.handle(.windowDestroyed(2))
        #expect(effects.setParkedFrames == [1: Rect(origin: Fixture.parkedOrigin(width: Fixture.visible.width), size: Fixture.visible.size)])
    }

    @Test func refusedParkedSizeIsNotRequestedAgain() {
        var core = twoWindows()
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        let resize = core.handle(.windowDestroyed(2))
        let requested = try! #require(resize.setParkedFrames[1])
        // The app keeps its minimum width.
        let actual = Rect(origin: requested.origin, size: Size(width: 900, height: requested.height))
        _ = core.handle(.frameApplied(1, requested: requested, actual: actual))
        #expect(core.state.windows[1]?.parkedSize == actual.size)
        // A later pass with the same layout does not ask again.
        #expect(core.perform(.workspace(Fixture.ws3)).setParkedFrames.isEmpty)
    }
}

@Suite struct WMCoreParkedResizeThroughTests {
    @Test func aMonitorOnTheRightKeepsTheResizeInPlace() {
        let right = Monitor(
            id: MonitorID(rawValue: 2), frame: Rect(x: 1440, y: 0, width: 1440, height: 900),
            visibleFrame: Rect(x: 1440, y: 0, width: 1440, height: 900), isMain: false)
        var core = Fixture.core(monitors: [Fixture.main, right])
        for id: WindowID in [1, 2] { _ = core.settle(core.handle(.windowCreated(Fixture.window(id)))) }
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        let effects = core.handle(.windowDestroyed(2))
        let resize = effects.compactMap { if case .setParkedFrame(1, let rect, let through) = $0 { (rect, through) } else { nil } }
        #expect(resize.count == 1)
        #expect(resize.first?.1 == resize.first?.0.origin)
    }
}
