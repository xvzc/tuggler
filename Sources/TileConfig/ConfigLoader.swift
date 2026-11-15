import TileCore

public enum ConfigLoader {
    /// ~/.config/tile/tile.toml (expanded).
    public static let defaultPath: String = "unimplemented"

    public static func load(contents: String) -> Result<TileConfig, ConfigErrorList> {
        fatalError("unimplemented")
    }

    /// Used when the file is missing; empty keymap.
    public static var defaults: TileConfig { fatalError("unimplemented") }
}
