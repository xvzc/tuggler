import Foundation

/// How tuggler animates the window moves it makes for a command (currently `swap`).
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

/// The route an animated move takes.
public enum AnimationPath: Equatable, Sendable {
    case straight
    /// A rounded arc, as if the workspaces sat on the rim of a wheel: a window parks by turning down into
    /// its corner and comes back along the same arc.
    case orbit
}

public enum Easing {
    /// Decay rate of `expoOut`: 7 covers about 80% of the distance in the first third of the time.
    public static let expoOutRate = 7.0

    /// Exponential ease-out: about 80% of the distance in the first third of the time, then a slow approach.
    /// 0 at 0 and exactly 1 at 1.
    public static func expoOut(_ t: Double) -> Double {
        if t <= 0 { return 0 }
        if t >= 1 { return 1 }
        return (1 - exp2(-expoOutRate * t)) / (1 - exp2(-expoOutRate))
    }

    /// The rect `progress` of the way from `from` to `to`.
    public static func interpolate(_ from: Rect, _ to: Rect, _ progress: Double) -> Rect {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * progress }
        return Rect(
            x: mix(from.minX, to.minX), y: mix(from.minY, to.minY), width: mix(from.width, to.width),
            height: mix(from.height, to.height))
    }

    /// How round `orbit` is: 0 is the straight line between the endpoints, 1 a quarter ellipse that leaves
    /// the higher endpoint level and enters the lower one straight down. In between, the arc starts already
    /// sloping down.
    public static let orbitRoundness = 0.7

    /// Like `interpolate`, but the middle of the window's top edge travels an arc between the endpoints: a
    /// blend of the straight line and a quarter ellipse (see `orbitRoundness`), like a point on a turning
    /// wheel. The move never rises above the higher endpoint nor swings past the lower one, and retracing it
    /// backwards follows the same arc. Falls back to a straight line when the endpoints are level.
    public static func orbit(_ from: Rect, _ to: Rect, _ progress: Double) -> Rect {
        let size = interpolate(from, to, progress).size
        // The middle of the top edge travels the arc, so a size change never lifts the window's top.
        let start = (x: from.midX, y: from.minY)
        let end = (x: to.midX, y: to.minY)
        let fromIsTop = start.y <= end.y
        let top = fromIsTop ? start : end
        let bottom = fromIsTop ? end : start
        guard bottom.y - top.y >= 1 else { return interpolate(from, to, progress) }
        let fromTop = fromIsTop ? progress : 1 - progress
        let angle = fromTop * Double.pi / 2
        let xShare = fromTop + (sin(angle) - fromTop) * orbitRoundness
        let yShare = fromTop + (1 - cos(angle) - fromTop) * orbitRoundness
        let x = top.x + (bottom.x - top.x) * xShare
        let y = top.y + (bottom.y - top.y) * yShare
        return Rect(x: x - size.width / 2, y: y, width: size.width, height: size.height)
    }
}
