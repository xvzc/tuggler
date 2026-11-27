import TugglerCore

public struct ControllerStatus: Equatable, Sendable {
    public var paused: Bool
    public var activeWorkspace: WorkspaceIndex?
    /// Display names of the defined workspaces, from the applied config.
    public var workspaceNames: [WorkspaceIndex: String]
    public var configError: String?

    public init(
        paused: Bool, activeWorkspace: WorkspaceIndex?, workspaceNames: [WorkspaceIndex: String], configError: String?
    ) {
        self.paused = paused
        self.activeWorkspace = activeWorkspace
        self.workspaceNames = workspaceNames
        self.configError = configError
    }
}
