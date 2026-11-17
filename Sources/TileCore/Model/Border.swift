/// A colour with sRGB components and alpha, each in 0...1.
public struct RGBAColor: Equatable, Sendable {
    public var red, green, blue, alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
}

public enum BorderColor: Equatable, Sendable {
    /// The system accent colour, resolved when the border is drawn so it follows the user's setting.
    case accent
    case rgba(RGBAColor)
}

/// How the focused window's border is drawn: a ring `width` points wide around the outside of the window
/// frame, whose inner edge follows the window's corner `radius`.
public struct BorderStyle: Equatable, Sendable {
    public var width: Double
    public var color: BorderColor
    public var radius: Double

    public init(width: Double, color: BorderColor, radius: Double) {
        self.width = width
        self.color = color
        self.radius = radius
    }
}

/// A rule's changes to the `[border]` settings; nil fields keep the base value.
public struct BorderOverride: Equatable, Sendable {
    public var enabled: Bool?
    public var width: Double?
    public var color: BorderColor?
    public var radius: Double?

    public init(enabled: Bool? = nil, width: Double? = nil, color: BorderColor? = nil, radius: Double? = nil) {
        self.enabled = enabled
        self.width = width
        self.color = color
        self.radius = radius
    }
}

public struct BorderSettings: Equatable, Sendable {
    public static let defaults = BorderSettings(
        enabled: false, style: BorderStyle(width: 4, color: .accent, radius: 10))

    public var enabled: Bool
    public var style: BorderStyle

    public init(enabled: Bool, style: BorderStyle) {
        self.enabled = enabled
        self.style = style
    }

    /// These settings with the override's fields laid over them.
    public func applying(_ override: BorderOverride) -> BorderSettings {
        BorderSettings(
            enabled: override.enabled ?? enabled,
            style: BorderStyle(
                width: override.width ?? style.width, color: override.color ?? style.color,
                radius: override.radius ?? style.radius))
    }
}

/// The border to show: around `window`, whose displayed frame is `frame` (top-left global coordinates).
public struct BorderTarget: Equatable, Sendable {
    public var window: WindowID
    public var frame: Rect
    public var style: BorderStyle

    public init(window: WindowID, frame: Rect, style: BorderStyle) {
        self.window = window
        self.frame = frame
        self.style = style
    }
}
