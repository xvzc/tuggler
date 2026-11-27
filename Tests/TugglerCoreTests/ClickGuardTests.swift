import Testing
@testable import TugglerCore

@Suite struct ClickGuardTests {
    private static let corner = Rect(x: 0, y: 899, width: 1, height: 1)
    private static let inside = Point(x: 0.5, y: 899.5)
    private static let away = Point(x: 600, y: 400)

    private func swallows(_ clickGuard: inout ClickGuard, _ phase: MousePhase, button: MouseButton, at point: Point)
        -> Bool
    {
        clickGuard.shouldSwallow(phase, button: button, at: point)
    }

    private func makeGuard() -> ClickGuard {
        var clickGuard = ClickGuard()
        clickGuard.rects = [Self.corner]
        return clickGuard
    }

    @Test func swallowsPressOnRectAndItsReleaseAfterMovingOff() {
        var clickGuard = makeGuard()
        #expect(swallows(&clickGuard, .down, button: .left, at: Self.inside))
        #expect(swallows(&clickGuard, .dragged, button: .left, at: Self.away))
        #expect(swallows(&clickGuard, .up, button: .left, at: Self.away))
        #expect(!swallows(&clickGuard, .up, button: .left, at: Self.away))
    }

    @Test func passedThroughPressKeepsItsReleaseAndDrags() {
        var clickGuard = makeGuard()
        #expect(!swallows(&clickGuard, .down, button: .left, at: Self.away))
        #expect(!swallows(&clickGuard, .dragged, button: .left, at: Self.inside))
        #expect(!swallows(&clickGuard, .up, button: .left, at: Self.inside))
    }

    @Test func buttonsArePairedIndependently() {
        var clickGuard = makeGuard()
        #expect(swallows(&clickGuard, .down, button: .right, at: Self.inside))
        #expect(!swallows(&clickGuard, .up, button: .left, at: Self.inside))
        #expect(swallows(&clickGuard, .up, button: .right, at: Self.away))
    }

    @Test func hitSlopCatchesNearMissesOnly() {
        var clickGuard = makeGuard()
        #expect(swallows(&clickGuard, .down, button: .left, at: Point(x: 3, y: 899)))
        _ = swallows(&clickGuard, .up, button: .left, at: Self.away)
        #expect(!swallows(&clickGuard, .down, button: .left, at: Point(x: 3.5, y: 899)))
    }

    @Test func emptyRectsPassEverything() {
        var clickGuard = ClickGuard()
        #expect(!swallows(&clickGuard, .down, button: .left, at: Self.inside))
    }

    @Test func resetForgetsPressedButtons() {
        var clickGuard = makeGuard()
        _ = swallows(&clickGuard, .down, button: .left, at: Self.inside)
        clickGuard.reset()
        #expect(!swallows(&clickGuard, .up, button: .left, at: Self.inside))
    }
}
