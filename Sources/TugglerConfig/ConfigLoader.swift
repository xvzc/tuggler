import Foundation
import TOMLDecoder
import TugglerCore

public enum ConfigLoader {
    /// ~/.config/tuggler/tuggler.toml (expanded).
    public static let defaultPath: String = NSHomeDirectory() + "/.config/tuggler/tuggler.toml"

    /// Parses and validates `contents`. All validation errors are collected; the file is accepted or
    /// rejected as one unit.
    public static func load(contents: String) -> Result<TugglerConfig, ConfigErrorList> {
        let root: TOMLTable
        do {
            root = try TOMLTable(source: contents)
        } catch {
            return .failure(ConfigErrorList(errors: [ConfigError(path: "toml", message: "\(error)")]))
        }
        var reader = ConfigReader()
        let config = reader.readConfig(root)
        return reader.errors.isEmpty ? .success(config) : .failure(ConfigErrorList(errors: reader.errors))
    }

    /// Used when the file is missing; empty keymap.
    public static var defaults: TugglerConfig {
        TugglerConfig(
            core: CoreConfig(layout: ConfigReader.defaultLayout, rules: RuleSet(rules: [])),
            keymap: Keymap(bindings: [:])
        )
    }
}
