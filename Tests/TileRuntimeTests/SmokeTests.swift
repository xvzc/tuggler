import Testing
import TileCore
@testable import TileRuntime

@Test func controllerStatusIsConstructible() {
    let status = ControllerStatus(
        paused: false, activeWorkspace: WorkspaceIndex(1), workspaceNames: [:], configError: nil)
    #expect(status.activeWorkspace?.rawValue == 1)
}
