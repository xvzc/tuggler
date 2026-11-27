import Testing
@testable import TugglerCore

private func split(_ axis: SplitAxis, _ ratio: Double, _ a: BSPNode, _ b: BSPNode) -> BSPNode {
    .split(axis: axis, ratio: ratio, first: a, second: b)
}

@Suite struct LayoutFollowEdgesTests {
    private static let area = Rect(x: 10, y: 10, width: 1420, height: 880)
    private static let gap = 8.0

    private func follow(_ tree: BSPTree, _ id: WindowID, to frame: Rect) -> BSPTree? {
        let previous = LayoutEngine.frames(for: tree, in: Self.area, gap: Self.gap)[id]!
        return LayoutEngine.tree(
            tree, followingEdgesOf: id, from: previous, to: frame, in: Self.area, gap: Self.gap, tolerance: 2)
    }

    private func frames(_ tree: BSPTree?) -> [WindowID: Rect] {
        LayoutEngine.frames(for: tree ?? BSPTree(), in: Self.area, gap: Self.gap)
    }

    @Test func draggedRightEdgeMovesDividerExactlyThere() {
        let tree = BSPTree(root: split(.horizontal, 0.5, .leaf(1), .leaf(2)))
        let left = frames(tree)[1]!
        let followed = follow(tree, 1, to: Rect(x: left.minX, y: left.minY, width: 918, height: left.height))
        // 918 of the 1412pt left after the gap.
        #expect(followed?.root == split(.horizontal, 918.0 / 1412.0, .leaf(1), .leaf(2)))
        #expect(frames(followed)[1]?.maxX == 928)
        #expect(frames(followed)[2] == Rect(x: 936, y: 10, width: 494, height: 880))
    }

    @Test func draggedLeftEdgeOfSecondChildAccountsForTheGap() {
        let tree = BSPTree(root: split(.horizontal, 0.5, .leaf(1), .leaf(2)))
        let right = frames(tree)[2]!
        let followed = follow(tree, 2, to: Rect(x: 600, y: right.minY, width: right.maxX - 600, height: right.height))
        #expect(frames(followed)[2]?.minX == 600)
        #expect(frames(followed)[1]?.maxX == 592)
    }

    @Test func eachEdgeMovesItsNearestAncestorSplit() {
        // 1 | (2 | 3): 3's left edge is the inner divider, 2's left edge the root one.
        let tree = BSPTree(root: split(.horizontal, 0.5, .leaf(1), split(.horizontal, 0.5, .leaf(2), .leaf(3))))
        let three = frames(tree)[3]!
        let movedThree = follow(
            tree, 3, to: Rect(x: three.minX - 100, y: three.minY, width: three.width + 100, height: three.height))
        guard case .split(_, let rootRatio, _, .split(_, let innerRatio, _, _)) = movedThree?.root else {
            Issue.record("tree shape changed")
            return
        }
        #expect(rootRatio == 0.5)
        #expect(innerRatio < 0.5)
        #expect(frames(movedThree)[3]?.minX == three.minX - 100)

        // 2's unmoved right edge stays put although the root divider moved its split.
        let two = frames(tree)[2]!
        let movedTwo = follow(
            tree, 2, to: Rect(x: two.minX - 100, y: two.minY, width: two.width + 100, height: two.height))
        #expect(frames(movedTwo)[2]?.minX == two.minX - 100)
        #expect(frames(movedTwo)[2]?.maxX == two.maxX)
    }

    @Test func bothEdgesOfANestedLeafLandWhereDragged() {
        // The inner divider is placed inside the inner split's rect as already moved by the root divider.
        let tree = BSPTree(root: split(.horizontal, 0.5, .leaf(1), split(.horizontal, 0.5, .leaf(2), .leaf(3))))
        let target = Rect(x: 500, y: 10, width: 600, height: 880)
        let followed = follow(tree, 2, to: target)
        #expect(frames(followed)[2] == target)
    }

    @Test func verticalEdgeOfANestedLeafMovesTheMatchingAxis() {
        // 1 | (2 / 3): 3's top edge is the inner vertical divider.
        let tree = BSPTree(root: split(.horizontal, 0.5, .leaf(1), split(.vertical, 0.5, .leaf(2), .leaf(3))))
        let three = frames(tree)[3]!
        let followed = follow(tree, 3, to: Rect(x: three.minX, y: 300, width: three.width, height: three.maxY - 300))
        #expect(frames(followed)[3]?.minY == 300)
        #expect(frames(followed)[2]?.maxY == 292)
        #expect(frames(followed)[1] == frames(tree)[1])
    }

    @Test func edgesOnTheAreaBoundaryAreIgnored() {
        let tree = BSPTree(root: split(.horizontal, 0.5, .leaf(1), .leaf(2)))
        let left = frames(tree)[1]!
        #expect(follow(tree, 1, to: Rect(x: 100, y: left.minY, width: left.maxX - 100, height: left.height)) == nil)
        #expect(follow(tree, 1, to: Rect(x: left.minX, y: left.minY, width: left.width, height: 500)) == nil)
    }

    @Test func ratiosAreClamped() {
        let tree = BSPTree(root: split(.horizontal, 0.5, .leaf(1), .leaf(2)))
        let left = frames(tree)[1]!
        let followed = follow(tree, 1, to: Rect(x: left.minX, y: left.minY, width: 1400, height: left.height))
        #expect(followed?.root == split(.horizontal, 0.9, .leaf(1), .leaf(2)))
    }

    @Test func movesWithinToleranceChangeNothing() {
        let tree = BSPTree(root: split(.horizontal, 0.5, .leaf(1), .leaf(2)))
        let left = frames(tree)[1]!
        let nudged = Rect(x: left.minX, y: left.minY, width: left.width + 2, height: left.height)
        #expect(follow(tree, 1, to: nudged) == nil)
    }
}
