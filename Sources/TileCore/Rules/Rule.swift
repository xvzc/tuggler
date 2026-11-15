import Foundation

public struct TitlePattern: @unchecked Sendable, Equatable {  // NSRegularExpression is immutable
    public let source: String
    private let regex: NSRegularExpression

    /// ICU syntax, unanchored search.
    public init(_ source: String) throws {
        self.source = source
        self.regex = try NSRegularExpression(pattern: source)
    }

    public func matches(_ title: String) -> Bool {
        let range = NSRange(title.startIndex..., in: title)
        return regex.firstMatch(in: title, range: range) != nil
    }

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

    /// Every matcher the rule specifies must match; `app_id` is an exact bundle id comparison.
    fileprivate func matches(bundleID: String?, title windowTitle: String) -> Bool {
        if let appID, appID != bundleID { return false }
        if let title, !title.matches(windowTitle) { return false }
        return true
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
        for rule in rules where rule.matches(bundleID: bundleID, title: title) {
            return RuleOutcome(float: rule.float, ignore: rule.ignore, workspace: rule.workspace)
        }
        return nil
    }
}
