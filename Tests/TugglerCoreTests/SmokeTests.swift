import Testing
@testable import TugglerCore

@Test func workspaceIndexAcceptsOnlyOneThroughTen() {
    #expect(WorkspaceIndex(0) == nil)
    #expect(WorkspaceIndex(11) == nil)
    #expect(WorkspaceIndex.all.map(\.rawValue) == Array(1...10))
}
