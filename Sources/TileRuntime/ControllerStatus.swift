import TileCore

public struct ControllerStatus: Equatable, Sendable {
    public var paused: Bool
    public var activeWorkspace: WorkspaceIndex?
    public var configError: String?

    public init(paused: Bool, activeWorkspace: WorkspaceIndex?, configError: String?) {
        self.paused = paused
        self.activeWorkspace = activeWorkspace
        self.configError = configError
    }
}
