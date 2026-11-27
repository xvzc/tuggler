import Testing
@testable import TugglerConfig

@Test func configErrorDescriptionIsSingleLine() {
    let error = ConfigError(path: "keys.alt-q", message: "unknown command")
    #expect(error.description == "keys.alt-q: unknown command")
}
