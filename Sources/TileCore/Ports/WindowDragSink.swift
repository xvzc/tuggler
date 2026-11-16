@MainActor public protocol WindowDragSink: AnyObject {
    /// Windows a modifier drag may move; empty => every press passes through.
    func update(draggableWindows: Set<WindowID>)
}
