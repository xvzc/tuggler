public struct CoreConfig: Equatable, Sendable {
    public var layout: LayoutSettings
    public var rules: RuleSet

    public init(layout: LayoutSettings, rules: RuleSet) {
        self.layout = layout
        self.rules = rules
    }
}

public struct HiddenWindowRecord: Equatable, Sendable, Codable {
    public var windowID: WindowID
    public var pid: ProcessID
    public var bundleID: String?
    public var parkedOrigin: Point
    public var restoreFrame: Rect

    public init(windowID: WindowID, pid: ProcessID, bundleID: String?, parkedOrigin: Point, restoreFrame: Rect) {
        self.windowID = windowID
        self.pid = pid
        self.bundleID = bundleID
        self.parkedOrigin = parkedOrigin
        self.restoreFrame = restoreFrame
    }
}

public enum LogLevel: Sendable { case debug, info, warning, error }

public enum Effect: Equatable, Sendable {
    case setFrame(WindowID, Rect)
    case setPosition(WindowID, Point)  // park
    case focus(WindowID)
    case preselPreview(Rect?)
    case exec(String)
    case persistHidden([HiddenWindowRecord])
    case reloadConfig
    case log(level: LogLevel, String)
}

public struct WMCore: Sendable {
    public private(set) var state: WMState

    public init(config: CoreConfig, monitors: [Monitor]) { fatalError("unimplemented") }

    public mutating func handle(_ event: WindowEvent) -> [Effect] { fatalError("unimplemented") }

    public mutating func perform(_ command: Command) -> [Effect] { fatalError("unimplemented") }

    /// Relayout with new settings.
    public mutating func apply(config: CoreConfig) -> [Effect] { fatalError("unimplemented") }

    /// Unpark all (quit/pause).
    public func restoreAllEffects() -> [Effect] { fatalError("unimplemented") }

    public mutating func recover(from records: [HiddenWindowRecord], current: [WindowInfo]) -> [Effect] {
        fatalError("unimplemented")
    }
}
