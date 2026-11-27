import Testing
@testable import TugglerCore

@Suite struct WMCoreBorderTests {
    private static let style = BorderStyle(width: 4, color: .accent, radius: 10)
    private static let enabled = BorderSettings(enabled: true, style: style)
    private static let green = BorderColor.rgba(RGBAColor(red: 0, green: 1, blue: 0))

    private static func config(border: BorderSettings = enabled, rules: [Rule] = []) -> CoreConfig {
        CoreConfig(layout: Fixture.layout(), rules: RuleSet(rules: rules), border: border)
    }

    private static func core(border: BorderSettings = enabled, rules: [Rule] = []) -> WMCore {
        WMCore(config: config(border: border, rules: rules), monitors: [Fixture.main])
    }

    /// One settled, focused window with the given settings.
    private static func oneWindow(
        border: BorderSettings = enabled, rules: [Rule] = [], title: String = "", traits: WindowTraits = Fixture.standard
    ) -> WMCore {
        var core = core(border: border, rules: rules)
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1, title: title, traits: traits))))
        _ = core.handle(.windowFocused(1))
        return core
    }

    /// `Fixture.threeWindows` with the border enabled.
    private static func threeWindows(focused: WindowID = 1) -> WMCore {
        var core = Fixture.threeWindows(focused: focused)
        _ = core.settle(core.apply(config: config()))
        return core
    }

    // MARK: - When it is shown

    @Test func focusedWindowGetsBorderAtItsFrame() {
        let core = Self.oneWindow()
        #expect(core.border == BorderTarget(window: 1, frame: Fixture.visible, style: Self.style))
    }

    @Test func disabledByDefault() {
        var core = Fixture.core()
        _ = core.settle(core.handle(.windowCreated(Fixture.window(1))))
        _ = core.handle(.windowFocused(1))
        #expect(core.border == nil)
    }

    @Test func noFocusedWindowHasNoBorder() {
        var core = Self.oneWindow()
        _ = core.handle(.windowFocused(nil))
        #expect(core.border == nil)
    }

    @Test func ignoredWindowHasNoBorder() {
        let rule = Rule(appID: "com.example.app", title: nil, float: nil, ignore: true, workspace: nil)
        var core = Self.core(rules: [rule])
        _ = core.handle(.windowCreated(Fixture.window(1)))
        _ = core.handle(.windowFocused(1))
        #expect(core.border == nil)
    }

    @Test func switchingToEmptyWorkspaceHidesBorder() {
        var core = Self.threeWindows()
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        #expect(core.border == nil)
        _ = core.settle(core.perform(.workspace(Fixture.ws1)))
        #expect(core.border?.window == 1)
    }

    @Test func focusedWindowOutsideActiveWorkspaceHasNoBorder() {
        var core = Self.threeWindows()
        _ = core.settle(core.perform(.workspace(Fixture.ws2)))
        core.state.focused = 1
        #expect(core.isParked(1))
        #expect(core.border == nil)
    }

    @Test func parkedWindowLosesBorder() {
        var core = Self.threeWindows(focused: 1)
        _ = core.settle(core.perform(.sendToWorkspace(Fixture.ws2)))
        #expect(core.isParked(1))
        #expect(core.border?.window != 1)
    }

    @Test func minimizedWindowHasNoBorder() {
        var core = Self.oneWindow()
        _ = core.handle(.windowMinimized(1, true))
        #expect(core.border == nil)
    }

    @Test func nativeFullscreenWindowHasNoBorder() {
        var core = Self.oneWindow()
        _ = core.handle(.windowNativeFullscreenChanged(1, true))
        #expect(core.border == nil)
    }

    @Test func wmFullscreenWindowHasNoBorder() {
        var core = Self.threeWindows(focused: 1)
        let effects = core.perform(.toggleFullscreen)
        #expect(core.border == nil)
        _ = core.settle(effects)
        #expect(core.border == nil)
        _ = core.settle(core.perform(.toggleFullscreen))
        #expect(core.border?.window == 1)
    }

    // MARK: - Mouse drags

    /// 1 on the left and 2 on the right, settled, with 1 focused.
    private static func twoWindows() -> WMCore {
        var core = core()
        for id: WindowID in [1, 2] { _ = core.settle(core.handle(.windowCreated(Fixture.window(id)))) }
        _ = core.handle(.windowFocused(1))
        return core
    }

    @Test func titleBarDragHidesTheBorderUntilTheRelease() {
        var core = Self.twoWindows()
        let onTitle = Point(x: 100, y: 35)
        _ = core.handle(.buttonPressed(at: onTitle))
        #expect(core.border != nil)
        _ = core.handle(.windowFrameChanged(1, Rect(x: 30, y: 60, width: 720, height: 875)))
        #expect(core.border == nil)
        _ = core.handle(.buttonReleased(at: onTitle))
        #expect(core.border?.window == 1)
    }

    @Test func mouseResizeHidesTheBorderWhileTheButtonIsHeld() {
        var core = Self.twoWindows()
        let onTitle = Point(x: 100, y: 35)
        _ = core.handle(.buttonPressed(at: onTitle))
        _ = core.settle(core.handle(.windowFrameChanged(1, Rect(x: 0, y: 25, width: 936, height: 875))))
        #expect(core.border == nil)
        _ = core.handle(.buttonReleased(at: onTitle))
        #expect(core.border?.window == 1)
    }

    @Test func modifierMoveHidesTheBorderUntilItEnds() {
        var core = Self.twoWindows()
        _ = core.handle(.moveBegan(1, at: Point(x: 100, y: 100)))
        #expect(core.border == nil)
        _ = core.handle(.moveDragged(to: Point(x: 150, y: 120)))
        #expect(core.border == nil)
        _ = core.handle(.moveEnded(at: Point(x: 150, y: 120)))
        #expect(core.border?.window == 1)
    }

    // MARK: - Frame

    @Test func writeInFlightShowsTarget() {
        var core = Self.core()
        let effects = core.handle(.windowCreated(Fixture.window(1)))
        _ = core.handle(.windowFocused(1))
        #expect(core.border?.frame == Fixture.visible)
        // An intermediate report while the write is pending does not move the border.
        _ = core.handle(.windowFrameChanged(1, Rect(x: 0, y: 25, width: 400, height: 300)))
        #expect(core.border?.frame == Fixture.visible)
        _ = core.settle(effects)
        #expect(core.border?.frame == Fixture.visible)
    }

    @Test func settledFloatingWindowFollowsReports() {
        var core = Self.oneWindow(traits: Fixture.dialog)
        #expect(core.border?.frame == Rect(x: 100, y: 100, width: 400, height: 300))
        let dragged = Rect(x: 300, y: 200, width: 400, height: 300)
        _ = core.handle(.windowFrameChanged(1, dragged))
        #expect(core.border?.frame == dragged)
    }

    @Test func titleBarDragShowsTheBorderAtTheSlotAfterTheRelease() {
        var core = Self.oneWindow()
        _ = core.handle(PointerEvent.buttonPressed(at: Point(x: 300, y: 30)))
        _ = core.handle(.windowFrameChanged(1, Rect(x: 40, y: 60, width: 1440, height: 875)))
        #expect(core.border == nil)
        _ = core.handle(PointerEvent.buttonReleased(at: Point(x: 300, y: 60)))
        // The window is written back into its slot; the border is there at once.
        #expect(core.border?.frame == Fixture.visible)
    }

    @Test func refusedSizeShowsActualFrame() {
        var core = Self.core()
        let effects = core.handle(.windowCreated(Fixture.window(1)))
        _ = core.handle(.windowFocused(1))
        let enforced = Rect(x: 0, y: 25, width: 1440, height: 800)
        _ = core.handle(.frameApplied(1, requested: effects.setFrames[1]!, actual: enforced))
        #expect(core.border?.frame == enforced)
    }

    // MARK: - Style

    @Test func titleChangeFlipsTitleMatchedRule() throws {
        let rule = Rule(
            appID: nil, title: try TitlePattern("^Secret"), float: nil, ignore: false, workspace: nil,
            border: BorderOverride(enabled: false))
        var core = Self.oneWindow(rules: [rule], title: "Notes")
        #expect(core.border != nil)
        _ = core.handle(.windowTitleChanged(1, "Secret plan"))
        #expect(core.border == nil)
        _ = core.handle(.windowTitleChanged(1, "Notes"))
        #expect(core.border != nil)
    }

    @Test func firstMatchingRuleWinsEvenWithoutBorder() {
        let rules = [
            Rule(appID: "com.example.app", title: nil, float: false, ignore: false, workspace: nil),
            Rule(appID: "com.example.app", title: nil, float: nil, ignore: false, workspace: nil,
                 border: BorderOverride(width: 9)),
        ]
        let core = Self.oneWindow(rules: rules)
        #expect(core.border?.style == Self.style)
    }

    @Test func ruleOverlaysOnlyItsFields() {
        let rule = Rule(
            appID: "com.example.app", title: nil, float: nil, ignore: false, workspace: nil,
            border: BorderOverride(width: 2, color: Self.green))
        let core = Self.oneWindow(rules: [rule])
        #expect(core.border?.style == BorderStyle(width: 2, color: Self.green, radius: 10))
    }

    @Test func applyingConfigChangesStyle() {
        var core = Self.oneWindow()
        let style = BorderStyle(width: 6, color: Self.green, radius: 0)
        _ = core.settle(core.apply(config: Self.config(border: BorderSettings(enabled: true, style: style))))
        #expect(core.border?.style == style)
        _ = core.settle(core.apply(config: Self.config(border: .defaults)))
        #expect(core.border == nil)
    }

    @Test func ruleReenablesDisabledBase() {
        let rule = Rule(
            appID: "com.example.app", title: nil, float: nil, ignore: false, workspace: nil,
            border: BorderOverride(enabled: true, color: Self.green))
        let core = Self.oneWindow(border: .defaults, rules: [rule])
        #expect(core.border?.style == BorderStyle(width: 4, color: Self.green, radius: 10))
    }
}
