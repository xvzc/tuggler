/// What the left mouse button does, as the event tap reports it to the core. Points are global top-left-origin
/// (CG/AX) coordinates.
public enum PointerEvent: Equatable, Sendable {
    /// The button went down for an ordinary click or drag (not a window move); the user may be resizing a window
    /// or dragging it by its title bar.
    case buttonPressed(at: Point)
    /// The pointer moved during that press.
    case buttonDragged(to: Point)
    /// That press ended.
    case buttonReleased(at: Point)
    /// Sent a while after `buttonReleased` unless another press began meanwhile, so the frame reports that trail
    /// the release have arrived. Ends the press's mouse resize or title-bar drag.
    case releaseSettled
    /// A press with the move modifiers on a window: the window follows the pointer until `moveEnded`.
    case moveBegan(WindowID, at: Point)
    case moveDragged(to: Point)
    case moveEnded(at: Point)
    /// Mouse events may have been lost, or tuggler pauses: ends any press, mouse resize and window move.
    case cancelled
}
