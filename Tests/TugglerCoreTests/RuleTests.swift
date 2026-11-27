import Testing

@testable import TugglerCore

@Suite struct RuleTests {
    @Test func titlePatternIsUnanchored() throws {
        let pattern = try TitlePattern("Copy")
        #expect(pattern.matches("Copy"))
        #expect(pattern.matches("Preparing to Copy files"))
        #expect(!pattern.matches("Paste"))
    }

    @Test func titlePatternHonorsAnchors() throws {
        let pattern = try TitlePattern("^(Copy|Move)")
        #expect(pattern.matches("Move 3 items"))
        #expect(!pattern.matches("Please Move"))
    }

    @Test func titlePatternHandlesEmptyAndUnicodeTitles() throws {
        #expect(try TitlePattern("^$").matches(""))
        #expect(try TitlePattern("日本").matches("設定 日本語"))
    }

    @Test func invalidRegexThrows() {
        #expect(throws: (any Error).self) { try TitlePattern("(unclosed") }
    }

    @Test func firstMatchingRuleWins() throws {
        let rules = RuleSet(rules: [
            Rule(appID: "com.a", title: nil, float: true, ignore: false, workspace: nil),
            Rule(appID: "com.a", title: nil, float: false, ignore: false, workspace: WorkspaceIndex(2)),
        ])
        #expect(
            rules.outcome(bundleID: "com.a", title: "t")
                == RuleOutcome(float: true, ignore: false, workspace: nil))
    }

    @Test func appIDIsExactMatch() {
        let rules = RuleSet(rules: [
            Rule(appID: "com.apple.finder", title: nil, float: true, ignore: false, workspace: nil)
        ])
        #expect(rules.outcome(bundleID: "com.apple.finder", title: "") != nil)
        #expect(rules.outcome(bundleID: "com.apple.finder.helper", title: "") == nil)
        #expect(rules.outcome(bundleID: "com.apple", title: "") == nil)
        #expect(rules.outcome(bundleID: nil, title: "") == nil)
    }

    @Test func bothMatchersMustMatch() throws {
        let rules = RuleSet(rules: [
            Rule(
                appID: "com.a", title: try TitlePattern("^Copy"), float: true, ignore: false,
                workspace: nil)
        ])
        #expect(rules.outcome(bundleID: "com.a", title: "Copy 1") != nil)
        #expect(rules.outcome(bundleID: "com.a", title: "Other") == nil)
        #expect(rules.outcome(bundleID: "com.b", title: "Copy 1") == nil)
    }

    @Test func titleOnlyRuleMatchesAnyApp() throws {
        let rules = RuleSet(rules: [
            Rule(appID: nil, title: try TitlePattern("Preferences"), float: true, ignore: false, workspace: nil)
        ])
        #expect(rules.outcome(bundleID: nil, title: "App Preferences") != nil)
        #expect(rules.outcome(bundleID: "x", title: "Other") == nil)
    }

    @Test func noRulesGiveNoOutcome() {
        #expect(RuleSet(rules: []).outcome(bundleID: "a", title: "b") == nil)
    }
}
