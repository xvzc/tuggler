import TugglerCore

public struct TugglerConfig: Equatable, Sendable {
    public var core: CoreConfig
    public var keymap: Keymap
    /// The defined workspaces and their display names. Key bindings and rules may only reference these;
    /// `core.definedWorkspaces` holds the same set.
    public var workspaceNames: [WorkspaceIndex: String]
    public var animation: AnimationSettings

    public init(
        core: CoreConfig, keymap: Keymap, workspaceNames: [WorkspaceIndex: String] = TugglerConfig.defaultWorkspaceNames,
        animation: AnimationSettings = .defaults
    ) {
        self.core = core
        self.keymap = keymap
        self.workspaceNames = workspaceNames
        self.animation = animation
    }

    /// Used without `workspaces`: every workspace, named by its number.
    public static let defaultWorkspaceNames: [WorkspaceIndex: String] = Dictionary(
        uniqueKeysWithValues: WorkspaceIndex.all.map { ($0, String($0.rawValue)) })
}
