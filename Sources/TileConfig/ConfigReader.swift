import Foundation
import TOMLDecoder
import TileCore

/// Validates a parsed TOML document into a `TileConfig`, collecting every error instead of stopping
/// at the first. Unknown keys are errors.
struct ConfigReader {
    static let defaultLayout = LayoutSettings(
        scheme: .longestSide, splitRatio: 0.5, windowGap: 8,
        padding: Insets(top: 8, bottom: 8, left: 8, right: 8)
    )

    private(set) var errors: [ConfigError] = []

    mutating func readConfig(_ root: TOMLTable) -> TileConfig {
        rejectUnknownKeys(root, allowed: ["layout", "keys", "rule"], path: "")
        let layout = readLayout(root)
        let keymap = readKeys(root)
        let rules = readRules(root)
        return TileConfig(core: CoreConfig(layout: layout, rules: RuleSet(rules: rules)), keymap: keymap)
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

    // MARK: Keys

    private mutating func readKeys(_ root: TOMLTable) -> Keymap {
        var bindings: [KeyCombo: Command] = [:]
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
            guard let value = string(table, key, path: path) else { continue }
            let command: Command
            do {
                command = try CommandParser.parse(value)
            } catch {
                fail(path, "invalid command: \(error.message)")
                continue
            }
            if let first = firstKeyForCombo[combo] {
                fail(path, "duplicates the binding of \"\(first)\"")
                continue
            }
            firstKeyForCombo[combo] = key
            bindings[combo] = command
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
            table, allowed: ["app_id", "title", "float", "ignore", "workspace"], path: path)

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
                workspace = index
            } else {
                fail("\(path).workspace", "must be between 1 and 10, got \(value)")
            }
        }

        if !table.contains(key: "app_id") && !table.contains(key: "title") {
            fail(path, "needs at least one matcher (app_id or title)")
        }
        // Key presence, not decoded values: a malformed action is already reported above.
        let hasOtherAction = table.contains(key: "float") || table.contains(key: "workspace")
        if ignore && hasOtherAction {
            fail(path, "ignore cannot be combined with float or workspace")
        } else if !ignore && !hasOtherAction {
            fail(path, "needs at least one action (float, ignore = true or workspace)")
        }
        guard errors.count == errorCountBefore else { return nil }
        return Rule(appID: appID, title: title, float: float, ignore: ignore, workspace: workspace)
    }

    // MARK: Typed access

    private mutating func fail(_ path: String, _ message: String) {
        errors.append(ConfigError(path: path, message: message))
    }

    private mutating func rejectUnknownKeys(_ table: TOMLTable, allowed: Set<String>, path: String) {
        for key in table.keys.sorted() where !allowed.contains(key) {
            fail(path.isEmpty ? key : "\(path).\(key)", "unknown key")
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
