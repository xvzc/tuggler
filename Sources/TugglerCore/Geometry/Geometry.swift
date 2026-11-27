// Top-left-origin global (CG/AX) coordinate space.

public struct Point: Equatable, Hashable, Sendable, Codable {
    public var x, y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct Size: Equatable, Hashable, Sendable, Codable {
    public var width, height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct Insets: Equatable, Sendable, Codable {
    public var top, bottom, left, right: Double

    public init(top: Double, bottom: Double, left: Double, right: Double) {
        self.top = top
        self.bottom = bottom
        self.left = left
        self.right = right
    }
}

public struct Rect: Equatable, Hashable, Sendable, Codable {
    public var origin: Point
    public var size: Size

    public init(origin: Point, size: Size) {
        self.origin = origin
        self.size = size
    }

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.init(origin: Point(x: x, y: y), size: Size(width: width, height: height))
    }

    public var minX: Double { origin.x }
    public var minY: Double { origin.y }
    public var maxX: Double { origin.x + size.width }
    public var maxY: Double { origin.y + size.height }
    public var midX: Double { origin.x + size.width / 2 }
    public var midY: Double { origin.y + size.height / 2 }
    public var width: Double { size.width }
    public var height: Double { size.height }

    public func inset(by insets: Insets) -> Rect {
        Rect(
            x: minX + insets.left,
            y: minY + insets.top,
            width: width - insets.left - insets.right,
            height: height - insets.top - insets.bottom
        )
    }

    /// Counts the top and left edges as inside and the bottom and right ones as outside.
    public func contains(_ point: Point) -> Bool {
        point.x >= minX && point.x < maxX && point.y >= minY && point.y < maxY
    }

    public func isApproximatelyEqual(to other: Rect, tolerance: Double) -> Bool {
        abs(minX - other.minX) <= tolerance
            && abs(minY - other.minY) <= tolerance
            && abs(width - other.width) <= tolerance
            && abs(height - other.height) <= tolerance
    }
}

/// A rect expressed as fractions of a container rect (the monitor frame).
public struct UnitRect: Equatable, Sendable, Codable {
    public var x, y, width, height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(_ rect: Rect, in container: Rect) {
        self.init(
            x: (rect.minX - container.minX) / container.width,
            y: (rect.minY - container.minY) / container.height,
            width: rect.width / container.width,
            height: rect.height / container.height
        )
    }

    public func denormalized(in container: Rect) -> Rect {
        Rect(
            x: container.minX + x * container.width,
            y: container.minY + y * container.height,
            width: width * container.width,
            height: height * container.height
        )
    }
}

/// Conversion between top-left-origin CG/AX space and bottom-left-origin AppKit space.
/// `primaryHeight` is the height of the primary screen (`NSScreen.screens[0]`).
public enum ScreenGeometry {
    public static func toAppKit(_ r: Rect, primaryHeight: Double) -> Rect {
        Rect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    public static func fromAppKit(_ r: Rect, primaryHeight: Double) -> Rect {
        Rect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }
}
