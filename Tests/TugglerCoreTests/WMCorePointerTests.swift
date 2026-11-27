import Testing
@testable import TugglerCore

/// Mouse resizes of tiled windows and modifier drags. The fixture has no gap and no padding.
@Suite struct WMCorePointerTests {
    /// On window 1's title bar.
    private static let titleOfLeft = Point(x: 100, y: 35)

    /// 1 on the left, 2 on the right, both settled.
    private func twoWindows() -> WMCore {
        var core = Fixture.core()
        for id: WindowID in [1, 2] { _ = core.settle(core.handle(.windowCreated(Fixture.window(id)))) }
        return core
    }

    private func rootRatio(_ core: WMCore) -> Double? {
        if case .split(_, let ratio, _, _) = core.state.workspaces[Fixture.ws1]?.tree.root { ratio } else { nil }
    }

    // MARK: - Mouse resize

    @Test func resizeDuringPressMovesTheDividerAndLaysOutTheSiblingOnly() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        let dragged = Rect(x: 0, y: 25, width: 936, height: 875)
        let effects = core.handle(.windowFrameChanged(1, dragged))
        #expect(effects.setFrames == [2: Rect(x: 936, y: 25, width: 504, height: 875)])
        #expect(rootRatio(core) == 0.65)
        // The resized window is never written; its new slot counts as requested.
        #expect(core.state.windows[1]?.lastRequested == dragged)
    }

    @Test func reportsFollowContinuouslyAndAfterTheReleaseUntilItSettles() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.settle(core.handle(.windowFrameChanged(1, Rect(x: 0, y: 25, width: 936, height: 875))))
        _ = core.handle(.buttonReleased(at: Self.titleOfLeft))
        // The report trailing the release still moves the divider.
        let trailing = core.handle(.windowFrameChanged(1, Rect(x: 0, y: 25, width: 1000, height: 875)))
        #expect(trailing.setFrames == [2: Rect(x: 1000, y: 25, width: 440, height: 875)])
        _ = core.settle(trailing)
        #expect(core.handle(.releaseSettled).isEmpty)
        // Once settled, a change is snapped back to the adopted slot.
        let later = core.handle(.windowFrameChanged(1, Rect(x: 0, y: 25, width: 1100, height: 875)))
        #expect(later == [.setFrame(1, Rect(x: 0, y: 25, width: 1000, height: 875), animated: false)])
    }

    @Test func resizeWithoutAPressIsSnappedBack() {
        var core = twoWindows()
        let effects = core.handle(.windowFrameChanged(1, Rect(x: 0, y: 25, width: 936, height: 875)))
        #expect(effects == [.setFrame(1, Fixture.left, animated: false)])
        #expect(rootRatio(core) == 0.5)
    }

    // MARK: - Title-bar drag

    @Test func titleDragDuringPressIsNotSnappedBack() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        let moved = Rect(x: 30, y: 60, width: 720, height: 875)
        #expect(core.handle(.windowFrameChanged(1, moved)).isEmpty)
        // A later pause in the drag is not snapped back either.
        #expect(core.handle(.windowFrameChanged(1, Rect(x: 200, y: 90, width: 720, height: 875))).isEmpty)
        #expect(core.state.windows[1]?.lastObserved == Rect(x: 200, y: 90, width: 720, height: 875))
        #expect(core.pointer.titleDragging == 1)
        #expect(rootRatio(core) == 0.5)
    }

    @Test func titleDragReleasedOverAnotherSlotSwapsAtTheRelease() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 800, y: 60, width: 720, height: 875)))
        let released = core.handle(.buttonReleased(at: Point(x: 900, y: 75)))
        #expect(released.setFrames == [1: Fixture.right, 2: Fixture.left])
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [2, 1])
        // One write each: the read-backs end it.
        #expect(core.settle(released).isEmpty)
        #expect(core.handle(.windowFrameChanged(1, Fixture.right)).isEmpty)
        #expect(core.handle(.releaseSettled).isEmpty)
    }

    @Test func titleDragReleasedOverItsOwnSlotSnapsBack() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 60, y: 200, width: 720, height: 875)))
        #expect(core.handle(.buttonReleased(at: Point(x: 160, y: 215))) == [.setFrame(1, Fixture.left, animated: false)])
        #expect(rootRatio(core) == 0.5)
    }

    @Test func titleDragReleasedOutsideEverySlotSnapsBack() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 60, y: 0, width: 720, height: 875)))
        // Released in the menu bar.
        #expect(core.handle(.buttonReleased(at: Point(x: 160, y: 10))) == [.setFrame(1, Fixture.left, animated: false)])
    }

    @Test func titleDragBackHomeNeedsNoWrite() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 60, y: 200, width: 720, height: 875)))
        _ = core.handle(.windowFrameChanged(1, Fixture.left))
        #expect(core.handle(.buttonReleased(at: Self.titleOfLeft)).isEmpty)
        #expect(core.handle(.releaseSettled).isEmpty)
    }

    @Test func titleDragSwapsLiveWhenThePointerEntersAnotherSlot() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 300, y: 40, width: 720, height: 875)))
        // The other window moves into the vacated slot at once; the dragged one is never written.
        #expect(core.handle(.buttonDragged(to: Point(x: 900, y: 75))) == [.setFrame(2, Fixture.left, animated: false)])
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [2, 1])
        // Staying inside the new slot does not swap back.
        #expect(core.handle(.buttonDragged(to: Point(x: 950, y: 90))).isEmpty)
    }

    @Test func titleDragStartingOverAnotherSlotSwapsAtOnce() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        // The pointer is already over window 2 when the first frame report starts the drag.
        #expect(core.handle(.buttonDragged(to: Point(x: 900, y: 75))).isEmpty)
        let effects = core.handle(.windowFrameChanged(1, Rect(x: 800, y: 60, width: 720, height: 875)))
        #expect(effects == [.setFrame(2, Fixture.left, animated: false)])
    }

    @Test func titleDragSwapsAgainOnEveryCrossing() {
        var core = Fixture.threeWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 300, y: 40, width: 720, height: 438)))
        // Into 2's slot (right), then into 3's slot (bottom left), then back to the top left.
        #expect(core.handle(.buttonDragged(to: Point(x: 900, y: 75))).setFrames == [2: Fixture.topLeft])
        #expect(core.handle(.buttonDragged(to: Point(x: 300, y: 700))).setFrames == [3: Fixture.right])
        #expect(core.handle(.buttonDragged(to: Point(x: 300, y: 100))).setFrames == [2: Fixture.bottomLeft])
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [1, 2, 3])
        #expect(core.handle(.buttonReleased(at: Point(x: 300, y: 100))).setFrames == [1: Fixture.topLeft])
    }

    @Test func titleDraggedWindowIsNotWrittenDuringThePress() {
        var core = Fixture.threeWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 300, y: 40, width: 720, height: 438)))
        var effects = core.handle(.buttonDragged(to: Point(x: 900, y: 75)))
        effects += core.perform(.balance)
        effects += core.settle(core.handle(.windowCreated(Fixture.window(4))))
        #expect(effects.setFrames[1] == nil)
    }

    /// Window 1 title-dragged into window 2's slot, swapped live, not released yet.
    private func titleDraggedIntoRightSlot() -> WMCore {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 800, y: 60, width: 720, height: 875)))
        _ = core.settle(core.handle(.buttonDragged(to: Point(x: 900, y: 75))))
        return core
    }

    @Test func titleDragIsWrittenItsNewSlotImmediatelyOnRelease() {
        var core = titleDraggedIntoRightSlot()
        #expect(core.handle(.buttonReleased(at: Point(x: 910, y: 75))) == [.setFrame(1, Fixture.right, animated: false)])
        #expect(core.handle(.releaseSettled).isEmpty)
    }

    @Test func trailingReportBeforeTheReadBackIsRecordedOnly() {
        var core = titleDraggedIntoRightSlot()
        let released = core.handle(.buttonReleased(at: Point(x: 910, y: 75)))
        // The last report of the drag, read before the write landed, arrives first.
        let dropped = Rect(x: 815, y: 62, width: 720, height: 875)
        #expect(core.handle(.windowFrameChanged(1, dropped)).isEmpty)
        #expect(core.state.windows[1]?.lastObserved == dropped)
        // The read-back is still trusted and the window is known to be in its slot.
        #expect(core.settle(released).isEmpty)
        #expect(core.state.windows[1]?.lastObserved == Fixture.right)
        #expect(core.state.windows[1]?.frameWrite == .settled)
        #expect(core.handle(.windowFrameChanged(1, Fixture.right)).isEmpty)
        #expect(core.handle(.releaseSettled).isEmpty)
        // Afterwards a move is snapped back as usual.
        #expect(core.handle(.windowFrameChanged(1, dropped)) == [.setFrame(1, Fixture.right, animated: false)])
    }

    @Test func trailingReportAfterTheReadBackCausesNoSecondWrite() {
        var core = titleDraggedIntoRightSlot()
        #expect(core.settle(core.handle(.buttonReleased(at: Point(x: 910, y: 75)))).isEmpty)
        // A report read after the write landed shows the slot.
        #expect(core.handle(.windowFrameChanged(1, Fixture.right)).isEmpty)
        #expect(core.handle(.releaseSettled).isEmpty)
        #expect(core.state.windows[1]?.lastObserved == Fixture.right)
    }

    @Test func windowMovedAgainAfterItsDropWriteIsWrittenOnceWhenTheReleaseSettles() {
        var core = titleDraggedIntoRightSlot()
        _ = core.settle(core.handle(.buttonReleased(at: Point(x: 910, y: 75))))
        let moved = Rect(x: 815, y: 62, width: 720, height: 875)
        #expect(core.handle(.windowFrameChanged(1, moved)).isEmpty)
        let settled = core.handle(.releaseSettled)
        #expect(settled == [.setFrame(1, Fixture.right, animated: false)])
        #expect(core.settle(settled).isEmpty)
        #expect(core.handle(.windowFrameChanged(1, Fixture.right)).isEmpty)
    }

    @Test func titleDragAlreadyInItsNewSlotNeedsNoWrite() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 800, y: 60, width: 720, height: 875)))
        _ = core.settle(core.handle(.buttonDragged(to: Point(x: 900, y: 75))))
        _ = core.handle(.windowFrameChanged(1, Fixture.right))
        #expect(core.handle(.buttonReleased(at: Point(x: 900, y: 40))).isEmpty)
        #expect(core.handle(.releaseSettled).isEmpty)
    }

    @Test func dragPointsWithoutATitleDragDoNothing() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        #expect(core.handle(.buttonDragged(to: Point(x: 900, y: 75))).isEmpty)
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [1, 2])
    }

    @Test func wmFullscreenTitleDragIsDeferredButNeverSwaps() {
        var core = twoWindows()
        _ = core.handle(.windowFocused(1))
        _ = core.settle(core.perform(.toggleFullscreen))
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        #expect(core.handle(.windowFrameChanged(1, Rect(x: 300, y: 60, width: 1440, height: 875))).isEmpty)
        #expect(core.handle(.buttonDragged(to: Point(x: 900, y: 75))).isEmpty)
        #expect(core.handle(.buttonReleased(at: Point(x: 900, y: 75))) == [.setFrame(1, Fixture.visible, animated: false)])
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [1, 2])
    }

    @Test func moveWithoutAPressIsSnappedBack() {
        var core = twoWindows()
        let effects = core.handle(.windowFrameChanged(1, Rect(x: 30, y: 60, width: 720, height: 875)))
        #expect(effects == [.setFrame(1, Fixture.left, animated: false)])
    }

    @Test func otherWindowsMovingDuringAPressAreSnappedBack() {
        var core = twoWindows()
        // The press went down on window 1; window 2 moving itself meanwhile is not the user's drag.
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        let effects = core.handle(.windowFrameChanged(2, Rect(x: 750, y: 60, width: 720, height: 875)))
        #expect(effects == [.setFrame(2, Fixture.right, animated: false)])
        #expect(core.pointer.titleDragging == nil)
    }

    @Test func titleDragAndResizeExcludeEachOther() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 30, y: 60, width: 720, height: 875)))
        // A size change of the title-dragged window does not turn into a resize.
        #expect(core.handle(.windowFrameChanged(1, Rect(x: 30, y: 60, width: 900, height: 875))).isEmpty)
        #expect(core.pointer.resizing == nil)
        #expect(rootRatio(core) == 0.5)

        var resized = twoWindows()
        _ = resized.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = resized.settle(resized.handle(.windowFrameChanged(1, Rect(x: 0, y: 25, width: 936, height: 875))))
        // A move of the resized window (its left edge is on the boundary) is followed, not a title drag.
        _ = resized.handle(.windowFrameChanged(1, Rect(x: 40, y: 25, width: 936, height: 875)))
        #expect(resized.pointer.titleDragging == nil)
        #expect(resized.pointer.resizing == 1)
    }

    @Test func gridSizedWindowMovedDuringAPressIsATitleDragNotAResize() {
        var core = twoWindows()
        // The app stays a few points off its slot.
        core.state.windows[1]?.lastObserved = Rect(x: 0, y: 25, width: 715, height: 870)
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        #expect(core.handle(.windowFrameChanged(1, Rect(x: 100, y: 125, width: 715, height: 870))).isEmpty)
        #expect(core.pointer.resizing == nil)
        #expect(core.pointer.titleDragging == 1)
        #expect(rootRatio(core) == 0.5)
    }

    @Test func cancelledTitleDragSnapsBack() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 800, y: 60, width: 720, height: 875)))
        #expect(core.handle(.cancelled) == [.setFrame(1, Fixture.left, animated: false)])
    }

    @Test func reportsDuringOwnWriteNeverChangeRatios() {
        var core = twoWindows()
        _ = core.handle(.windowFocused(1))
        _ = core.perform(.resize(.east, delta: 0.1))
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        // The write has not been read back yet when the app reports an in-between size.
        _ = core.handle(.windowFrameChanged(1, Rect(x: 0, y: 25, width: 800, height: 875)))
        #expect(rootRatio(core) == 0.6)
        #expect(core.pointer.resizing == nil)
    }

    @Test func boundaryEdgeIsIgnoredAndSnappedBackWhenTheReleaseSettles() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        let effects = core.handle(.windowFrameChanged(1, Rect(x: 100, y: 25, width: 620, height: 875)))
        #expect(effects.setFrames.isEmpty)
        #expect(rootRatio(core) == 0.5)
        _ = core.handle(.buttonReleased(at: Self.titleOfLeft))
        #expect(core.handle(.releaseSettled).setFrames == [1: Fixture.left])
    }

    @Test func nestedResizeMovesTheNearestMatchingSplit() {
        var core = Fixture.threeWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        // 3 (bottom left) has its top edge dragged up: only the split above it moves.
        let effects = core.handle(.windowFrameChanged(3, Rect(x: 0, y: 400, width: 720, height: 500)))
        #expect(effects.setFrames == [1: Rect(x: 0, y: 25, width: 720, height: 375)])
        #expect(rootRatio(core) == 0.5)
    }

    @Test func clampedResizeIsWrittenItsSlotWhenTheReleaseSettles() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        let effects = core.handle(.windowFrameChanged(1, Rect(x: 0, y: 25, width: 1400, height: 875)))
        #expect(effects.setFrames == [2: Rect(x: 1296, y: 25, width: 144, height: 875)])
        _ = core.handle(.buttonReleased(at: Self.titleOfLeft))
        #expect(core.handle(.releaseSettled).setFrames == [1: Rect(x: 0, y: 25, width: 1296, height: 875)])
    }

    @Test func gridSnappedSizesCauseNoWriteLoop() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.settle(core.handle(.windowFrameChanged(1, Rect(x: 0, y: 25, width: 936, height: 875))))
        // The app rounds to its cell grid, a few points off the slot.
        let snapped = Rect(x: 0, y: 25, width: 933, height: 870)
        let effects = core.handle(.windowFrameChanged(1, snapped))
        #expect(effects.setFrames[1] == nil)
        _ = core.settle(effects)
        _ = core.handle(.buttonReleased(at: Self.titleOfLeft))
        // Its slot is written once, like any layout write; the app snapping again ends it.
        let slot = Rect(x: 0, y: 25, width: 933, height: 875)
        #expect(core.handle(.releaseSettled).setFrames == [1: slot])
        #expect(core.handle(.frameApplied(1, requested: slot, actual: snapped)).isEmpty)
        #expect(core.handle(.windowFrameChanged(1, snapped)).isEmpty)
    }

    @Test func onlyTheFirstResizedWindowIsFollowedDuringAPress() {
        var core = twoWindows()
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        _ = core.settle(core.handle(.windowFrameChanged(1, Rect(x: 0, y: 25, width: 936, height: 875))))
        let other = core.handle(.windowFrameChanged(2, Rect(x: 1000, y: 25, width: 440, height: 875)))
        #expect(other == [.setFrame(2, Rect(x: 936, y: 25, width: 504, height: 875), animated: false)])
        #expect(rootRatio(core) == 0.65)
    }

    // MARK: - Modifier drag

    @Test func moveFocusesAndFollowsThePointerIgnoringFrameReports() {
        var core = Fixture.threeWindows(focused: 2)
        #expect(core.handle(.moveBegan(1, at: Point(x: 100, y: 100))) == [.focus(1)])
        #expect(core.state.focused == 1)
        let effects = core.handle(.moveDragged(to: Point(x: 150, y: 130)))
        #expect(effects == [.setFrame(1, Rect(x: 50, y: 55, width: 720, height: 438), animated: false)])
        // The window's own reports, even with another size, neither snap it back nor resize the layout.
        _ = core.handle(.buttonPressed(at: Self.titleOfLeft))
        #expect(core.handle(.windowFrameChanged(1, Rect(x: 52, y: 57, width: 700, height: 400))).isEmpty)
        #expect(core.pointer.resizing == nil)
        #expect(core.state.workspaces[Fixture.ws1]?.tree == Fixture.threeWindows().state.workspaces[Fixture.ws1]?.tree)
    }

    @Test func crossingIntoAnotherTiledWindowSwapsLiveAndReleaseSnapsIntoTheNewSlot() {
        var core = Fixture.threeWindows()
        _ = core.handle(.moveBegan(1, at: Point(x: 100, y: 100)))
        let effects = core.handle(.moveDragged(to: Point(x: 1000, y: 300)))
        // 2 takes 1's old slot at once; 1 keeps following the pointer.
        #expect(effects.setFrames == [2: Fixture.topLeft, 1: Rect(x: 900, y: 225, width: 720, height: 438)])
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves == [2, 3, 1])
        // Staying inside the new slot does not swap back.
        let within = core.handle(.moveDragged(to: Point(x: 1010, y: 310)))
        #expect(within.setFrames.keys.sorted() == [1])
        let released = core.handle(.moveEnded(at: Point(x: 1010, y: 310)))
        #expect(released.setFrames == [1: Fixture.right])
    }

    @Test func releaseInsideAnotherSlotSwapsBeforeSnapping() {
        var core = Fixture.threeWindows()
        _ = core.handle(.moveBegan(1, at: Point(x: 100, y: 100)))
        let released = core.handle(.moveEnded(at: Point(x: 100, y: 700)))
        #expect(released.setFrames == [1: Fixture.bottomLeft, 3: Fixture.topLeft])
    }

    @Test func floatingWindowKeepsTheFrameItIsDroppedAt() {
        var core = Fixture.core()
        _ = core.handle(.windowCreated(Fixture.window(1, traits: Fixture.dialog)))
        _ = core.handle(.moveBegan(1, at: Point(x: 150, y: 150)))
        let moved = core.handle(.moveDragged(to: Point(x: 250, y: 200)))
        #expect(moved == [.setFrame(1, Rect(x: 200, y: 150, width: 400, height: 300), animated: false)])
        let dropped = Rect(x: 250, y: 210, width: 400, height: 300)
        let released = core.handle(.moveEnded(at: Point(x: 300, y: 260)))
        #expect(released.setFrames == [1: dropped])
        #expect(core.state.windows[1]?.floatingFrame == UnitRect(dropped, in: Fixture.frame))
        let report = core.handle(.windowFrameChanged(1, dropped))
        #expect(report.isEmpty)
    }

    @Test func floatingWindowCrossingATiledWindowDoesNotSwap() {
        var core = Fixture.core()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        _ = core.handle(.windowCreated(Fixture.window(2, traits: Fixture.dialog)))
        _ = core.handle(.moveBegan(2, at: Point(x: 150, y: 150)))
        let effects = core.handle(.moveDragged(to: Point(x: 900, y: 500)))
        #expect(effects.setFrames.keys.sorted() == [2])
    }

    @Test func cancelledMoveSnapsTheTiledWindowBack() {
        var core = Fixture.threeWindows()
        _ = core.handle(.moveBegan(1, at: Point(x: 100, y: 100)))
        _ = core.handle(.moveDragged(to: Point(x: 150, y: 130)))
        #expect(core.handle(.cancelled).setFrames == [1: Fixture.topLeft])
        #expect(core.pointer.move == nil)
    }

    @Test func onlyWindowsOnScreenOnTheActiveWorkspaceAreDraggable() {
        var core = Fixture.threeWindows()
        #expect(core.draggableWindows == [1, 2, 3])
        _ = core.perform(.toggleFullscreen)
        #expect(core.draggableWindows == [2, 3])
        #expect(core.handle(.moveBegan(1, at: Point(x: 100, y: 100))).isEmpty)
        _ = core.perform(.workspace(Fixture.ws2))
        #expect(core.draggableWindows.isEmpty)
        #expect(core.handle(.moveBegan(2, at: Point(x: 1000, y: 100))).isEmpty)
    }

    @Test func moveEndsWhenTheWindowGoes() {
        var core = Fixture.threeWindows()
        _ = core.handle(.moveBegan(1, at: Point(x: 100, y: 100)))
        _ = core.handle(.windowDestroyed(1))
        #expect(core.pointer.move == nil)
        #expect(core.handle(.moveDragged(to: Point(x: 150, y: 130))).isEmpty)
    }

    @Test func otherLayoutChangesDuringAMoveDoNotWriteTheMovedWindow() {
        var core = Fixture.threeWindows()
        _ = core.handle(.moveBegan(1, at: Point(x: 100, y: 100)))
        _ = core.handle(.moveDragged(to: Point(x: 150, y: 130)))
        let effects = core.perform(.balance)
        #expect(effects.setFrames[1] == nil)
    }
}
