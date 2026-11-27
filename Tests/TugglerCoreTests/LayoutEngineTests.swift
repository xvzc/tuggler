import Testing
@testable import TugglerCore

private func split(_ axis: SplitAxis, _ ratio: Double, _ a: BSPNode, _ b: BSPNode) -> BSPNode {
    .split(axis: axis, ratio: ratio, first: a, second: b)
}

private func monitor(_ id: UInt32, x: Double, main: Bool = false) -> Monitor {
    let frame = Rect(x: x, y: 0, width: 1440, height: 900)
    return Monitor(id: MonitorID(rawValue: id), frame: frame, visibleFrame: frame, isMain: main)
}

@Suite struct LayoutFramesTests {
    @Test func tilingAreaAppliesPadding() {
        let area = LayoutEngine.tilingArea(
            visibleFrame: Rect(x: 0, y: 25, width: 1440, height: 875),
            padding: Insets(top: 10, bottom: 10, left: 10, right: 10))
        #expect(area == Rect(x: 10, y: 35, width: 1420, height: 855))
    }

    @Test func emptyTreeHasNoFrames() {
        #expect(LayoutEngine.frames(for: BSPTree(), in: Rect(x: 0, y: 0, width: 100, height: 100), gap: 8).isEmpty)
    }

    @Test func singleLeafFillsArea() {
        let area = Rect(x: 10, y: 10, width: 1420, height: 880)
        #expect(LayoutEngine.frames(for: BSPTree(root: .leaf(1)), in: area, gap: 8) == [1: area])
    }

    @Test func twoLeavesAreExactlyGapApartAndCoverArea() {
        let area = Rect(x: 10, y: 10, width: 1420, height: 880)
        let tree = BSPTree(root: split(.horizontal, 0.5, .leaf(1), .leaf(2)))
        let f = LayoutEngine.frames(for: tree, in: area, gap: 8)
        #expect(f[2]!.minX - f[1]!.maxX == 8)
        #expect(f[1]!.minX == area.minX)
        #expect(f[2]!.maxX == area.maxX)
        #expect(f[1]!.width + 8 + f[2]!.width == area.width)
        #expect(f[1]!.height == area.height && f[2]!.height == area.height)
    }

    @Test func verticalSplitStacksWithGap() {
        let area = Rect(x: 0, y: 0, width: 1000, height: 801)
        let tree = BSPTree(root: split(.vertical, 0.25, .leaf(1), .leaf(2)))
        let f = LayoutEngine.frames(for: tree, in: area, gap: 9)
        #expect(f[1]!.height == (792 * 0.25).rounded())
        #expect(f[2]!.minY - f[1]!.maxY == 9)
        #expect(f[2]!.maxY == area.maxY)
    }

    @Test func nestedTreeRoundsToWholePoints() {
        let area = Rect(x: 0, y: 0, width: 1001, height: 700)
        let tree = BSPTree(root: split(.horizontal, 0.5, .leaf(1), split(.vertical, 1.0 / 3.0, .leaf(2), .leaf(3))))
        let f = LayoutEngine.frames(for: tree, in: area, gap: 8)
        for r in f.values {
            #expect(r.minX == r.minX.rounded() && r.minY == r.minY.rounded())
            #expect(r.width == r.width.rounded() && r.height == r.height.rounded())
        }
        #expect(f[3]!.minY - f[2]!.maxY == 8)
        #expect(f[2]!.minX == f[3]!.minX && f[2]!.maxX == area.maxX)
        #expect(f[2]!.minX - f[1]!.maxX == 8)
        #expect(f[3]!.maxY == area.maxY)
    }
}

@Suite struct LayoutPreselTests {
    let leaf = Rect(x: 0, y: 0, width: 1008, height: 800)

    @Test func eastTakesSecondHalf() {
        let r = LayoutEngine.preselPreview(
            leafRect: leaf, presel: Presel(target: 1, direction: .east, ratio: nil), defaultRatio: 0.5, gap: 8)
        #expect(r == Rect(x: 508, y: 0, width: 500, height: 800))
    }

    @Test func westTakesFirstPartWithPreselRatio() {
        let r = LayoutEngine.preselPreview(
            leafRect: leaf, presel: Presel(target: 1, direction: .west, ratio: 0.3), defaultRatio: 0.5, gap: 8)
        #expect(r == Rect(x: 0, y: 0, width: 300, height: 800))
    }

    @Test func northAndSouth() {
        let n = LayoutEngine.preselPreview(
            leafRect: leaf, presel: Presel(target: 1, direction: .north, ratio: nil), defaultRatio: 0.5, gap: 0)
        #expect(n == Rect(x: 0, y: 0, width: 1008, height: 400))
        let s = LayoutEngine.preselPreview(
            leafRect: leaf, presel: Presel(target: 1, direction: .south, ratio: nil), defaultRatio: 0.5, gap: 0)
        #expect(s == Rect(x: 0, y: 400, width: 1008, height: 400))
    }
}

@Suite struct LayoutNeighborTests {
    let source = Rect(x: 100, y: 100, width: 100, height: 100)

    @Test func nothingQualifiesReturnsNil() {
        #expect(
            LayoutEngine.neighbor(
                from: source, direction: .east, candidates: [1: Rect(x: 0, y: 100, width: 100, height: 100)]) == nil)
        #expect(LayoutEngine.neighbor(from: source, direction: .east, candidates: [:]) == nil)
    }

    @Test func nearestEdgeWins() {
        let c: [WindowID: Rect] = [
            1: Rect(x: 300, y: 100, width: 100, height: 100),
            2: Rect(x: 210, y: 100, width: 100, height: 100),
        ]
        #expect(LayoutEngine.neighbor(from: source, direction: .east, candidates: c) == 2)
    }

    @Test func tieOnGapPrefersLargerOverlap() {
        let c: [WindowID: Rect] = [
            1: Rect(x: 210, y: 0, width: 100, height: 120),  // overlap 20
            2: Rect(x: 210, y: 150, width: 100, height: 100),  // overlap 50
        ]
        #expect(LayoutEngine.neighbor(from: source, direction: .east, candidates: c) == 2)
    }

    @Test func tieOnOverlapPrefersCloserCenterThenLowerID() {
        let c: [WindowID: Rect] = [
            5: Rect(x: 210, y: 100, width: 200, height: 100),  // center farther
            9: Rect(x: 210, y: 100, width: 100, height: 100),
        ]
        #expect(LayoutEngine.neighbor(from: source, direction: .east, candidates: c) == 9)
        let same: [WindowID: Rect] = [
            7: Rect(x: 210, y: 100, width: 100, height: 100),
            3: Rect(x: 210, y: 100, width: 100, height: 100),
        ]
        #expect(LayoutEngine.neighbor(from: source, direction: .east, candidates: same) == 3)
    }

    @Test func oneOverlapPointIsTolerated() {
        let ok: [WindowID: Rect] = [1: Rect(x: 199, y: 100, width: 100, height: 100)]
        #expect(LayoutEngine.neighbor(from: source, direction: .east, candidates: ok) == 1)
        let tooFar: [WindowID: Rect] = [1: Rect(x: 198, y: 100, width: 100, height: 100)]
        #expect(LayoutEngine.neighbor(from: source, direction: .east, candidates: tooFar) == nil)
    }

    @Test func allDirections() {
        let c: [WindowID: Rect] = [
            1: Rect(x: 100, y: 0, width: 100, height: 90),  // north
            2: Rect(x: 100, y: 210, width: 100, height: 90),  // south
            3: Rect(x: 0, y: 100, width: 90, height: 100),  // west
            4: Rect(x: 210, y: 100, width: 90, height: 100),  // east
        ]
        #expect(LayoutEngine.neighbor(from: source, direction: .north, candidates: c) == 1)
        #expect(LayoutEngine.neighbor(from: source, direction: .south, candidates: c) == 2)
        #expect(LayoutEngine.neighbor(from: source, direction: .west, candidates: c) == 3)
        #expect(LayoutEngine.neighbor(from: source, direction: .east, candidates: c) == 4)
    }
}

@Suite struct LayoutParkTests {
    @Test func parkedOriginRightAndLeft() {
        let visible = Rect(x: 0, y: 25, width: 1440, height: 875)
        let frame = Rect(x: 200, y: 300, width: 600, height: 400)
        let right = LayoutEngine.parkedOrigin(for: frame, visibleFrame: visible, side: .right, reveal: 1)
        #expect(right == Point(x: visible.maxX - 1, y: visible.maxY - 1))
        let left = LayoutEngine.parkedOrigin(for: frame, visibleFrame: visible, side: .left, reveal: 1)
        #expect(left == Point(x: visible.minX - frame.width + 1, y: visible.maxY - 1))
    }

    private static let ws1 = WorkspaceIndex(1)!
    private static let ws3 = WorkspaceIndex(3)!
    private static let ws5 = WorkspaceIndex(5)!

    @Test func parkSideFollowsWorkspaceOrderWhenAlone() {
        let m = monitor(1, x: 0, main: true)
        #expect(LayoutEngine.parkSide(for: Self.ws1, active: Self.ws3, on: m, among: [m]) == .left)
        #expect(LayoutEngine.parkSide(for: Self.ws5, active: Self.ws3, on: m, among: [m]) == .right)
    }

    @Test func parkSideAvoidsASideSharedWithAMonitor() {
        let m = monitor(1, x: 0, main: true)
        let leftShared = [m, monitor(2, x: -1440)]
        #expect(LayoutEngine.parkSide(for: Self.ws1, active: Self.ws3, on: m, among: leftShared) == .right)
        #expect(LayoutEngine.parkSide(for: Self.ws5, active: Self.ws3, on: m, among: leftShared) == .right)
        let rightShared = [m, monitor(2, x: 1440)]
        #expect(LayoutEngine.parkSide(for: Self.ws1, active: Self.ws3, on: m, among: rightShared) == .left)
        #expect(LayoutEngine.parkSide(for: Self.ws5, active: Self.ws3, on: m, among: rightShared) == .left)
    }

    @Test func parkSideKeepsItsSideWhenBothAreShared() {
        let m = monitor(1, x: 0, main: true)
        let both = [m, monitor(2, x: 1440), monitor(3, x: -1440)]
        #expect(LayoutEngine.parkSide(for: Self.ws1, active: Self.ws3, on: m, among: both) == .left)
        #expect(LayoutEngine.parkSide(for: Self.ws5, active: Self.ws3, on: m, among: both) == .right)
    }
}
