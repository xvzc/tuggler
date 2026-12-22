import Testing
import TugglerCore

@testable import TugglerConfig

private func errors(_ toml: String) -> [ConfigError] {
    switch ConfigLoader.load(contents: toml) {
    case .success: return []
    case .failure(let list): return list.errors
    }
}

private func config(_ toml: String) throws -> TugglerConfig {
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
        #expect(loaded.keymap.bindings.count == 50)
        #expect(
            loaded.keymap.bindings[try combo("alt-shift-f")]?.command
                == .toggleFloat(size: Size(width: 0.6, height: 0.7)))
        #expect(loaded.keymap.bindings[try combo("alt-h")]?.command == .focus(.west))
        #expect(loaded.keymap.bindings[try combo("alt-return")]?.command == .exec("open -na Terminal"))
        #expect(
            loaded.keymap.bindings[try combo("escape")]
                == KeyBinding(command: .selectInputSource("com.apple.keylayout.ABC"), passthrough: true))
        #expect(loaded.core.rules.rules.count == 6)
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
        #expect(ConfigLoader.defaultPath.hasSuffix("/.config/tuggler/tuggler.toml"))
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
            "alt-nonsense" = { command = "window-focus west" }
            "alt-h" = { command = "window-focus sideways" }
            "alt-j" = 5
            """)
        #expect(result.map(\.path) == ["keys.alt-h.command", "keys.alt-j", "keys.alt-nonsense"])
    }

    @Test func bindingsArePassedThroughOnlyWhenAsked() throws {
        let loaded = try config(
            """
            [keys]
            "alt-h" = { command = "window-focus west" }
            "ctrl-space" = { command = "input-source-select com.apple.keylayout.ABC", passthrough = true }
            """)
        #expect(loaded.keymap.bindings[try combo("alt-h")] == KeyBinding(command: .focus(.west)))
        #expect(
            loaded.keymap.bindings[try combo("ctrl-space")]
                == KeyBinding(command: .selectInputSource("com.apple.keylayout.ABC"), passthrough: true))
    }

    @Test func bindingTablesAreValidated() {
        let result = errors(
            """
            [keys]
            "alt-a" = "window-focus west"
            "alt-b" = { passthrough = true }
            "alt-c" = { command = "layout-balance", passthrough = "yes" }
            "alt-d" = { command = "layout-balance", consume = true }
            """)
        #expect(result.map(\.path) == ["keys.alt-a", "keys.alt-b.command", "keys.alt-c.passthrough", "keys.alt-d.consume"])
        #expect(result.first?.message == "expected a table: { command = \"window-focus west\" }")
    }

    @Test func duplicateKeyCombosAreRejectedRegardlessOfModifierOrder() {
        let result = errors(
            """
            [keys]
            "alt-shift-h" = { command = "window-focus west" }
            "shift-alt-h" = { command = "window-focus east" }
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
            "alt-h" = { command = "bad" }
            [[rule]]
            float = true
            """)
        #expect(result.map(\.path) == ["layout.split_ratio", "keys.alt-h.command", "rule[0]"])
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
    }

    // MARK: - Animation

    @Test func animationDefaultsWhenAbsent() throws {
        #expect(try config("").animation == .defaults)
        #expect(AnimationSettings.defaults == AnimationSettings(enabled: false, duration: 0.25))
    }

    @Test func animationValuesAreRead() throws {
        let loaded = try config(
            """
            [animation]
            enabled = true
            duration = 180
            """)
        #expect(loaded.animation == AnimationSettings(enabled: true, duration: 0.18))
    }

    @Test func animationRejectsBadValues() {
        #expect(errors("[animation]\nduration = 0").map(\.path) == ["animation.duration"])
        #expect(errors("[animation]\nduration = 1500").map(\.path) == ["animation.duration"])
        #expect(errors("[animation]\nspeed = 1").map(\.path) == ["animation.speed"])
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
        #expect(loaded.workspaceNames == TugglerConfig.defaultWorkspaceNames)
        #expect(loaded.core.definedWorkspaces == Set(WorkspaceIndex.all))
    }

    @Test func workspaceNamesAreRead() throws {
        let loaded = try config(#"workspaces = ["I", "  II  ", "chat"]"#)
        #expect(loaded.workspaceNames == [try ws(1): "I", try ws(2): "II", try ws(3): "chat"])
        #expect(loaded.core.definedWorkspaces == [try ws(1), try ws(2), try ws(3)])
    }

    @Test func workspacesMustBeAnArray() {
        let result = errors(
            """
            [workspaces]
            1 = "I"
            """)
        #expect(result.map(\.path) == ["workspaces"])
        #expect(result.first?.message.contains("array of names") == true)
    }

    @Test func workspacesBelowATableGetAHint() {
        let result = errors(
            """
            [border]
            workspaces = ["I"]
            """)
        #expect(result.map(\.path) == ["border.workspaces"])
        #expect(result.first?.message.contains("before the first [table]") == true)
    }

    @Test func atMostTenWorkspaces() {
        let names = (1...11).map { "\"\($0)\"" }.joined(separator: ", ")
        #expect(errors("workspaces = [\(names)]").map(\.path) == ["workspaces"])
    }

    @Test func workspaceNameValidation() {
        let result = errors(#"workspaces = ["", "   ", 3, "abcdefghijklmnopq", "abcdefghijklmnop"]"#)
        #expect(result.map(\.path) == ["workspaces[0]", "workspaces[1]", "workspaces[2]", "workspaces[3]"])
        #expect(result.map(\.message) == [
            "must not be empty", "must not be empty", "expected a string",
            "must be at most 16 characters, got 17",
        ])
    }

    @Test func emptyWorkspacesIsAnError() {
        let result = errors(
            """
            workspaces = []

            [keys]
            "alt-1" = { command = "workspace-go-to 1" }
            """)
        #expect(result.map(\.path) == ["workspaces"])
    }

    @Test func keyBindingsToUndefinedWorkspacesAreErrors() {
        let result = errors(
            """
            workspaces = ["I"]

            [keys]
            "alt-1" = { command = "workspace-go-to 1" }
            "alt-2" = { command = "workspace-go-to 2" }
            "alt-cmd-1" = { command = "window-move-to-workspace 1" }
            "alt-cmd-3" = { command = "window-move-to-workspace 3" }
            "alt-shift-4" = { command = "window-move-to-workspace 4 follow" }
            """)
        #expect(result.map(\.path) == ["keys.alt-2", "keys.alt-cmd-3", "keys.alt-shift-4"])
        #expect(result.map(\.message) == [
            "workspace 2 is not defined: workspaces lists 1", "workspace 3 is not defined: workspaces lists 1",
            "workspace 4 is not defined: workspaces lists 1",
        ])
    }

    @Test func rulesToUndefinedWorkspacesAreErrors() {
        let result = errors(
            """
            workspaces = ["I"]

            [[rule]]
            app_id = "a"
            workspace = 1

            [[rule]]
            app_id = "b"
            workspace = 5
            """)
        #expect(result.map(\.path) == ["rule[1].workspace"])
        #expect(result.first?.message == "workspace 5 is not defined: workspaces lists 1")
    }

    @Test func referencesToWorkspacesWithInvalidNamesAreNotReportedTwice() {
        let result = errors(
            """
            workspaces = [""]

            [keys]
            "alt-1" = { command = "workspace-go-to 1" }
            """)
        #expect(result.map(\.path) == ["workspaces[0]"])
    }

    @Test func configReferencingOnlyDefinedWorkspacesLoads() throws {
        let loaded = try config(
            """
            workspaces = ["main", "web"]

            [keys]
            "alt-2" = { command = "workspace-go-to 2" }
            "alt-cmd-2" = { command = "window-move-to-workspace 2 follow" }

            [[rule]]
            app_id = "com.tinyspeck.slackmacgap"
            workspace = 2
            """)
        #expect(loaded.workspaceNames == [try ws(1): "main", try ws(2): "web"])
        #expect(loaded.keymap.bindings[try combo("alt-2")]?.command == .workspace(try ws(2)))
        #expect(loaded.keymap.bindings[try combo("alt-cmd-2")]?.command == .sendToWorkspace(try ws(2), follow: true))
        #expect(loaded.core.rules.rules.first?.workspace == (try ws(2)))
    }
}
