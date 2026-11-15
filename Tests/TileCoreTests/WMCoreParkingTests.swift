import Testing
@testable import TileCore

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
        #expect(effects == [.setFrame(1, restore)])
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
        #expect(effects == [.setFrame(1, Rect(x: 840, y: 25, width: 600, height: 400))])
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
