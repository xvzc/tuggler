@MainActor public protocol ClickGuardSink: AnyObject {
    /// Screen rects (global top-left-origin points) whose mouse events are swallowed; empty => pass-through.
    func update(guardedRects: [Rect])
}
