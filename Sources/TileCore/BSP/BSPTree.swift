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
    public var leaves: [WindowID] { fatalError("unimplemented") }

    public func contains(_ id: WindowID) -> Bool { fatalError("unimplemented") }

    public func depth(of id: WindowID) -> Int? { fatalError("unimplemented") }

    /// `plan.target == nil` means the tree must be empty.
    public mutating func insert(_ new: WindowID, plan: SplitPlan) { fatalError("unimplemented") }

    public mutating func remove(_ id: WindowID) { fatalError("unimplemented") }

    public mutating func swap(_ a: WindowID, _ b: WindowID) { fatalError("unimplemented") }

    public mutating func rotate(_ r: Rotation) { fatalError("unimplemented") }

    public mutating func flip(_ f: FlipAxis) { fatalError("unimplemented") }

    public mutating func balance() { fatalError("unimplemented") }

    public mutating func resize(_ id: WindowID, toward: Direction, delta: Double) -> Bool {
        fatalError("unimplemented")
    }
}
