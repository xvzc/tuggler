import Foundation

public struct TitlePattern: @unchecked Sendable, Equatable {  // NSRegularExpression is immutable
    public let source: String
    private let regex: NSRegularExpression

    /// ICU syntax, unanchored search.
    public init(_ source: String) throws {
        self.source = source
        self.regex = try NSRegularExpression(pattern: source)
    }

    public func matches(_ title: String) -> Bool { fatalError("unimplemented") }

    public static func == (lhs: TitlePattern, rhs: TitlePattern) -> Bool {
        lhs.source == rhs.source
    }
}

public struct Rule: Equatable, Sendable {
    public var appID: String?
    public var title: TitlePattern?
    public var float: Bool?
    public var ignore: Bool
    public var workspace: WorkspaceIndex?

    public init(
        appID: String?, title: TitlePattern?, float: Bool?, ignore: Bool, workspace: WorkspaceIndex?
    ) {
        self.appID = appID
        self.title = title
        self.float = float
        self.ignore = ignore
        self.workspace = workspace
    }
}

public struct RuleOutcome: Equatable, Sendable {
    public var float: Bool?
    public var ignore: Bool
    public var workspace: WorkspaceIndex?

    public init(float: Bool?, ignore: Bool, workspace: WorkspaceIndex?) {
        self.float = float
        self.ignore = ignore
        self.workspace = workspace
    }
}

public struct RuleSet: Equatable, Sendable {
    public var rules: [Rule]

    public init(rules: [Rule]) {
        self.rules = rules
    }

    /// First match wins.
    public func outcome(bundleID: String?, title: String) -> RuleOutcome? {
        fatalError("unimplemented")
    }
}
