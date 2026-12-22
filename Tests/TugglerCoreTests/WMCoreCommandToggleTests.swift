import Testing
@testable import TugglerCore

/// Presel, toggle float and toggle fullscreen on `Fixture.threeWindows` (1 top left, 3 bottom left,
/// 2 right).
@Suite struct WMCoreCommandToggleTests {
    // MARK: - presel

    @Test func preselShowsPreviewBesideFocusedLeaf() {
        var core = Fixture.threeWindows(focused: 1)
        let effects = core.perform(.presel(.east, ratio: nil))
        #expect(effects == [.preselPreview(Rect(x: 360, y: 25, width: 360, height: 438))])
        #expect(core.state.workspaces[Fixture.ws1]?.presel == Presel(target: 1, direction: .east, ratio: nil))
    }

    @Test func preselRatioIsNewWindowShare() {
        var core = Fixture.threeWindows(focused: 1)
        let effects = core.perform(.presel(.east, ratio: 0.3))
        #expect(effects.preselPreviews == [Rect(x: 504, y: 25, width: 216, height: 438)])
    }

    @Test func newPreselReplacesOld() {
        var core = Fixture.threeWindows(focused: 1)
        _ = core.perform(.presel(.east, ratio: nil))
        _ = core.handle(.windowFocused(2))
        let effects = core.perform(.presel(.south, ratio: nil))
        #expect(effects.preselPreviews == [Rect(x: 720, y: 463, width: 720, height: 437)])
        #expect(core.state.workspaces[Fixture.ws1]?.presel?.target == 2)
    }

    @Test func preselIsConsumedByNextInsert() {
        var core = Fixture.threeWindows(focused: 1)
        _ = core.perform(.presel(.west, ratio: nil))
        let effects = core.handle(.windowCreated(Fixture.window(4)))
        #expect(
            effects.setFrames == [
                4: Rect(x: 0, y: 25, width: 360, height: 438), 1: Rect(x: 360, y: 25, width: 360, height: 438),
            ])
        #expect(effects.preselPreviews == [nil])
        #expect(core.state.workspaces[Fixture.ws1]?.presel == nil)
    }

    @Test func preselCancelClearsPreview() {
        var core = Fixture.threeWindows(focused: 1)
        _ = core.perform(.presel(.east, ratio: nil))
        #expect(core.perform(.preselCancel) == [.preselPreview(nil)])
        #expect(core.state.workspaces[Fixture.ws1]?.presel == nil)
        #expect(core.perform(.preselCancel).isEmpty)
    }

    @Test func preselIsCancelledWhenItsLeafIsDestroyed() {
        var core = Fixture.threeWindows(focused: 1)
        _ = core.perform(.presel(.east, ratio: nil))
        let effects = core.handle(.windowDestroyed(1))
        #expect(effects.preselPreviews == [nil])
        #expect(core.state.workspaces[Fixture.ws1]?.presel == nil)
    }

    @Test func preselFollowsTreeCommands() {
        var core = Fixture.threeWindows(focused: 1)
        _ = core.perform(.presel(.east, ratio: nil))
        let effects = core.perform(.swap(.east))
        #expect(effects.preselPreviews == [Rect(x: 1080, y: 25, width: 360, height: 875)])
    }

    // MARK: - toggle float

    @Test func toggleFloatKeepsFrameAndRetilesTheRest() {
        var core = Fixture.threeWindows(focused: 1)
        let effects = core.perform(.toggleFloat(size: nil))
        #expect(effects.setFrames == [3: Fixture.left])
        #expect(effects.focused == [1])
        let window = core.state.windows[1]
        #expect(window?.mode == .floating)
        #expect(window?.floatingFrame?.denormalized(in: Fixture.frame) == Fixture.topLeft)
        #expect(core.state.workspaces[Fixture.ws1]?.floating == [1])
        #expect(core.state.workspaces[Fixture.ws1]?.tree.contains(1) == false)
    }

    @Test func toggleFloatWithSizeCentresItInTheVisibleFrame() {
        var core = Fixture.threeWindows(focused: 1)
        let effects = core.perform(.toggleFloat(size: Size(width: 0.5, height: 0.4)))
        let centred = Rect(x: 360, y: 287.5, width: 720, height: 350)
        #expect(effects.setFrames == [1: centred, 3: Fixture.left])
        #expect(effects.focused == [1])
        #expect(core.state.windows[1]?.mode == .floating)
        #expect(core.state.windows[1]?.floatingFrame?.denormalized(in: Fixture.frame) == centred)
    }

    @Test func toggleFloatWithSizeIgnoresTheSizeWhenTiling() {
        var core = Fixture.threeWindows(focused: 1)
        let size = Size(width: 0.5, height: 0.4)
        _ = core.settle(core.perform(.toggleFloat(size: size)))
        let effects = core.perform(.toggleFloat(size: size))
        #expect(core.state.windows[1]?.mode == .tiled)
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves.count == 3)
        #expect(effects.setFrames[1] != nil)
        #expect(effects.setFrames[1]?.size != Size(width: 720, height: 350))
    }

    @Test func toggleFloatAndBackKeepsWindowCount() {
        var core = Fixture.threeWindows(focused: 1)
        _ = core.settle(core.perform(.toggleFloat(size: nil)))
        let effects = core.perform(.toggleFloat(size: nil))
        #expect(effects.focused == [1])
        #expect(core.state.windows.count == 3)
        #expect(core.state.windows[1]?.mode == .tiled)
        #expect(core.state.workspaces[Fixture.ws1]?.tree.leaves.count == 3)
        #expect(core.state.workspaces[Fixture.ws1]?.floating.isEmpty == true)
        #expect(effects.setFrames[1] != nil)
    }

    @Test func floatingToTiledHonoursPresel() {
        var core = Fixture.threeWindows(focused: 2)
        _ = core.settle(core.handle(.windowCreated(Fixture.window(4, traits: Fixture.dialog))))
        _ = core.perform(.presel(.north, ratio: nil))
        _ = core.handle(.windowFocused(4))
        let effects = core.perform(.toggleFloat(size: nil))
        #expect(
            effects.setFrames == [
                4: Rect(x: 720, y: 25, width: 720, height: 438), 2: Rect(x: 720, y: 463, width: 720, height: 437),
            ])
        #expect(core.state.workspaces[Fixture.ws1]?.presel == nil)
    }

    // MARK: - toggle fullscreen

    @Test func fullscreenCoversVisibleFrameAndIsRestored() {
        var core = Fixture.threeWindows(focused: 1)
        let on = core.perform(.toggleFullscreen)
        #expect(on.setFrames == [1: Fixture.visible])
        #expect(on.focused == [1])
        #expect(core.state.windows[1]?.isWMFullscreen == true)
        #expect(core.state.workspaces[Fixture.ws1]?.tree.contains(1) == true)
        _ = core.settle(on)
        let off = core.perform(.toggleFullscreen)
        #expect(off.setFrames == [1: Fixture.topLeft])
        #expect(core.state.windows[1]?.isWMFullscreen == false)
    }

    @Test func fullscreenFloatingWindowReturnsToItsFrame() {
        var core = Fixture.threeWindows()
        let frame = Rect(x: 100, y: 500, width: 300, height: 200)
        _ = core.settle(core.handle(.windowCreated(Fixture.window(4, frame: frame, traits: Fixture.dialog))))
        _ = core.handle(.windowFocused(4))
        let on = core.perform(.toggleFullscreen)
        #expect(on.setFrames == [4: Fixture.visible])
        _ = core.settle(on)
        #expect(core.perform(.toggleFullscreen).setFrames == [4: frame])
    }

    @Test func togglesWithoutFocusedWindowDoNothing() {
        var core = Fixture.threeWindows()
        _ = core.handle(.windowFocused(nil))
        #expect(core.perform(.toggleFloat(size: nil)).isEmpty)
        #expect(core.perform(.toggleFullscreen).isEmpty)
        #expect(core.perform(.presel(.east, ratio: nil)).isEmpty)
    }
}
