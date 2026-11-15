import Testing
import TileCore

@testable import TileConfig

private func errors(_ toml: String) -> [ConfigError] {
    switch ConfigLoader.load(contents: toml) {
    case .success: return []
    case .failure(let list): return list.errors
    }
}

private func config(_ toml: String) throws -> TileConfig {
    switch ConfigLoader.load(contents: toml) {
    case .success(let config): return config
    case .failure(let list): throw list
    }
}

private func combo(_ s: String) throws -> KeyCombo { try KeyComboParser.parse(s) }

@Suite struct ConfigLoaderTests {
    @Test func exampleFileLoads() throws {
        let loaded = try config(try exampleConfigContents())

        #expect(loaded.core.layout == ConfigReader.defaultLayout)
        #expect(loaded.keymap.bindings.count == 48)
        #expect(loaded.keymap.bindings[try combo("alt-h")] == .focus(.west))
        #expect(loaded.keymap.bindings[try combo("alt-return")] == .exec("open -na Terminal"))
        #expect(loaded.core.rules.rules.count == 5)
        #expect(
            loaded.core.rules.outcome(bundleID: "com.tinyspeck.slackmacgap", title: "x")?.workspace
                == WorkspaceIndex(9))
    }

    @Test func emptyFileGivesDefaults() throws {
        #expect(try config("") == ConfigLoader.defaults)
        #expect(ConfigLoader.defaults.keymap.bindings.isEmpty)
    }

    @Test func defaultPathIsExpanded() {
        #expect(ConfigLoader.defaultPath.hasSuffix("/.config/tile/tile.toml"))
        #expect(!ConfigLoader.defaultPath.hasPrefix("~"))
    }

    @Test func layoutValuesAreRead() throws {
        let loaded = try config(
            """
            [layout]
            split_scheme = "spiral"
            split_ratio = 0.3
            window_gap = 4.5
            [layout.padding]
            top = 1
            right = 2
            """)
        let layout = loaded.core.layout
        #expect(layout.scheme == .spiral)
        #expect(layout.splitRatio == 0.3)
        #expect(layout.windowGap == 4.5)
        #expect(layout.padding == Insets(top: 1, bottom: 8, left: 8, right: 2))
    }

    @Test func layoutErrorsHaveCorrectPaths() {
        let result = errors(
            """
            [layout]
            split_scheme = "grid"
            split_ratio = 0.95
            window_gap = -1
            [layout.padding]
            top = -2
            left = "wide"
            """)
        #expect(
            result.map(\.path) == [
                "layout.split_scheme", "layout.split_ratio", "layout.window_gap",
                "layout.padding.top", "layout.padding.left",
            ])
    }

    @Test func nonFiniteNumbersAreRejected() {
        #expect(errors("[layout]\nwindow_gap = inf").map(\.path) == ["layout.window_gap"])
        #expect(errors("[layout]\nsplit_ratio = nan").map(\.path) == ["layout.split_ratio"])
    }

    @Test func unknownKeysAreRejected() {
        let result = errors(
            """
            bogus = 1
            [layout]
            gap = 3
            [layout.padding]
            middle = 1
            [keys]
            [[rule]]
            app_id = "a"
            float = true
            nope = 1
            """)
        #expect(
            result.map(\.path).sorted() == ["bogus", "layout.gap", "layout.padding.middle", "rule[0].nope"])
    }

    @Test func invalidKeyComboAndCommandHavePaths() {
        let result = errors(
            """
            [keys]
            "alt-nonsense" = "movefocus west"
            "alt-h" = "movefocus sideways"
            "alt-j" = 5
            """)
        #expect(result.map(\.path) == ["keys.alt-h", "keys.alt-j", "keys.alt-nonsense"])
    }

    @Test func duplicateKeyCombosAreRejectedRegardlessOfModifierOrder() {
        let result = errors(
            """
            [keys]
            "alt-shift-h" = "movefocus west"
            "shift-alt-h" = "movefocus east"
            """)
        #expect(result.count == 1)
        #expect(result.first?.path == "keys.shift-alt-h")
        #expect(result.first?.message.contains("alt-shift-h") == true)
    }

    @Test func ruleValidation() {
        let result = errors(
            """
            [[rule]]
            float = true

            [[rule]]
            app_id = "a"

            [[rule]]
            app_id = "a"
            ignore = true
            float = true

            [[rule]]
            title = "(unclosed"
            float = true

            [[rule]]
            app_id = "a"
            workspace = 11

            [[rule]]
            app_id = 3
            float = true
            """)
        #expect(
            result.map(\.path) == [
                "rule[0]", "rule[1]", "rule[2]", "rule[3].title", "rule[4].workspace", "rule[5].app_id",
            ])
    }

    @Test func multipleErrorsAreCollectedAcrossSections() {
        let result = errors(
            """
            [layout]
            split_ratio = 2
            [keys]
            "alt-h" = "bad"
            [[rule]]
            float = true
            """)
        #expect(result.map(\.path) == ["layout.split_ratio", "keys.alt-h", "rule[0]"])
    }

    @Test func syntaxErrorIsReportedWithLineNumber() {
        let result = errors("[layout\nsplit_ratio = 0.5")
        #expect(result.count == 1)
        #expect(result.first?.path == "toml")
        #expect(result.first?.message.contains("Line 1") == true)
    }

    @Test func wrongSectionTypesAreErrors() {
        #expect(errors("layout = 3").map(\.path) == ["layout"])
        #expect(errors("keys = 3").map(\.path) == ["keys"])
        #expect(errors("rule = 3").map(\.path) == ["rule"])
    }
}
