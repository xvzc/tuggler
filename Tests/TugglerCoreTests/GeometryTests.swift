import Testing
@testable import TugglerCore

@Test func rectEdgesAndInset() {
    let rect = Rect(x: 10, y: 20, width: 100, height: 50)
    #expect(rect.maxX == 110 && rect.maxY == 70 && rect.midX == 60 && rect.midY == 45)
    let inset = rect.inset(by: Insets(top: 1, bottom: 2, left: 3, right: 4))
    #expect(inset == Rect(x: 13, y: 21, width: 93, height: 47))
}

@Test func rectApproximateEquality() {
    let a = Rect(x: 0, y: 0, width: 100, height: 100)
    let b = Rect(x: 1.5, y: -1.5, width: 101, height: 99)
    #expect(a.isApproximatelyEqual(to: b, tolerance: 2))
    #expect(!a.isApproximatelyEqual(to: b, tolerance: 1))
}

@Test func unitRectRoundTrip() {
    let container = Rect(x: -1440, y: 100, width: 1440, height: 900)
    let rect = Rect(x: -1000, y: 300, width: 400, height: 250)
    let unit = UnitRect(rect, in: container)
    #expect(unit.denormalized(in: container).isApproximatelyEqual(to: rect, tolerance: 1e-9))
    // Same fractions scale onto a different container.
    let other = Rect(x: 0, y: 0, width: 2880, height: 1800)
    let scaled = unit.denormalized(in: other)
    #expect(abs(scaled.width - 800) < 1e-9 && abs(scaled.height - 500) < 1e-9)
}

@Test func screenGeometryFlipsYAndRoundTrips() {
    let primaryHeight = 900.0
    let cg = Rect(x: 100, y: 50, width: 300, height: 200)
    let appKit = ScreenGeometry.toAppKit(cg, primaryHeight: primaryHeight)
    #expect(appKit == Rect(x: 100, y: 650, width: 300, height: 200))
    #expect(ScreenGeometry.fromAppKit(appKit, primaryHeight: primaryHeight) == cg)
}
