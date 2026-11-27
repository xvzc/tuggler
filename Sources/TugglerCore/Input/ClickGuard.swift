public enum MouseButton: Sendable {
    case left, right, other
}

public enum MousePhase: Sendable {
    case down, dragged, up
}

/// Decides which mouse events fall on a guarded rect and must be swallowed. A button press owns the rest of
/// its gesture: a swallowed press swallows its drags and release even when the pointer left the rect, and a
/// passed-through press is never cut short.
public struct ClickGuard: Sendable {
    /// Slack around each rect so a click aimed at the sliver is caught despite pointer rounding.
    public static let hitSlop = 2.0

    public var rects: [Rect] = []
    private var swallowedButtons: Set<MouseButton> = []

    public init() {}

    public mutating func shouldSwallow(_ phase: MousePhase, button: MouseButton, at point: Point) -> Bool {
        switch phase {
        case .down:
            if contains(point) {
                swallowedButtons.insert(button)
                return true
            }
            swallowedButtons.remove(button)
            return false
        case .dragged:
            return swallowedButtons.contains(button)
        case .up:
            return swallowedButtons.remove(button) != nil
        }
    }

    /// Forgets pressed buttons, e.g. after events may have been lost.
    public mutating func reset() { swallowedButtons.removeAll() }

    private func contains(_ point: Point) -> Bool {
        rects.contains {
            point.x >= $0.minX - Self.hitSlop && point.x <= $0.maxX + Self.hitSlop
                && point.y >= $0.minY - Self.hitSlop && point.y <= $0.maxY + Self.hitSlop
        }
    }
}
