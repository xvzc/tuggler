public struct LayoutSettings: Equatable, Sendable {
    public var scheme: SplitScheme
    public var splitRatio: Double
    public var windowGap: Double
    public var padding: Insets

    public init(scheme: SplitScheme, splitRatio: Double, windowGap: Double, padding: Insets) {
        self.scheme = scheme
        self.splitRatio = splitRatio
        self.windowGap = windowGap
        self.padding = padding
    }
}

public enum ParkSide: Sendable { case left, right }

public enum LayoutEngine {
    public static func tilingArea(visibleFrame: Rect, padding: Insets) -> Rect {
        fatalError("unimplemented")
    }

    public static func frames(for tree: BSPTree, in area: Rect, gap: Double) -> [WindowID: Rect] {
        fatalError("unimplemented")
    }

    public static func preselPreview(leafRect: Rect, presel: Presel, defaultRatio: Double, gap: Double) -> Rect {
        fatalError("unimplemented")
    }

    public static func neighbor(from source: Rect, direction: Direction, candidates: [WindowID: Rect]) -> WindowID? {
        fatalError("unimplemented")
    }

    public static func parkSide(for main: Monitor, among all: [Monitor]) -> ParkSide {
        fatalError("unimplemented")
    }

    public static func parkedOrigin(for frame: Rect, visibleFrame: Rect, side: ParkSide, reveal: Double) -> Point {
        fatalError("unimplemented")
    }
}
