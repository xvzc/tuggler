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
    /// A window whose near edge is at most this far inside the source's far edge still counts as beyond it.
    private static let neighborTolerance = 1.0

    public static func tilingArea(visibleFrame: Rect, padding: Insets) -> Rect {
        visibleFrame.inset(by: padding)
    }

    public static func frames(for tree: BSPTree, in area: Rect, gap: Double) -> [WindowID: Rect] {
        guard let root = tree.root else { return [:] }
        var result: [WindowID: Rect] = [:]
        place(root, in: area, gap: gap, into: &result)
        return result
    }

    public static func preselPreview(leafRect: Rect, presel: Presel, defaultRatio: Double, gap: Double) -> Rect {
        let newShare = presel.ratio ?? defaultRatio
        let axis: SplitAxis
        let newIsFirst: Bool
        switch presel.direction {
        case .west: (axis, newIsFirst) = (.horizontal, true)
        case .east: (axis, newIsFirst) = (.horizontal, false)
        case .north: (axis, newIsFirst) = (.vertical, true)
        case .south: (axis, newIsFirst) = (.vertical, false)
        }
        let (first, second) = split(leafRect, axis: axis, ratio: newIsFirst ? newShare : 1 - newShare, gap: gap)
        return newIsFirst ? first : second
    }

    public static func neighbor(from source: Rect, direction: Direction, candidates: [WindowID: Rect]) -> WindowID? {
        // Ranking: smallest edge gap, then largest perpendicular overlap, then smallest center distance, then lower id.
        struct Rank: Comparable {
            var edgeGap: Double
            var overlap: Double
            var centerDistance: Double
            var id: WindowID

            static func < (lhs: Rank, rhs: Rank) -> Bool {
                if lhs.edgeGap != rhs.edgeGap { return lhs.edgeGap < rhs.edgeGap }
                if lhs.overlap != rhs.overlap { return lhs.overlap > rhs.overlap }
                if lhs.centerDistance != rhs.centerDistance { return lhs.centerDistance < rhs.centerDistance }
                return lhs.id < rhs.id
            }
        }

        var best: Rank?
        for (id, rect) in candidates {
            let edgeGap: Double
            let overlap: Double
            switch direction {
            case .east:
                edgeGap = rect.minX - source.maxX
                overlap = min(source.maxY, rect.maxY) - max(source.minY, rect.minY)
            case .west:
                edgeGap = source.minX - rect.maxX
                overlap = min(source.maxY, rect.maxY) - max(source.minY, rect.minY)
            case .south:
                edgeGap = rect.minY - source.maxY
                overlap = min(source.maxX, rect.maxX) - max(source.minX, rect.minX)
            case .north:
                edgeGap = source.minY - rect.maxY
                overlap = min(source.maxX, rect.maxX) - max(source.minX, rect.minX)
            }
            guard edgeGap >= -neighborTolerance else { continue }
            let dx = rect.midX - source.midX
            let dy = rect.midY - source.midY
            let rank = Rank(
                edgeGap: edgeGap, overlap: overlap, centerDistance: (dx * dx + dy * dy).squareRoot(), id: id)
            if let current = best, current < rank { continue }
            best = rank
        }
        return best?.id
    }

    public static func parkSide(for main: Monitor, among all: [Monitor]) -> ParkSide {
        let others = all.filter { $0.id != main.id }
        func sharesRows(_ m: Monitor) -> Bool {
            m.frame.minY < main.frame.maxY && m.frame.maxY > main.frame.minY
        }
        let leftOccupied = others.contains {
            sharesRows($0) && $0.frame.minX < main.frame.minX && $0.frame.maxX >= main.frame.minX
        }
        guard leftOccupied else { return .left }
        let rightOccupied = others.contains {
            sharesRows($0) && $0.frame.maxX > main.frame.maxX && $0.frame.minX <= main.frame.maxX
        }
        // Both sides occupied: fall back to the left (multi-monitor is post-MVP).
        return rightOccupied ? .left : .right
    }

    /// Parks in a bottom corner of the visible frame: only `reveal` points of the window's top-right
    /// (left side) or top-left (right side) corner stay on screen.
    public static func parkedOrigin(for frame: Rect, visibleFrame: Rect, side: ParkSide, reveal: Double) -> Point {
        let y = visibleFrame.maxY - reveal
        return switch side {
        case .right: Point(x: visibleFrame.maxX - reveal, y: y)
        case .left: Point(x: visibleFrame.minX - frame.width + reveal, y: y)
        }
    }

    private static func place(_ node: BSPNode, in rect: Rect, gap: Double, into result: inout [WindowID: Rect]) {
        switch node {
        case .leaf(let id):
            result[id] = rect
        case .split(let axis, let ratio, let first, let second):
            let (firstRect, secondRect) = split(rect, axis: axis, ratio: ratio, gap: gap)
            place(first, in: firstRect, gap: gap, into: &result)
            place(second, in: secondRect, gap: gap, into: &result)
        }
    }

    /// `ratio` is the first child's share of the extent left after the gap.
    private static func split(_ rect: Rect, axis: SplitAxis, ratio: Double, gap: Double) -> (Rect, Rect) {
        switch axis {
        case .horizontal:
            let cut = ((rect.width - gap) * ratio).rounded()
            return (
                Rect(x: rect.minX, y: rect.minY, width: cut, height: rect.height),
                Rect(x: rect.minX + cut + gap, y: rect.minY, width: rect.width - cut - gap, height: rect.height)
            )
        case .vertical:
            let cut = ((rect.height - gap) * ratio).rounded()
            return (
                Rect(x: rect.minX, y: rect.minY, width: rect.width, height: cut),
                Rect(x: rect.minX, y: rect.minY + cut + gap, width: rect.width, height: rect.height - cut - gap)
            )
        }
    }
}
