import Foundation
import TOMLDecoder
import TileCore

public enum ConfigLoader {
    /// ~/.config/tile/tile.toml (expanded).
    public static let defaultPath: String = NSHomeDirectory() + "/.config/tile/tile.toml"

    /// Parses and validates `contents`. All validation errors are collected; the file is accepted or
    /// rejected as one unit.
    public static func load(contents: String) -> Result<TileConfig, ConfigErrorList> {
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
    public static var defaults: TileConfig {
        TileConfig(
            core: CoreConfig(layout: ConfigReader.defaultLayout, rules: RuleSet(rules: [])),
            keymap: Keymap(bindings: [:])
        )
    }
}
