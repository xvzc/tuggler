import Testing
@testable import TileCore

@Suite struct EasingTests {
    @Test func expoOutStartsAndEndsExactly() {
        #expect(Easing.expoOut(0) == 0)
        #expect(Easing.expoOut(1) == 1)
        #expect(Easing.expoOut(-1) == 0)
        #expect(Easing.expoOut(2) == 1)
    }

    @Test func expoOutCoversMostOfTheDistanceEarly() {
        #expect(Easing.expoOut(1.0 / 3) > 0.89)
        #expect(Easing.expoOut(0.1) > 0.5)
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
}
