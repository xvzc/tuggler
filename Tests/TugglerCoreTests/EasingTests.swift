import Testing
@testable import TugglerCore

@Suite struct EasingTests {
    @Test func expoOutStartsAndEndsExactly() {
        #expect(Easing.expoOut(0) == 0)
        #expect(Easing.expoOut(1) == 1)
        #expect(Easing.expoOut(-1) == 0)
        #expect(Easing.expoOut(2) == 1)
    }

    @Test func expoOutCoversMostOfTheDistanceEarly() {
        #expect((0.79...0.82).contains(Easing.expoOut(1.0 / 3)))
        #expect(Easing.expoOut(0.5) > 0.9)
    }

    @Test func expoOutIsIncreasing() {
        let values = stride(from: 0.0, through: 1.0, by: 0.05).map(Easing.expoOut)
        #expect(zip(values, values.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test func interpolateMixesEveryEdge() {
        let from = Rect(x: 0, y: 0, width: 100, height: 200)
        let to = Rect(x: 100, y: 50, width: 300, height: 0)
        #expect(Easing.interpolate(from, to, 0) == from)
        #expect(Easing.interpolate(from, to, 1) == to)
        #expect(Easing.interpolate(from, to, 0.5) == Rect(x: 50, y: 25, width: 200, height: 100))
    }

    private static let slot = Rect(x: 400, y: 100, width: 640, height: 600)
    private static let rightCorner = Rect(x: 1439, y: 899, width: 640, height: 600)
    private static let leftCorner = Rect(x: -639, y: 899, width: 640, height: 600)

    private static func close(_ a: Rect, _ b: Rect) -> Bool {
        abs(a.minX - b.minX) < 1e-6 && abs(a.minY - b.minY) < 1e-6 && abs(a.width - b.width) < 1e-6
            && abs(a.height - b.height) < 1e-6
    }

    @Test func orbitStartsAndEndsAtTheEndpoints() {
        #expect(Self.close(Easing.orbit(Self.slot, Self.rightCorner, 0), Self.slot))
        #expect(Self.close(Easing.orbit(Self.slot, Self.rightCorner, 1), Self.rightCorner))
    }

    @Test func orbitArcsAboveTheStraightLine() {
        // The window keeps high and swings out before dropping into the corner.
        let arc = Easing.orbit(Self.slot, Self.rightCorner, 0.5)
        let line = Easing.interpolate(Self.slot, Self.rightCorner, 0.5)
        #expect(arc.minY < line.minY)
        #expect(arc.minX > line.minX)
    }

    @Test func orbitNeverRisesAboveTheWindowsSlot() {
        // Windows off the screen's middle, with a gap, parking to either side.
        let slots = [Rect(x: 728, y: 33, width: 704, height: 859), Rect(x: 8, y: 33, width: 704, height: 425)]
        for slot in slots {
            for corner in [Rect(x: 1439, y: 899, width: 704, height: 859), Rect(x: -703, y: 899, width: 704, height: 425)] {
                var previous = slot.minY
                for step in 0...20 {
                    let y = Easing.orbit(slot, corner, Double(step) / 20).minY
                    #expect(y >= previous - 1e-9, "\(slot) -> \(corner) at \(step)")
                    previous = y
                }
            }
        }
    }

    @Test func orbitLeavesTheSlotSloping() {
        // Neither level like a quarter ellipse nor along the straight line.
        let step = Easing.orbit(Self.slot, Self.rightCorner, 0.01)
        let line = Easing.interpolate(Self.slot, Self.rightCorner, 0.01)
        #expect(step.minY > Self.slot.minY)
        #expect(step.minY < line.minY)
    }

    @Test func orbitNeverSwingsPastTheCorner() {
        for corner in [Self.rightCorner, Self.leftCorner] {
            let low = min(Self.slot.midX, corner.midX), high = max(Self.slot.midX, corner.midX)
            for step in 0...20 {
                let x = Easing.orbit(Self.slot, corner, Double(step) / 20).midX
                #expect(x >= low - 1e-9 && x <= high + 1e-9, "\(step)")
            }
        }
    }

    @Test func orbitBackRetracesTheWayOut() {
        for corner in [Self.rightCorner, Self.leftCorner] {
            for step in 0...10 {
                let p = Double(step) / 10
                #expect(Self.close(Easing.orbit(corner, Self.slot, p), Easing.orbit(Self.slot, corner, 1 - p)), "\(p)")
            }
        }
    }

    @Test func orbitBetweenLevelEndpointsIsStraight() {
        let a = Rect(x: 0, y: 100, width: 100, height: 100)
        let b = Rect(x: 500, y: 100, width: 100, height: 100)
        #expect(Easing.orbit(a, b, 0.5) == Easing.interpolate(a, b, 0.5))
    }
}
