import Testing
@testable import TileCore

@Test func workspaceIndexAcceptsOnlyOneThroughNine() {
    #expect(WorkspaceIndex(0) == nil)
    #expect(WorkspaceIndex(10) == nil)
    #expect(WorkspaceIndex.all.map(\.rawValue) == Array(1...9))
}
