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

    /// The tree with the dividers on the window's moved edges placed where `frame` puts those edges, inverting
    /// `split`. An edge moved when it is more than `tolerance` away from `previous`. An edge's divider belongs to
    /// the nearest ancestor split of the matching axis with the window on that edge's side; an edge on the area's
    /// boundary has none and is ignored. The window's other dividers stay where they are, even when a moved
    /// divider above them shifts their split. Ratios are clamped to [0.1, 0.9] like `BSPTree.resize`. Returns nil
    /// when no ratio changed.
    public static func tree(
        _ tree: BSPTree, followingEdgesOf id: WindowID, from previous: Rect, to frame: Rect, in area: Rect,
        gap: Double, tolerance: Double
    ) -> BSPTree? {
        guard let root = tree.root, let path = sides(of: id, in: root),
            let slot = frames(for: tree, in: area, gap: gap)[id]
        else { return nil }
        // Where each of the window's dividers must end up, keyed by the depth of its split.
        var dividers: [Int: (position: Double, moved: Bool)] = [:]
        func claim(_ axis: SplitAxis, inFirst: Bool, edge: KeyPath<Rect, Double>) {
            guard let depth = path.lastIndex(where: { $0.axis == axis && $0.inFirst == inFirst }) else { return }
            let moved = abs(frame[keyPath: edge] - previous[keyPath: edge]) > tolerance
            dividers[depth] = (moved ? frame[keyPath: edge] : slot[keyPath: edge], moved)
        }
        claim(.horizontal, inFirst: true, edge: \.maxX)
        claim(.horizontal, inFirst: false, edge: \.minX)
        claim(.vertical, inFirst: true, edge: \.maxY)
        claim(.vertical, inFirst: false, edge: \.minY)
        guard dividers.values.contains(where: \.moved) else { return nil }

        var changed = false
        // Top-down, so each split's rect already reflects the dividers moved above it.
        func rebuild(_ node: BSPNode, in rect: Rect, depth: Int, shifted: Bool) -> BSPNode {
            guard case .split(let axis, var ratio, let first, let second) = node else { return node }
            let inFirst = path[depth].inFirst
            var shiftsBelow = shifted
            if let divider = dividers[depth], divider.moved || shifted {
                let (start, extent) =
                    axis == .horizontal ? (rect.minX, rect.width - gap) : (rect.minY, rect.height - gap)
                // `split` ends the first child at start + cut and starts the second at start + cut + gap.
                let cut = inFirst ? divider.position - start : divider.position - gap - start
                if extent > 0 {
                    let adjusted = min(0.9, max(0.1, cut / extent))
                    if adjusted != ratio {
                        ratio = adjusted
                        changed = true
                        shiftsBelow = true
                    }
                }
            }
            let (firstRect, secondRect) = split(rect, axis: axis, ratio: ratio, gap: gap)
            let child = rebuild(
                inFirst ? first : second, in: inFirst ? firstRect : secondRect, depth: depth + 1, shifted: shiftsBelow)
            return inFirst
                ? .split(axis: axis, ratio: ratio, first: child, second: second)
                : .split(axis: axis, ratio: ratio, first: first, second: child)
        }
        let newRoot = rebuild(root, in: area, depth: 0, shifted: false)
        return changed ? BSPTree(root: newRoot) : nil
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

    /// The window in `direction` from `source`. Among the windows adjacent on that side (the nearest edge, with
    /// a perpendicular overlap), the one with the highest `recency` wins, so moving back and forth returns to
    /// the window used last; without one, the ranking below decides.
    public static func neighbor(
        from source: Rect, direction: Direction, candidates: [WindowID: Rect], recency: [WindowID: Int] = [:]
    ) -> WindowID? {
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

        var ranks: [Rank] = []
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
            ranks.append(
                Rank(edgeGap: edgeGap, overlap: overlap, centerDistance: (dx * dx + dy * dy).squareRoot(), id: id))
        }
        guard let best = ranks.min() else { return nil }
        let adjacent = ranks.filter { $0.overlap > 0 && $0.edgeGap - best.edgeGap <= neighborTolerance }
        let recent = adjacent.compactMap { rank in recency[rank.id].map { (rank.id, $0) } }.max { $0.1 < $1.1 }
        return recent?.0 ?? best.id
    }

    /// Windows of a workspace before the active one park on the left, those of a later one on the right, so
    /// each sits on the side its workspace lies. A side shared with another monitor is avoided while the
    /// other side is free; with both shared, the window keeps its side (multi-monitor is post-MVP).
    public static func parkSide(
        for workspace: WorkspaceIndex, active: WorkspaceIndex, on main: Monitor, among all: [Monitor]
    ) -> ParkSide {
        let leftOccupied = !isFree(.left, of: main, among: all)
        let rightOccupied = !isFree(.right, of: main, among: all)
        if workspace < active {
            return leftOccupied && !rightOccupied ? .right : .left
        }
        return rightOccupied && !leftOccupied ? .left : .right
    }

    /// Whether no other monitor adjoins `main` on `side`, so a window parked there shows nowhere else.
    public static func isFree(_ side: ParkSide, of main: Monitor, among all: [Monitor]) -> Bool {
        !all.contains { other in
            guard other.id != main.id, other.frame.minY < main.frame.maxY, other.frame.maxY > main.frame.minY
            else { return false }
            return switch side {
            case .left: other.frame.minX < main.frame.minX && other.frame.maxX >= main.frame.minX
            case .right: other.frame.maxX > main.frame.maxX && other.frame.minX <= main.frame.maxX
            }
        }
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

    /// The splits from the root down to the window's leaf: each one's axis and whether the window is in its first
    /// child. nil when the window is not in the tree.
    private static func sides(of id: WindowID, in node: BSPNode) -> [(axis: SplitAxis, inFirst: Bool)]? {
        switch node {
        case .leaf(let leafID):
            return leafID == id ? [] : nil
        case .split(let axis, _, let first, let second):
            if let rest = sides(of: id, in: first) { return [(axis, true)] + rest }
            if let rest = sides(of: id, in: second) { return [(axis, false)] + rest }
            return nil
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
