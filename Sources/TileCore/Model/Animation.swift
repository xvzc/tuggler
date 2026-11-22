import Foundation

/// How tile animates the window moves it makes for a command (currently `swap`).
public struct AnimationSettings: Equatable, Sendable {
    public var enabled: Bool
    /// Seconds from start to arrival.
    public var duration: Double

    public init(enabled: Bool, duration: Double) {
        self.enabled = enabled
        self.duration = duration
    }

    public static let defaults = AnimationSettings(enabled: false, duration: 0.25)
}

public enum Easing {
    /// Exponential ease-out: about 90% of the distance in the first third of the time, then a slow approach.
    /// 0 at 0 and exactly 1 at 1.
    public static func expoOut(_ t: Double) -> Double {
        if t <= 0 { return 0 }
        if t >= 1 { return 1 }
        return (1 - exp2(-10 * t)) / (1 - exp2(-10))
    }

    /// The rect `progress` of the way from `from` to `to`.
    public static func interpolate(_ from: Rect, _ to: Rect, _ progress: Double) -> Rect {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * progress }
        return Rect(
            x: mix(from.minX, to.minX), y: mix(from.minY, to.minY), width: mix(from.width, to.width),
            height: mix(from.height, to.height))
    }
}
