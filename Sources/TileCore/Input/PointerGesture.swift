/// Sorts the left button's presses for the event tap. A press with exactly `moveModifiers` held on a draggable
/// window is a window move: it owns the rest of its gesture, whose events are all swallowed, even when the
/// modifiers are released before the button. Any other press passes through and is reported, drags included, so
/// the core knows when the user may be resizing or title-dragging a window and where the pointer is.
public struct PointerGesture: Sendable {
    public static let moveModifiers: Modifiers = [.alt, .cmd]

    public enum Action: Equatable, Sendable {
        case pass
        case pressed
        case dragged
        case released
        case moveBegan(WindowID)
        case moveDragged
        case moveEnded

        /// Whether the event belongs to a window move and must not reach the app under the pointer.
        public var swallows: Bool {
            switch self {
            case .moveBegan, .moveDragged, .moveEnded: true
            case .pass, .pressed, .dragged, .released: false
            }
        }
    }

    private enum Press: Sendable { case reported, moving }

    /// Windows a move may start on; empty disables moves.
    public var draggable: Set<WindowID> = []
    private var press: Press?

    public init() {}

    /// Caps Lock, fn and the numeric pad flag never reach `Modifiers`; shift or ctrl held means no move.
    public static func startsMove(_ modifiers: Modifiers) -> Bool { modifiers == moveModifiers }

    /// `windowAtPointer` is the topmost window under the pointer; it is only consulted for a press with the move
    /// modifiers.
    public mutating func handle(_ phase: MousePhase, modifiers: Modifiers, windowAtPointer: WindowID?) -> Action {
        switch phase {
        case .down:
            if Self.startsMove(modifiers), let id = windowAtPointer, draggable.contains(id) {
                press = .moving
                return .moveBegan(id)
            }
            press = .reported
            return .pressed
        case .dragged:
            return switch press {
            case .moving: .moveDragged
            case .reported: .dragged
            case nil: .pass
            }
        case .up:
            defer { press = nil }
            return switch press {
            case .moving: .moveEnded
            case .reported: .released
            case nil: .pass
            }
        }
    }

    /// Forgets the press, e.g. after events may have been lost. Returns whether one was in progress.
    public mutating func reset() -> Bool {
        defer { press = nil }
        return press != nil
    }
}
