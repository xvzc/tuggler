public enum SplitAxis: Sendable, Equatable {
    case horizontal  // first = left
    case vertical    // first = top
}

public indirect enum BSPNode: Equatable, Sendable {
    case leaf(WindowID)
    case split(axis: SplitAxis, ratio: Double, first: BSPNode, second: BSPNode)
}

public struct SplitPlan: Equatable, Sendable {
    public var target: WindowID?
    public var axis: SplitAxis
    public var newIsFirst: Bool
    public var newRatio: Double

    public init(target: WindowID?, axis: SplitAxis, newIsFirst: Bool, newRatio: Double) {
        self.target = target
        self.axis = axis
        self.newIsFirst = newIsFirst
        self.newRatio = newRatio
    }
}

public enum SplitScheme: String, Sendable, Codable { case longestSide = "longest_side", spiral }
public enum Rotation: Int, Sendable { case cw90 = 90, r180 = 180, cw270 = 270 }
public enum FlipAxis: String, Sendable { case horizontal, vertical }

public struct Presel: Equatable, Sendable {
    public var target: WindowID
    public var direction: Direction
    public var ratio: Double?

    public init(target: WindowID, direction: Direction, ratio: Double?) {
        self.target = target
        self.direction = direction
        self.ratio = ratio
    }
}

public struct BSPTree: Equatable, Sendable {
    public var root: BSPNode?

    public init(root: BSPNode? = nil) {
        self.root = root
    }

    /// In-order (first before second).
    public var leaves: [WindowID] { root.map(Self.leaves(of:)) ?? [] }

    public func contains(_ id: WindowID) -> Bool { leaves.contains(id) }

    /// Number of ancestors of the leaf, or nil when the window is not in the tree.
    public func depth(of id: WindowID) -> Int? {
        func walk(_ node: BSPNode, _ depth: Int) -> Int? {
            switch node {
            case .leaf(let leafID):
                return leafID == id ? depth : nil
            case .split(_, _, let first, let second):
                return walk(first, depth + 1) ?? walk(second, depth + 1)
            }
        }
        return root.flatMap { walk($0, 0) }
    }

    /// `plan.target == nil` means the tree must be empty. `plan.newRatio` is the new window's share;
    /// the stored split ratio is the first child's share.
    public mutating func insert(_ new: WindowID, plan: SplitPlan) {
        guard let target = plan.target else {
            root = .leaf(new)
            return
        }
        func walk(_ node: BSPNode) -> BSPNode {
            switch node {
            case .leaf(let id) where id == target:
                let newLeaf = BSPNode.leaf(new)
                return plan.newIsFirst
                    ? .split(axis: plan.axis, ratio: plan.newRatio, first: newLeaf, second: node)
                    : .split(axis: plan.axis, ratio: 1 - plan.newRatio, first: node, second: newLeaf)
            case .leaf:
                return node
            case .split(let axis, let ratio, let first, let second):
                return .split(axis: axis, ratio: ratio, first: walk(first), second: walk(second))
            }
        }
        root = root.map(walk)
    }

    /// The sibling subtree replaces the parent.
    public mutating func remove(_ id: WindowID) {
        func walk(_ node: BSPNode) -> BSPNode? {
            switch node {
            case .leaf(let leafID):
                return leafID == id ? nil : node
            case .split(let axis, let ratio, let first, let second):
                switch (walk(first), walk(second)) {
                case (nil, nil): return nil
                case (let only?, nil), (nil, let only?): return only
                case (let newFirst?, let newSecond?):
                    return .split(axis: axis, ratio: ratio, first: newFirst, second: newSecond)
                }
            }
        }
        root = root.flatMap(walk)
    }

    public mutating func swap(_ a: WindowID, _ b: WindowID) {
        guard a != b, contains(a), contains(b) else { return }
        func walk(_ node: BSPNode) -> BSPNode {
            switch node {
            case .leaf(let id):
                return .leaf(id == a ? b : id == b ? a : id)
            case .split(let axis, let ratio, let first, let second):
                return .split(axis: axis, ratio: ratio, first: walk(first), second: walk(second))
            }
        }
        root = root.map(walk)
    }

    public mutating func rotate(_ r: Rotation) {
        func walk(_ node: BSPNode) -> BSPNode {
            guard case .split(let axis, let ratio, let first, let second) = node else { return node }
            let f = walk(first)
            let s = walk(second)
            let turnedAxis: SplitAxis = axis == .horizontal ? .vertical : .horizontal
            switch (r, axis) {
            case (.r180, _):
                return .split(axis: axis, ratio: 1 - ratio, first: s, second: f)
            case (.cw90, .horizontal), (.cw270, .vertical):
                return .split(axis: turnedAxis, ratio: ratio, first: f, second: s)
            case (.cw90, .vertical), (.cw270, .horizontal):
                return .split(axis: turnedAxis, ratio: 1 - ratio, first: s, second: f)
            }
        }
        root = root.map(walk)
    }

    /// `flip horizontal` mirrors left and right; `flip vertical` mirrors top and bottom.
    public mutating func flip(_ f: FlipAxis) {
        let mirroredAxis: SplitAxis = f == .horizontal ? .horizontal : .vertical
        func walk(_ node: BSPNode) -> BSPNode {
            guard case .split(let axis, let ratio, let first, let second) = node else { return node }
            let newFirst = walk(first)
            let newSecond = walk(second)
            return axis == mirroredAxis
                ? .split(axis: axis, ratio: 1 - ratio, first: newSecond, second: newFirst)
                : .split(axis: axis, ratio: ratio, first: newFirst, second: newSecond)
        }
        root = root.map(walk)
    }

    /// Each ratio becomes leaves(first) / leaves(total).
    public mutating func balance() {
        func walk(_ node: BSPNode) -> BSPNode {
            guard case .split(let axis, _, let first, let second) = node else { return node }
            let firstCount = Double(Self.leaves(of: first).count)
            let secondCount = Double(Self.leaves(of: second).count)
            return .split(
                axis: axis, ratio: firstCount / (firstCount + secondCount),
                first: walk(first), second: walk(second))
        }
        root = root.map(walk)
    }

    /// Grows the window toward `toward` by `delta` (negative shrinks), clamping the ratio to [0.1, 0.9].
    /// Returns false when no ancestor has a matching axis with the window on the side facing `toward`.
    public mutating func resize(_ id: WindowID, toward: Direction, delta: Double) -> Bool {
        let axis: SplitAxis = (toward == .east || toward == .west) ? .horizontal : .vertical
        let inFirst = toward == .east || toward == .south
        func walk(_ node: BSPNode) -> BSPNode? {
            guard case .split(let nodeAxis, let ratio, let first, let second) = node else { return nil }
            let inFirstChild = Self.leaves(of: first).contains(id)
            guard inFirstChild || Self.leaves(of: second).contains(id) else { return nil }
            if let newChild = walk(inFirstChild ? first : second) {
                return inFirstChild
                    ? .split(axis: nodeAxis, ratio: ratio, first: newChild, second: second)
                    : .split(axis: nodeAxis, ratio: ratio, first: first, second: newChild)
            }
            guard nodeAxis == axis, inFirstChild == inFirst else { return nil }
            let adjusted = min(0.9, max(0.1, ratio + (inFirst ? delta : -delta)))
            return .split(axis: nodeAxis, ratio: adjusted, first: first, second: second)
        }
        guard let newRoot = root.flatMap(walk) else { return false }
        root = newRoot
        return true
    }

    private static func leaves(of node: BSPNode) -> [WindowID] {
        switch node {
        case .leaf(let id): return [id]
        case .split(_, _, let first, let second): return leaves(of: first) + leaves(of: second)
        }
    }
}
