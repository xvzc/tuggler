import Testing
@testable import TugglerCore

@Suite struct PointerGestureTests {
    private static let move: Modifiers = [.alt, .cmd]

    private func gesture(draggable: Set<WindowID> = [1]) -> PointerGesture {
        var gesture = PointerGesture()
        gesture.draggable = draggable
        return gesture
    }

    @Test func onlyExactlyOptionCommandStartsAMove() {
        #expect(PointerGesture.startsMove([.alt, .cmd]))
        #expect(!PointerGesture.startsMove([.cmd]))
        #expect(!PointerGesture.startsMove([.alt]))
        #expect(!PointerGesture.startsMove([.alt, .cmd, .shift]))
        #expect(!PointerGesture.startsMove([.alt, .cmd, .ctrl]))
    }

    @Test func capsLockAndFnDoNotPreventAMove() {
        // Caps Lock (0x10000), fn (0x800000) and numeric pad (0x200000) bits are dropped by the flag mapping.
        let raw: UInt64 = 0x100000 | 0x80000 | 0x10000 | 0x800000 | 0x200000
        #expect(PointerGesture.startsMove(FlagMapping.modifiers(fromCGEventFlagsRawValue: raw)))
    }

    @Test func movePressOwnsItsWholeGesture() {
        var gesture = gesture()
        #expect(gesture.handle(.down, modifiers: Self.move, windowAtPointer: 1) == .moveBegan(1))
        // Releasing the modifiers mid-drag does not hand the drag back to the app.
        #expect(gesture.handle(.dragged, modifiers: [], windowAtPointer: nil) == .moveDragged)
        #expect(gesture.handle(.up, modifiers: [], windowAtPointer: nil) == .moveEnded)
        #expect(gesture.handle(.up, modifiers: [], windowAtPointer: nil) == .pass)
    }

    @Test func pressesNotOnADraggableWindowPassThroughAndAreReported() {
        var gesture = gesture()
        #expect(gesture.handle(.down, modifiers: Self.move, windowAtPointer: 7) == .pressed)
        #expect(gesture.handle(.dragged, modifiers: Self.move, windowAtPointer: nil) == .dragged)
        #expect(gesture.handle(.up, modifiers: Self.move, windowAtPointer: nil) == .released)
        #expect(gesture.handle(.dragged, modifiers: [], windowAtPointer: nil) == .pass)
        #expect(gesture.handle(.down, modifiers: Self.move, windowAtPointer: nil) == .pressed)
        #expect(gesture.handle(.down, modifiers: [.cmd], windowAtPointer: 1) == .pressed)
    }

    @Test func noDraggableWindowsMeansNoMoves() {
        var gesture = gesture(draggable: [])
        #expect(gesture.handle(.down, modifiers: Self.move, windowAtPointer: 1) == .pressed)
    }

    @Test func onlyMoveActionsSwallow() {
        #expect(PointerGesture.Action.moveBegan(1).swallows)
        #expect(PointerGesture.Action.moveDragged.swallows)
        #expect(PointerGesture.Action.moveEnded.swallows)
        #expect(!PointerGesture.Action.pressed.swallows)
        #expect(!PointerGesture.Action.dragged.swallows)
        #expect(!PointerGesture.Action.released.swallows)
        #expect(!PointerGesture.Action.pass.swallows)
    }

    @Test func resetForgetsThePress() {
        var gesture = gesture()
        _ = gesture.handle(.down, modifiers: Self.move, windowAtPointer: 1)
        let wasPressed = gesture.reset()
        let isStillPressed = gesture.reset()
        #expect(wasPressed)
        #expect(!isStillPressed)
        #expect(gesture.handle(.up, modifiers: [], windowAtPointer: nil) == .pass)
    }
}
