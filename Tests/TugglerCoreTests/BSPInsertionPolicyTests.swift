import Testing

@testable import TugglerCore

@Suite struct BSPInsertionPolicyTests {
    private func plan(
        target: WindowID? = 1, rect: Rect? = Rect(x: 0, y: 0, width: 100, height: 100), depth: Int = 0,
        scheme: SplitScheme = .longestSide, presel: Presel? = nil
    ) -> SplitPlan {
        InsertionPolicy.plan(
            target: target, targetRect: rect, depth: depth, scheme: scheme, defaultRatio: 0.5, presel: presel)
    }

    @Test func emptyTreeHasNilTarget() {
        #expect(plan(target: nil, rect: nil).target == nil)
    }

    @Test func longestSideLandscapeAndPortrait() {
        let landscape = plan(rect: Rect(x: 0, y: 0, width: 200, height: 100))
        #expect(landscape == SplitPlan(target: 1, axis: .horizontal, newIsFirst: false, newRatio: 0.5))
        let portrait = plan(rect: Rect(x: 0, y: 0, width: 100, height: 200))
        #expect(portrait == SplitPlan(target: 1, axis: .vertical, newIsFirst: false, newRatio: 0.5))
        let square = plan(rect: Rect(x: 0, y: 0, width: 100, height: 100))
        #expect(square.axis == .horizontal)
    }

    @Test func spiralCyclesByDepth() {
        let expected: [(SplitAxis, Bool)] = [
            (.horizontal, false), (.vertical, false), (.horizontal, true), (.vertical, true),
        ]
        for depth in 0..<8 {
            let p = plan(depth: depth, scheme: .spiral)
            #expect(p.axis == expected[depth % 4].0)
            #expect(p.newIsFirst == expected[depth % 4].1)
        }
    }

    @Test func spiralFiveInsertions() {
        var tree = BSPTree()
        var target: WindowID? = nil
        for next in WindowID(1)...5 {
            let p = plan(target: target, depth: target.flatMap { tree.depth(of: $0) } ?? 0, scheme: .spiral)
            tree.insert(next, plan: p)
            target = next
        }
        func split(_ axis: SplitAxis, _ a: BSPNode, _ b: BSPNode) -> BSPNode {
            .split(axis: axis, ratio: 0.5, first: a, second: b)
        }
        let expected = split(
            .horizontal, .leaf(1),
            split(
                .vertical, .leaf(2),
                split(.horizontal, split(.vertical, .leaf(5), .leaf(4)), .leaf(3))))
        #expect(tree.root == expected)
    }

    @Test func preselDirectionTable() {
        let cases: [(Direction, SplitAxis, Bool)] = [
            (.west, .horizontal, true), (.east, .horizontal, false),
            (.north, .vertical, true), (.south, .vertical, false),
        ]
        for (direction, axis, newIsFirst) in cases {
            let p = plan(target: 7, scheme: .spiral, presel: Presel(target: 3, direction: direction, ratio: 0.3))
            #expect(p == SplitPlan(target: 3, axis: axis, newIsFirst: newIsFirst, newRatio: 0.3))
        }
    }

    @Test func preselWithoutRatioUsesDefault() {
        let p = plan(presel: Presel(target: 3, direction: .east, ratio: nil))
        #expect(p.newRatio == 0.5)
    }
}
