import Testing

@testable import TugglerCore

private func leaf(_ id: WindowID) -> BSPNode { .leaf(id) }
private func split(_ axis: SplitAxis, _ ratio: Double, _ a: BSPNode, _ b: BSPNode) -> BSPNode {
    .split(axis: axis, ratio: ratio, first: a, second: b)
}

/// H(1 | V(2 / H(3 | 4)))
private func sampleTree() -> BSPTree {
    BSPTree(
        root: split(
            .horizontal, 0.25, leaf(1),
            split(.vertical, 0.75, leaf(2), split(.horizontal, 0.5, leaf(3), leaf(4)))))
}

@Suite struct BSPTreeTests {
    @Test func insertIntoEmptyMakesRoot() {
        var tree = BSPTree()
        tree.insert(1, plan: SplitPlan(target: nil, axis: .horizontal, newIsFirst: false, newRatio: 0.5))
        #expect(tree.root == leaf(1))
    }

    @Test func insertConvertsNewRatioToFirstChildShare() {
        var tree = BSPTree(root: leaf(1))
        tree.insert(2, plan: SplitPlan(target: 1, axis: .horizontal, newIsFirst: false, newRatio: 0.3))
        #expect(tree.root == split(.horizontal, 0.7, leaf(1), leaf(2)))
        tree.insert(3, plan: SplitPlan(target: 1, axis: .vertical, newIsFirst: true, newRatio: 0.3))
        #expect(tree.root == split(.horizontal, 0.7, split(.vertical, 0.3, leaf(3), leaf(1)), leaf(2)))
    }

    @Test func leavesAreInOrderAndDepth() {
        let tree = sampleTree()
        #expect(tree.leaves == [1, 2, 3, 4])
        #expect(tree.contains(3))
        #expect(!tree.contains(9))
        #expect(tree.depth(of: 1) == 1)
        #expect(tree.depth(of: 4) == 3)
        #expect(tree.depth(of: 9) == nil)
        #expect(BSPTree().leaves.isEmpty)
        #expect(BSPTree(root: leaf(1)).depth(of: 1) == 0)
    }

    @Test func removeOnlyLeafEmptiesTree() {
        var tree = BSPTree(root: leaf(1))
        tree.remove(1)
        #expect(tree.root == nil)
    }

    @Test func removeReplacesParentWithSibling() {
        var tree = sampleTree()
        tree.remove(2)
        #expect(tree.root == split(.horizontal, 0.25, leaf(1), split(.horizontal, 0.5, leaf(3), leaf(4))))
    }

    @Test func removeKeepsSiblingRatios() {
        var tree = sampleTree()
        tree.remove(1)
        #expect(tree.root == split(.vertical, 0.75, leaf(2), split(.horizontal, 0.5, leaf(3), leaf(4))))
    }

    @Test func removeUnknownIsNoOp() {
        var tree = sampleTree()
        tree.remove(99)
        #expect(tree == sampleTree())
    }

    @Test func swapExchangesLeaves() {
        var tree = sampleTree()
        tree.swap(1, 4)
        #expect(tree.leaves == [4, 2, 3, 1])
        tree.swap(1, 99)
        #expect(tree.leaves == [4, 2, 3, 1])
    }

    @Test func rotate90Table() {
        var h = BSPTree(root: split(.horizontal, 0.3, leaf(1), leaf(2)))
        h.rotate(.cw90)
        #expect(h.root == split(.vertical, 0.3, leaf(1), leaf(2)))
        var v = BSPTree(root: split(.vertical, 0.3, leaf(1), leaf(2)))
        v.rotate(.cw90)
        #expect(v.root == split(.horizontal, 0.7, leaf(2), leaf(1)))
    }

    @Test func rotate180SwapsEveryNode() {
        var tree = BSPTree(root: split(.horizontal, 0.3, leaf(1), split(.vertical, 0.2, leaf(2), leaf(3))))
        tree.rotate(.r180)
        #expect(tree.root == split(.horizontal, 0.7, split(.vertical, 0.8, leaf(3), leaf(2)), leaf(1)))
    }

    @Test func rotationIdentities() {
        var four = sampleTree()
        for _ in 0..<4 { four.rotate(.cw90) }
        #expect(four == sampleTree())

        var twice = sampleTree()
        twice.rotate(.r180)
        twice.rotate(.r180)
        #expect(twice == sampleTree())

        var inverse = sampleTree()
        inverse.rotate(.cw90)
        inverse.rotate(.cw270)
        #expect(inverse == sampleTree())

        var inverseReversed = sampleTree()
        inverseReversed.rotate(.cw270)
        inverseReversed.rotate(.cw90)
        #expect(inverseReversed == sampleTree())
    }

    @Test func flipMirrorsOnlyMatchingAxis() {
        var tree = sampleTree()
        tree.flip(.horizontal)
        #expect(
            tree.root
                == split(
                    .horizontal, 0.75,
                    split(.vertical, 0.75, leaf(2), split(.horizontal, 0.5, leaf(4), leaf(3))), leaf(1)))
        var vertical = sampleTree()
        vertical.flip(.vertical)
        #expect(
            vertical.root
                == split(
                    .horizontal, 0.25, leaf(1),
                    split(.vertical, 0.25, split(.horizontal, 0.5, leaf(3), leaf(4)), leaf(2))))
    }

    @Test func flipTwiceIsIdentity() {
        for axis in [FlipAxis.horizontal, .vertical] {
            var tree = sampleTree()
            tree.flip(axis)
            tree.flip(axis)
            #expect(tree == sampleTree())
        }
    }

    @Test func balanceUsesLeafCounts() {
        var tree = BSPTree(root: split(.horizontal, 0.8, split(.vertical, 0.2, leaf(1), leaf(2)), leaf(3)))
        tree.balance()
        #expect(tree.root == split(.horizontal, 2.0 / 3.0, split(.vertical, 0.5, leaf(1), leaf(2)), leaf(3)))

        var right = BSPTree(root: split(.horizontal, 0.8, leaf(1), split(.vertical, 0.2, leaf(2), leaf(3))))
        right.balance()
        #expect(right.root == split(.horizontal, 1.0 / 3.0, leaf(1), split(.vertical, 0.5, leaf(2), leaf(3))))
    }

    @Test func resizeGrowsTowardDirection() {
        var tree = BSPTree(root: split(.horizontal, 0.5, leaf(1), leaf(2)))
        #expect(resize(&tree, 1, toward: .east, delta: 0.1))
        #expect(tree.root == split(.horizontal, 0.6, leaf(1), leaf(2)))
        #expect(resize(&tree, 2, toward: .west, delta: 0.1))
        #expect(tree.root == split(.horizontal, 0.5, leaf(1), leaf(2)))
        #expect(resize(&tree, 1, toward: .east, delta: -0.1))
        #expect(tree.root == split(.horizontal, 0.4, leaf(1), leaf(2)))
    }

    @Test func resizeUsesNearestMatchingAncestor() {
        var tree = BSPTree(root: split(.horizontal, 0.5, split(.vertical, 0.5, leaf(1), leaf(2)), leaf(3)))
        #expect(resize(&tree, 2, toward: .north, delta: 0.1))
        #expect(tree.root == split(.horizontal, 0.5, split(.vertical, 0.4, leaf(1), leaf(2)), leaf(3)))
        #expect(resize(&tree, 2, toward: .east, delta: 0.1))
        #expect(tree.root == split(.horizontal, 0.6, split(.vertical, 0.4, leaf(1), leaf(2)), leaf(3)))
    }

    @Test func resizeClampsRatio() {
        var tree = BSPTree(root: split(.vertical, 0.85, leaf(1), leaf(2)))
        #expect(resize(&tree, 1, toward: .south, delta: 0.3))
        #expect(tree.root == split(.vertical, 0.9, leaf(1), leaf(2)))
        #expect(resize(&tree, 1, toward: .south, delta: -2))
        #expect(tree.root == split(.vertical, 0.1, leaf(1), leaf(2)))
    }

    @Test func resizeReturnsFalseWithoutSuitableAncestor() {
        var tree = BSPTree(root: split(.horizontal, 0.5, leaf(1), leaf(2)))
        #expect(!resize(&tree, 1, toward: .west, delta: 0.1))  // window is on the wrong side
        #expect(!resize(&tree, 1, toward: .south, delta: 0.1))  // no vertical ancestor
        #expect(!resize(&tree, 9, toward: .east, delta: 0.1))  // unknown window
        #expect(tree.root == split(.horizontal, 0.5, leaf(1), leaf(2)))
        var single = BSPTree(root: leaf(1))
        #expect(!resize(&single, 1, toward: .east, delta: 0.1))
        var empty = BSPTree()
        #expect(!resize(&empty, 1, toward: .east, delta: 0.1))
    }
}

/// `#expect` cannot call mutating members directly.
private func resize(_ tree: inout BSPTree, _ id: WindowID, toward: Direction, delta: Double) -> Bool {
    tree.resize(id, toward: toward, delta: delta)
}
