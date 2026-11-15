import TileCore

public struct TileConfig: Equatable, Sendable {
    public var core: CoreConfig
    public var keymap: Keymap

    public init(core: CoreConfig, keymap: Keymap) {
        self.core = core
        self.keymap = keymap
    }
}
