import Testing
@testable import TugglerCore

/// Focus, swap, resize and the whole-tree commands on `Fixture.threeWindows` (1 top left, 3 bottom left,
/// 2 right).
@Suite struct WMCoreCommandTests {
    // MARK: - focus

    @Test(arguments: [
        (WindowID(1), Direction.east, WindowID(2)),
        (WindowID(1), Direction.south, WindowID(3)),
        (WindowID(3), Direction.north, WindowID(1)),
        (WindowID(3), Direction.east, WindowID(2)),
        // 1 and 3 both touch 2's west edge; 1 overlaps it by one more point.
        (WindowID(2), Direction.west, WindowID(1)),
    ])
    func focusMovesToNeighbor(from: WindowID, direction: Direction, to: WindowID) {
        var core = Fixture.threeWindows(focused: from)
        #expect(core.perform(.focus(direction)) == [.focus(to)])
        #expect(core.state.focused == to)
        #expect(core.state.workspaces[Fixture.ws1]?.lastFocusedTiled == to)
    }

    @Test func focusPrefersTheMostRecentlyFocusedAdjacentWindow() {
        var core = Fixture.threeWindows(focused: 3)
        _ = core.handle(.windowFocused(2))
        #expect(core.perform(.focus(.west)) == [.focus(3)])
        #expect(core.perform(.focus(.east)) == [.focus(2)])
        #expect(core.perform(.focus(.west)) == [.focus(3)])
    }

    @Test func focusSkipsARecentWindowThatIsNoLongerValid() {
        var core = Fixture.threeWindows(focused: 3)
        _ = core.handle(.windowFocused(2))
        _ = core.settle(core.handle(.windowMinimized(3, true)))
        #expect(core.perform(.focus(.west)) == [.focus(1)])
    }

    @Test func focusIgnoresARecentWindowThatIsNotAdjacent() {
        // 2 was focused last, but from 3 only 1 lies north.
        var core = Fixture.threeWindows(focused: 2)
        _ = core.handle(.windowFocused(3))
        #expect(core.perform(.focus(.north)) == [.focus(1)])
    }

    @Test(arguments: [
        (WindowID(1), Direction.west), (WindowID(1), Direction.north), (WindowID(2), Direction.east),
        (WindowID(3), Direction.south),
    ])
    func focusAtEdgeDoesNothing(from: WindowID, direction: Direction) {
        var core = Fixture.threeWindows(focused: from)
        #expect(core.perform(.focus(direction)).isEmpty)
        #expect(core.state.focused == from)
    }

    @Test func focusWithoutFocusedWindowDoesNothing() {
        var core = Fixture.threeWindows()
        _ = core.handle(.windowFocused(nil))
        #expect(core.perform(.focus(.east)).isEmpty)
    }

    // MARK: - close

    @Test func closeTargetsTheFocusedWindow() {
        var core = Fixture.threeWindows(focused: 2)
        #expect(core.perform(.close) == [.close(2)])
    }

    @Test func closeWithoutFocusedWindowDoesNothing() {
        var core = Fixture.threeWindows()
        _ = core.handle(.windowFocused(nil))
        #expect(core.perform(.close).isEmpty)
    }

    // MARK: - swap

    @Test func swapExchangesLeavesAndKeepsFocusOnMovedWindow() {
        var core = Fixture.threeWindows(focused: 1)
        let effects = core.perform(.swap(.east))
        #expect(effects.setFrames == [1: Fixture.right, 2: Fixture.topLeft])
        #expect(effects.focused.isEmpty)
        #expect(core.state.focused == 1)
    }

    @Test func swapPrefersTheMostRecentlyFocusedAdjacentWindow() {
        var core = Fixture.threeWindows(focused: 3)
        _ = core.handle(.windowFocused(2))
        let effects = core.perform(.swap(.west))
        #expect(effects.setFrames == [2: Fixture.bottomLeft, 3: Fixture.right])
    }

    @Test func swapAtEdgeDoesNothing() {
        var core = Fixture.threeWindows(focused: 1)
        let before = core.state
        #expect(core.perform(.swap(.west)).isEmpty)
        #expect(core.state == before)
    }

    // MARK: - resize

    @Test func resizeGrowsFocusedSideTowardDirection() {
        var core = Fixture.threeWindows(focused: 1)
        let effects = core.perform(.resize(.east, delta: 0.1))
        #expect(
            effects.setFrames == [
                1: Rect(x: 0, y: 25, width: 864, height: 438),
                3: Rect(x: 0, y: 463, width: 864, height: 437),
                2: Rect(x: 864, y: 25, width: 576, height: 875),
            ])
    }

    @Test func negativeResizeShrinks() {
        var core = Fixture.threeWindows(focused: 2)
        let effects = core.perform(.resize(.west, delta: -0.1))
        #expect(effects.setFrames[2] == Rect(x: 864, y: 25, width: 576, height: 875))
    }

    @Test func resizeWithoutSuitableAncestorDoesNothing() {
        var core = Fixture.threeWindows(focused: 1)
        #expect(core.perform(.resize(.west, delta: 0.1)).isEmpty)
        #expect(core.perform(.resize(.north, delta: 0.1)).isEmpty)
    }

    // MARK: - rotate, flip, balance

    @Test func rotateTurnsTheRootClockwise() {
        var core = Fixture.threeWindows()
        let effects = core.perform(.rotate(.cw90))
        #expect(
            effects.setFrames == [
                3: Rect(x: 0, y: 25, width: 720, height: 438),
                1: Rect(x: 720, y: 25, width: 720, height: 438),
                2: Rect(x: 0, y: 463, width: 1440, height: 437),
            ])
    }

    @Test func rotatingFourTimesRestoresTheLayout() {
        var core = Fixture.threeWindows()
        for _ in 0..<4 { _ = core.settle(core.perform(.rotate(.cw90))) }
        #expect(core.state.windows[1]?.lastRequested == Fixture.topLeft)
        #expect(core.state.windows[2]?.lastRequested == Fixture.right)
        #expect(core.state.windows[3]?.lastRequested == Fixture.bottomLeft)
    }

    @Test func flipHorizontalMirrorsLeftAndRight() {
        var core = Fixture.threeWindows()
        let effects = core.perform(.flip(.horizontal))
        #expect(
            effects.setFrames == [
                2: Fixture.left,
                1: Rect(x: 720, y: 25, width: 720, height: 438),
                3: Rect(x: 720, y: 463, width: 720, height: 437),
            ])
    }

    @Test func flipVerticalMirrorsTopAndBottom() {
        var core = Fixture.threeWindows()
        let effects = core.perform(.flip(.vertical))
        #expect(effects.setFrames == [3: Fixture.topLeft, 1: Fixture.bottomLeft])
    }

    @Test func balanceGivesEqualShares() {
        var core = Fixture.threeWindows()
        let effects = core.perform(.balance)
        #expect(
            effects.setFrames == [
                1: Rect(x: 0, y: 25, width: 960, height: 438),
                3: Rect(x: 0, y: 463, width: 960, height: 437),
                2: Rect(x: 960, y: 25, width: 480, height: 875),
            ])
    }

    @Test func treeCommandsWorkWithFloatingFocus() {
        var core = Fixture.threeWindows()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(4, traits: Fixture.dialog))))
        _ = core.handle(.windowFocused(4))
        let effects = core.perform(.rotate(.r180))
        #expect(Set(effects.setFrames.keys) == [1, 2, 3])
    }

    @Test func treeCommandsOnEmptyWorkspaceDoNothing() {
        var core = Fixture.core()
        // The first reconcile always persists the (empty) parked set.
        #expect(core.perform(.rotate(.cw90)) == [.persistHidden([])])
        #expect(core.perform(.flip(.vertical)).isEmpty)
        #expect(core.perform(.balance).isEmpty)
    }

    // MARK: - floating focused window

    @Test func floatingWindowFocusesFromItsOwnFrame() {
        var core = Fixture.threeWindows()
        let frame = Rect(x: 100, y: 500, width: 300, height: 200)
        _ = core.settle(core.handle(.windowCreated(Fixture.window(4, frame: frame, traits: Fixture.dialog))))
        _ = core.handle(.windowFocused(4))
        // 2's west edge lies beyond the floating window's east edge; 1 and 3 do not.
        #expect(core.perform(.focus(.west)).isEmpty)
        #expect(core.perform(.focus(.east)) == [.focus(2)])
    }

    @Test func leafCommandsIgnoreFloatingFocusedWindow() {
        var core = Fixture.threeWindows()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(4, traits: Fixture.dialog))))
        _ = core.handle(.windowFocused(4))
        let before = core.state
        #expect(core.perform(.swap(.east)).isEmpty)
        #expect(core.perform(.resize(.east, delta: 0.1)).isEmpty)
        #expect(core.perform(.presel(.east, ratio: nil)).isEmpty)
        #expect(core.state == before)
    }
}
