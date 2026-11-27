import Foundation
import TOMLDecoder
import TugglerCore

/// Validates a parsed TOML document into a `TugglerConfig`, collecting every error instead of stopping
/// at the first. Unknown keys are errors.
struct ConfigReader {
    static let defaultLayout = LayoutSettings(
        scheme: .longestSide, splitRatio: 0.5, windowGap: 8,
        padding: Insets(top: 8, bottom: 8, left: 8, right: 8)
    )

    /// Longest display name accepted for a workspace, in characters; the menu bar badge is as wide as the
    /// widest name.
    static let maxWorkspaceNameLength = 16

    private(set) var errors: [ConfigError] = []

    /// The workspaces key bindings and rules may reference; nil skips that check because `workspaces`
    /// itself is malformed and already reported.
    private var definedWorkspaces: Set<WorkspaceIndex>? = Set(WorkspaceIndex.all)

    mutating func readConfig(_ root: TOMLTable) -> TugglerConfig {
        rejectUnknownKeys(root, allowed: ["layout", "border", "animation", "workspaces", "keys", "rule"], path: "")
        let layout = readLayout(root)
        let border = readBorder(root)
        let animation = readAnimation(root)
        // Before keys and rules, which are checked against the defined workspaces.
        let workspaceNames = readWorkspaces(root)
        let keymap = readKeys(root)
        let rules = readRules(root)
        return TugglerConfig(
            core: CoreConfig(
                layout: layout, rules: RuleSet(rules: rules), border: border,
                definedWorkspaces: Set(workspaceNames.keys)),
            keymap: keymap, workspaceNames: workspaceNames, animation: animation)
    }

    // MARK: Layout

    private mutating func readLayout(_ root: TOMLTable) -> LayoutSettings {
        var layout = Self.defaultLayout
        guard let table = subtable(root, "layout", path: "layout") else { return layout }
        rejectUnknownKeys(
            table, allowed: ["split_scheme", "split_ratio", "window_gap", "padding"], path: "layout")

        if let name = string(table, "split_scheme", path: "layout.split_scheme") {
            if let scheme = SplitScheme(rawValue: name) {
                layout.scheme = scheme
            } else {
                fail("layout.split_scheme", "expected \"longest_side\" or \"spiral\", got \"\(name)\"")
            }
        }
        if let ratio = number(table, "split_ratio", path: "layout.split_ratio") {
            if (0.1...0.9).contains(ratio) {
                layout.splitRatio = ratio
            } else {
                fail("layout.split_ratio", "must be between 0.1 and 0.9, got \(ratio)")
            }
        }
        if let gap = nonNegativeNumber(table, "window_gap", path: "layout.window_gap") {
            layout.windowGap = gap
        }
        if let padding = subtable(table, "padding", path: "layout.padding") {
            rejectUnknownKeys(
                padding, allowed: ["top", "bottom", "left", "right"], path: "layout.padding")
            layout.padding.top =
                nonNegativeNumber(padding, "top", path: "layout.padding.top") ?? layout.padding.top
            layout.padding.bottom =
                nonNegativeNumber(padding, "bottom", path: "layout.padding.bottom") ?? layout.padding.bottom
            layout.padding.left =
                nonNegativeNumber(padding, "left", path: "layout.padding.left") ?? layout.padding.left
            layout.padding.right =
                nonNegativeNumber(padding, "right", path: "layout.padding.right") ?? layout.padding.right
        }
        return layout
    }

    // MARK: Border

    private static let borderKeys: Set<String> = ["enabled", "width", "active_color", "radius"]

    private mutating func readBorder(_ root: TOMLTable) -> BorderSettings {
        guard let table = subtable(root, "border", path: "border") else { return .defaults }
        return BorderSettings.defaults.applying(readBorderFields(table, path: "border"))
    }

    /// The `[border]` keys present in `table`; invalid values are reported and left out.
    private mutating func readBorderFields(_ table: TOMLTable, path: String) -> BorderOverride {
        rejectUnknownKeys(table, allowed: Self.borderKeys, path: path)
        var fields = BorderOverride()
        fields.enabled = bool(table, "enabled", path: "\(path).enabled")
        if let width = number(table, "width", path: "\(path).width") {
            if width > 0 {
                fields.width = width
            } else {
                fail("\(path).width", "must be > 0, got \(width)")
            }
        }
        if let name = string(table, "active_color", path: "\(path).active_color") {
            if let color = Self.borderColor(name) {
                fields.color = color
            } else {
                fail("\(path).active_color", "expected \"accent\", \"#rrggbb\" or \"#rrggbbaa\", got \"\(name)\"")
            }
        }
        fields.radius = nonNegativeNumber(table, "radius", path: "\(path).radius")
        return fields
    }

    /// `"accent"`, `"#rrggbb"` or `"#rrggbbaa"`, case-insensitive.
    private static func borderColor(_ name: String) -> BorderColor? {
        let lowered = name.lowercased()
        if lowered == "accent" { return .accent }
        let hex = lowered.dropFirst()
        guard lowered.hasPrefix("#"), hex.count == 6 || hex.count == 8,
            hex.allSatisfy(\.isHexDigit), let value = UInt32(hex, radix: 16)
        else { return nil }
        let rgba = hex.count == 6 ? value << 8 | 0xff : value
        func component(_ shift: UInt32) -> Double { Double(rgba >> shift & 0xff) / 255 }
        return .rgba(RGBAColor(red: component(24), green: component(16), blue: component(8), alpha: component(0)))
    }

    // MARK: Animation

    static let maxAnimationDuration = 1000.0

    /// `enabled` and `duration` in milliseconds (0 < duration <= 1000).
    private mutating func readAnimation(_ root: TOMLTable) -> AnimationSettings {
        var animation = AnimationSettings.defaults
        guard let table = subtable(root, "animation", path: "animation") else { return animation }
        rejectUnknownKeys(table, allowed: ["enabled", "duration"], path: "animation")
        animation.enabled = bool(table, "enabled", path: "animation.enabled") ?? animation.enabled
        if let duration = number(table, "duration", path: "animation.duration") {
            if duration > 0 && duration <= Self.maxAnimationDuration {
                animation.duration = duration / 1000
            } else {
                fail("animation.duration", "must be between 0 and \(Int(Self.maxAnimationDuration)) ms, got \(duration)")
            }
        }
        return animation
    }

    // MARK: Workspaces

    /// `workspaces = ["I", "II", ...]`: the display names of workspaces 1, 2, ... in order (trimmed, 1–16
    /// characters, at most 10). Without it every workspace is defined and named by its number.
    private mutating func readWorkspaces(_ root: TOMLTable) -> [WorkspaceIndex: String] {
        guard root.contains(key: "workspaces") else { return TugglerConfig.defaultWorkspaceNames }
        let array: TOMLArray
        do {
            array = try root.array(forKey: "workspaces")
        } catch {
            fail("workspaces", "expected an array of names, e.g. workspaces = [\"I\", \"II\"]")
            definedWorkspaces = nil
            return TugglerConfig.defaultWorkspaceNames
        }
        guard array.count > 0 else {
            fail("workspaces", "needs at least one workspace, e.g. workspaces = [\"main\"]")
            definedWorkspaces = nil
            return TugglerConfig.defaultWorkspaceNames
        }
        if array.count > WorkspaceIndex.all.count {
            fail("workspaces", "at most \(WorkspaceIndex.all.count) workspaces, got \(array.count)")
        }
        var names: [WorkspaceIndex: String] = [:]
        var defined: Set<WorkspaceIndex> = []
        for (position, index) in zip(0..<array.count, WorkspaceIndex.all) {
            let path = "workspaces[\(position)]"
            // Defined even when its name is invalid, so references to it are not reported as well.
            defined.insert(index)
            guard let value = try? array.string(atIndex: position) else {
                fail(path, "expected a string")
                continue
            }
            let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty {
                fail(path, "must not be empty")
            } else if name.count > Self.maxWorkspaceNameLength {
                fail(path, "must be at most \(Self.maxWorkspaceNameLength) characters, got \(name.count)")
            } else {
                names[index] = name
            }
        }
        definedWorkspaces = defined
        return names
    }

    /// Reports `index` at `path` unless it is a defined workspace.
    private mutating func requireDefined(_ index: WorkspaceIndex, path: String) {
        guard let definedWorkspaces, !definedWorkspaces.contains(index) else { return }
        fail(path, "workspace \(index.rawValue) is not defined: workspaces lists \(definedWorkspaces.count)")
    }

    // MARK: Keys

    private mutating func readKeys(_ root: TOMLTable) -> Keymap {
        var bindings: [KeyCombo: KeyBinding] = [:]
        var firstKeyForCombo: [KeyCombo: String] = [:]
        guard let table = subtable(root, "keys", path: "keys") else { return Keymap(bindings: [:]) }

        // Sorted so that the reported side of a duplicate pair does not depend on parser ordering.
        for key in table.keys.sorted() {
            let path = "keys.\(key)"
            let combo: KeyCombo
            do {
                combo = try KeyComboParser.parse(key)
            } catch {
                fail(path, "invalid key combo: \(error.message)")
                continue
            }
            if let value = try? table.string(forKey: key) {
                fail(path, "expected a table: { command = \"\(value)\" }")
                continue
            }
            guard let binding = subtable(table, key, path: path) else { continue }
            rejectUnknownKeys(binding, allowed: ["command", "passthrough"], path: path)
            guard binding.contains(key: "command") else {
                fail("\(path).command", "missing")
                continue
            }
            guard let value = string(binding, "command", path: "\(path).command") else { continue }
            let command: Command
            do {
                command = try CommandParser.parse(value)
            } catch {
                fail("\(path).command", "invalid command: \(error.message)")
                continue
            }
            let passthrough = bool(binding, "passthrough", path: "\(path).passthrough") ?? false
            switch command {
            case .workspace(let index), .sendToWorkspace(let index, _):
                requireDefined(index, path: path)
            default:
                break
            }
            if let first = firstKeyForCombo[combo] {
                fail(path, "duplicates the binding of \"\(first)\"")
                continue
            }
            firstKeyForCombo[combo] = key
            bindings[combo] = KeyBinding(command: command, passthrough: passthrough)
        }
        return Keymap(bindings: bindings)
    }

    // MARK: Rules

    private mutating func readRules(_ root: TOMLTable) -> [Rule] {
        guard root.contains(key: "rule") else { return [] }
        let array: TOMLArray
        do {
            array = try root.array(forKey: "rule")
        } catch {
            fail("rule", "expected an array of tables ([[rule]])")
            return []
        }
        var rules: [Rule] = []
        for index in 0..<array.count {
            let path = "rule[\(index)]"
            guard let table = try? array.table(atIndex: index) else {
                fail(path, "expected a table")
                continue
            }
            if let rule = readRule(table, path: path) { rules.append(rule) }
        }
        return rules
    }

    private mutating func readRule(_ table: TOMLTable, path: String) -> Rule? {
        let errorCountBefore = errors.count
        rejectUnknownKeys(
            table, allowed: ["app_id", "title", "float", "ignore", "workspace", "border"], path: path)

        let appID = string(table, "app_id", path: "\(path).app_id")
        var title: TitlePattern?
        if let source = string(table, "title", path: "\(path).title") {
            do {
                title = try TitlePattern(source)
            } catch {
                fail("\(path).title", "invalid regular expression: \(error.localizedDescription)")
            }
        }
        let float = bool(table, "float", path: "\(path).float")
        let ignore = bool(table, "ignore", path: "\(path).ignore") ?? false
        var workspace: WorkspaceIndex?
        if let value = integer(table, "workspace", path: "\(path).workspace") {
            if let index = Int(exactly: value).flatMap(WorkspaceIndex.init) {
                requireDefined(index, path: "\(path).workspace")
                workspace = index
            } else {
                fail("\(path).workspace", "must be between 1 and 10, got \(value)")
            }
        }
        var border: BorderOverride?
        if let borderTable = subtable(table, "border", path: "\(path).border") {
            border = readBorderFields(borderTable, path: "\(path).border")
            if borderTable.keys.isEmpty {
                fail("\(path).border", "needs at least one key (enabled, width, active_color or radius)")
            }
        }

        if !table.contains(key: "app_id") && !table.contains(key: "title") {
            fail(path, "needs at least one matcher (app_id or title)")
        }
        // Key presence, not decoded values: a malformed action is already reported above.
        let hasOtherAction =
            table.contains(key: "float") || table.contains(key: "workspace") || table.contains(key: "border")
        if ignore && hasOtherAction {
            fail(path, "ignore cannot be combined with float, workspace or border")
        } else if !ignore && !hasOtherAction {
            fail(path, "needs at least one action (float, ignore = true, workspace or border)")
        }
        guard errors.count == errorCountBefore else { return nil }
        return Rule(
            appID: appID, title: title, float: float, ignore: ignore, workspace: workspace, border: border)
    }

    // MARK: Typed access

    private mutating func fail(_ path: String, _ message: String) {
        errors.append(ConfigError(path: path, message: message))
    }

    private mutating func rejectUnknownKeys(_ table: TOMLTable, allowed: Set<String>, path: String) {
        for key in table.keys.sorted() where !allowed.contains(key) {
            // A top-level key written below a [table] header belongs to that table in TOML.
            let hint = !path.isEmpty && key == "workspaces" ? " (workspaces must come before the first [table])" : ""
            fail(path.isEmpty ? key : "\(path).\(key)", "unknown key" + hint)
        }
    }

    private mutating func subtable(_ table: TOMLTable, _ key: String, path: String) -> TOMLTable? {
        guard table.contains(key: key) else { return nil }
        do {
            return try table.table(forKey: key)
        } catch {
            fail(path, "expected a table")
            return nil
        }
    }

    private mutating func string(_ table: TOMLTable, _ key: String, path: String) -> String? {
        guard table.contains(key: key) else { return nil }
        do {
            return try table.string(forKey: key)
        } catch {
            fail(path, "expected a string")
            return nil
        }
    }

    private mutating func bool(_ table: TOMLTable, _ key: String, path: String) -> Bool? {
        guard table.contains(key: key) else { return nil }
        do {
            return try table.bool(forKey: key)
        } catch {
            fail(path, "expected true or false")
            return nil
        }
    }

    private mutating func integer(_ table: TOMLTable, _ key: String, path: String) -> Int64? {
        guard table.contains(key: key) else { return nil }
        do {
            return try table.integer(forKey: key)
        } catch {
            fail(path, "expected an integer")
            return nil
        }
    }

    /// Accepts TOML integers and floats, since `8` and `8.0` are both natural for points and ratios.
    private mutating func number(_ table: TOMLTable, _ key: String, path: String) -> Double? {
        guard table.contains(key: key) else { return nil }
        if let value = try? table.float(forKey: key) { return finite(value, path: path) }
        if let value = try? table.integer(forKey: key) { return finite(Double(value), path: path) }
        fail(path, "expected a number")
        return nil
    }

    private mutating func finite(_ value: Double, path: String) -> Double? {
        guard value.isFinite else {
            fail(path, "must be finite")
            return nil
        }
        return value
    }

    private mutating func nonNegativeNumber(_ table: TOMLTable, _ key: String, path: String) -> Double? {
        guard let value = number(table, key, path: path) else { return nil }
        guard value >= 0 else {
            fail(path, "must be >= 0, got \(value)")
            return nil
        }
        return value
    }
}
