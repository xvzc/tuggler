import Testing
import TugglerCore
@testable import TugglerRuntime

@Test func controllerStatusIsConstructible() {
    let status = ControllerStatus(
        paused: false, activeWorkspace: WorkspaceIndex(1), workspaceNames: [:], configError: nil)
    #expect(status.activeWorkspace?.rawValue == 1)
}
