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
            loaded.core.border
                == BorderSettings(
                    enabled: true,
                    style: BorderStyle(
                        width: 4, color: .rgba(RGBAColor(red: 0xa6 / 255, green: 0xe3 / 255, blue: 0xa1 / 255)),
                        radius: 10)))
        #expect(
            loaded.core.rules.outcome(bundleID: "com.tinyspeck.slackmacgap", title: "x")?.workspace
                == WorkspaceIndex(9))
        #expect(loaded.workspaceNames.count == 10)
        #expect(loaded.workspaceNames[try #require(WorkspaceIndex(9))] == "chat")
        #expect(loaded.workspaceNames[try #require(WorkspaceIndex(10))] == "X")
    }

    @Test func exampleFileCommentedRuleBorderLoads() throws {
        let contents = try exampleConfigContents()
        #expect(contents.contains("# border = {"))
        let loaded = try config(contents.replacingOccurrences(of: "# border = {", with: "border = {"))
        #expect(loaded.core.rules.rules.contains { $0.border != nil })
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
        #expect(errors("border = 3").map(\.path) == ["border"])
        #expect(errors("layout = 3").map(\.path) == ["layout"])
        #expect(errors("keys = 3").map(\.path) == ["keys"])
        #expect(errors("rule = 3").map(\.path) == ["rule"])
        #expect(errors("workspaces = 3").map(\.path) == ["workspaces"])
    }

    // MARK: - Border

    @Test func borderDefaultsWhenAbsent() throws {
        #expect(try config("").core.border == .defaults)
        #expect(BorderSettings.defaults == BorderSettings(enabled: false, style: BorderStyle(width: 4, color: .accent, radius: 10)))
    }

    @Test func borderValuesAreRead() throws {
        let loaded = try config(
            """
            [border]
            enabled = true
            width = 2.5
            active_color = "#FF8000"
            radius = 0
            """)
        #expect(
            loaded.core.border
                == BorderSettings(
                    enabled: true,
                    style: BorderStyle(width: 2.5, color: .rgba(RGBAColor(red: 1, green: 0x80 / 255, blue: 0)), radius: 0)))
    }

    @Test func borderKeysAreEachOptional() throws {
        let base = BorderSettings.defaults
        #expect(try config("[border]\nenabled = true").core.border.enabled == true)
        #expect(try config("[border]\nwidth = 6").core.border.style.width == 6)
        #expect(try config("[border]\nradius = 12.5").core.border.style.radius == 12.5)
        #expect(try config("[border]\nwidth = 6").core.border.style.color == base.style.color)
        #expect(try config("[border]").core.border == base)
    }

    @Test func borderColorForms() throws {
        func color(_ value: String) throws -> BorderColor {
            try config("[border]\nactive_color = \"\(value)\"").core.border.style.color
        }
        #expect(try color("accent") == .accent)
        #expect(try color("Accent") == .accent)
        #expect(try color("#00ff00") == .rgba(RGBAColor(red: 0, green: 1, blue: 0)))
        #expect(try color("#00FF00") == .rgba(RGBAColor(red: 0, green: 1, blue: 0)))
        #expect(try color("#ff000080") == .rgba(RGBAColor(red: 1, green: 0, blue: 0, alpha: 0x80 / 255)))
    }

    @Test func borderErrorsHaveCorrectPaths() {
        let result = errors(
            """
            [border]
            enabled = 1
            width = 0
            active_color = "red"
            radius = -1
            extra = true
            """)
        #expect(
            result.map(\.path) == [
                "border.extra", "border.enabled", "border.width", "border.active_color", "border.radius",
            ])
        #expect(errors("[border]\nwidth = -2").map(\.message) == ["must be > 0, got -2.0"])
        #expect(errors("[border]\nwidth = \"wide\"").map(\.path) == ["border.width"])
        #expect(errors("[border]\nactive_color = 3").map(\.path) == ["border.active_color"])
    }

    @Test func invalidHexColorsAreRejected() {
        for value in ["#fff", "#12345", "#1234567", "#gggggg", "00ff00", "#+0ff00", "#00ff00ff00", ""] {
            #expect(errors("[border]\nactive_color = \"\(value)\"").map(\.path) == ["border.active_color"])
        }
    }

    @Test func ruleBorderOverrideIsRead() throws {
        let loaded = try config(
            """
            [[rule]]
            app_id = "a"
            border = { enabled = false }

            [[rule]]
            app_id = "b"
            float = true
            border.width = 2
            border.active_color = "accent"
            border.radius = 3
            """)
        let rules = loaded.core.rules.rules
        #expect(rules.map(\.border) == [
            BorderOverride(enabled: false), BorderOverride(width: 2, color: .accent, radius: 3),
        ])
        #expect(rules[0].float == nil && rules[0].workspace == nil && !rules[0].ignore)
        #expect(rules[1].float == true)
    }

    @Test func ruleBorderValidation() {
        let result = errors(
            """
            [[rule]]
            app_id = "a"
            border = {}

            [[rule]]
            app_id = "a"
            border = { width = 0, nope = 1 }

            [[rule]]
            app_id = "a"
            ignore = true
            border = { enabled = false }

            [[rule]]
            app_id = "a"
            border = 3

            [[rule]]
            app_id = "a"
            border = { active_color = "blue" }
            """)
        #expect(
            result.map(\.path) == [
                "rule[0].border", "rule[1].border.nope", "rule[1].border.width", "rule[2]", "rule[3].border",
                "rule[4].border.active_color",
            ])
        #expect(result[3].message == "ignore cannot be combined with float, workspace or border")
    }

    // MARK: - Workspaces

    private func ws(_ value: Int) throws -> WorkspaceIndex { try #require(WorkspaceIndex(value)) }

    @Test func workspacesDefaultWhenAbsent() throws {
        let loaded = try config("")
        #expect(loaded.workspaceNames.count == 10)
        #expect(loaded.workspaceNames[try ws(1)] == "1")
        #expect(loaded.workspaceNames[try ws(10)] == "10")
        #expect(loaded.workspaceNames == TileConfig.defaultWorkspaceNames)
        #expect(loaded.core.definedWorkspaces == Set(WorkspaceIndex.all))
    }

    @Test func workspaceNamesAreRead() throws {
        let loaded = try config(
            """
            [workspaces]
            1 = "I"
            2 = "  II  "
            9 = "chat"
            10 = "X"
            """)
        #expect(
            loaded.workspaceNames == [try ws(1): "I", try ws(2): "II", try ws(9): "chat", try ws(10): "X"])
    }

    @Test func workspaceKeysMustBeNumbersFrom1To10() {
        let result = errors(
            """
            [workspaces]
            0 = "zero"
            1 = "one"
            11 = "eleven"
            01 = "padded"
            main = "main"
            """)
        #expect(result.map(\.path) == ["workspaces.0", "workspaces.01", "workspaces.11", "workspaces.main"])
        #expect(result.allSatisfy { $0.message == "expected a workspace number between 1 and 10" })
    }

    @Test func workspaceNameValidation() {
        let result = errors(
            """
            [workspaces]
            1 = ""
            2 = "   "
            3 = 3
            4 = "abcdefghijklmnopq"
            5 = "abcdefghijklmnop"
            """)
        #expect(result.map(\.path) == ["workspaces.1", "workspaces.2", "workspaces.3", "workspaces.4"])
        #expect(result.map(\.message) == [
            "must not be empty", "must not be empty", "expected a string",
            "must be at most 16 characters, got 17",
        ])
    }

    @Test func emptyWorkspacesTableIsAnError() {
        let result = errors(
            """
            [workspaces]

            [keys]
            "alt-1" = "workspace 1"
            """)
        #expect(result.map(\.path) == ["workspaces"])
    }

    @Test func keyBindingsToUndefinedWorkspacesAreErrors() {
        let result = errors(
            """
            [workspaces]
            1 = "I"

            [keys]
            "alt-1" = "workspace 1"
            "alt-2" = "workspace 2"
            "alt-cmd-1" = "movetoworkspace 1"
            "alt-cmd-3" = "movetoworkspace 3"
            "alt-shift-4" = "movetoworkspace 4 focus"
            """)
        #expect(result.map(\.path) == ["keys.alt-2", "keys.alt-cmd-3", "keys.alt-shift-4"])
        #expect(result.map(\.message) == [
            "workspace 2 is not defined in [workspaces]", "workspace 3 is not defined in [workspaces]",
            "workspace 4 is not defined in [workspaces]",
        ])
    }

    @Test func rulesToUndefinedWorkspacesAreErrors() {
        let result = errors(
            """
            [workspaces]
            1 = "I"

            [[rule]]
            app_id = "a"
            workspace = 1

            [[rule]]
            app_id = "b"
            workspace = 5
            """)
        #expect(result.map(\.path) == ["rule[1].workspace"])
        #expect(result.first?.message == "workspace 5 is not defined in [workspaces]")
    }

    @Test func referencesToWorkspacesWithInvalidNamesAreNotReportedTwice() {
        let result = errors(
            """
            [workspaces]
            1 = ""

            [keys]
            "alt-1" = "workspace 1"
            """)
        #expect(result.map(\.path) == ["workspaces.1"])
    }

    @Test func configReferencingOnlyDefinedWorkspacesLoads() throws {
        let loaded = try config(
            """
            [workspaces]
            2 = "web"
            9 = "chat"

            [keys]
            "alt-2" = "workspace 2"
            "alt-cmd-9" = "movetoworkspace 9 focus"

            [[rule]]
            app_id = "com.tinyspeck.slackmacgap"
            workspace = 9
            """)
        #expect(loaded.workspaceNames == [try ws(2): "web", try ws(9): "chat"])
        #expect(loaded.core.definedWorkspaces == [try ws(2), try ws(9)])
        #expect(loaded.keymap.bindings[try combo("alt-2")] == .workspace(try ws(2)))
        #expect(loaded.keymap.bindings[try combo("alt-cmd-9")] == .sendToWorkspace(try ws(9), follow: true))
        #expect(loaded.core.rules.rules.first?.workspace == (try ws(9)))
    }
}
