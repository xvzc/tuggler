import Testing
@testable import TileCore

@Test func commandParsesEveryForm() throws {
    let ws3 = try #require(WorkspaceIndex(3))
    let cases: [(String, Command)] = [
        ("focus west", .focus(.west)),
        ("swap north", .swap(.north)),
        ("resize east 0.05", .resize(.east, delta: 0.05)),
        ("resize south -0.1", .resize(.south, delta: -0.1)),
        ("presel east", .presel(.east, ratio: nil)),
        ("presel south 0.3", .presel(.south, ratio: 0.3)),
        ("presel cancel", .preselCancel),
        ("rotate 90", .rotate(.cw90)),
        ("rotate 180", .rotate(.r180)),
        ("rotate 270", .rotate(.cw270)),
        ("flip horizontal", .flip(.horizontal)),
        ("flip vertical", .flip(.vertical)),
        ("balance", .balance),
        ("toggle float", .toggleFloat),
        ("toggle fullscreen", .toggleFullscreen),
        ("workspace 3", .workspace(ws3)),
        ("send 3", .sendToWorkspace(ws3)),
        ("reload", .reloadConfig),
        ("close", .close),
        ("  focus   west  ", .focus(.west)),
    ]
    for (input, expected) in cases {
        #expect(try CommandParser.parse(input) == expected, "\(input)")
    }
}

@Test func commandExecKeepsRestVerbatim() throws {
    #expect(try CommandParser.parse("exec open -na  Terminal") == .exec("open -na  Terminal"))
    #expect(try CommandParser.parse("exec   echo   \"a  b\" ") == .exec("echo   \"a  b\" "))
}

@Test(arguments: [
    "", "   ", "nope", "focus", "focus up", "focus west east", "swap",
    "resize west", "resize west abc", "resize west 0", "resize west nan", "resize up 0.1",
    "presel", "presel up", "presel east 0.05", "presel east 0.95", "presel east x", "presel east 0.3 1",
    "presel cancel now", "rotate", "rotate 45", "flip diagonal", "flip",
    "balance now", "toggle", "toggle maximize", "reload now",
    "workspace 0", "workspace 11", "workspace x", "workspace", "send 0", "send 11",
    "exec", "exec   ",
])
func commandRejectsBadInput(input: String) {
    #expect(throws: CommandParseError.self) { try CommandParser.parse(input) }
}
