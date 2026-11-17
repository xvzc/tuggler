import TileCore

public struct TileConfig: Equatable, Sendable {
    public var core: CoreConfig
    public var keymap: Keymap
    /// The defined workspaces and their display names. Key bindings and rules may only reference these;
    /// `core.definedWorkspaces` holds the same set.
    public var workspaceNames: [WorkspaceIndex: String]

    public init(
        core: CoreConfig, keymap: Keymap, workspaceNames: [WorkspaceIndex: String] = TileConfig.defaultWorkspaceNames
    ) {
        self.core = core
        self.keymap = keymap
        self.workspaceNames = workspaceNames
    }

    /// Used without a `[workspaces]` table: every workspace, named by its number.
    public static let defaultWorkspaceNames: [WorkspaceIndex: String] = Dictionary(
        uniqueKeysWithValues: WorkspaceIndex.all.map { ($0, String($0.rawValue)) })
}
