import Testing
@testable import TileCore

@Test func commandParsesEveryForm() throws {
    let ws3 = try #require(WorkspaceIndex(3))
    let cases: [(String, Command)] = [
        ("movefocus west", .focus(.west)),
        ("swapwindow north", .swap(.north)),
        ("resizeactive east 0.05", .resize(.east, delta: 0.05)),
        ("resizeactive south -0.1", .resize(.south, delta: -0.1)),
        ("preselect east", .presel(.east, ratio: nil)),
        ("preselect south 0.3", .presel(.south, ratio: 0.3)),
        ("preselect cancel", .preselCancel),
        ("rotate 90", .rotate(.cw90)),
        ("rotate 180", .rotate(.r180)),
        ("rotate 270", .rotate(.cw270)),
        ("flip horizontal", .flip(.horizontal)),
        ("flip vertical", .flip(.vertical)),
        ("balance", .balance),
        ("togglefloating", .toggleFloat),
        ("fullscreen", .toggleFullscreen),
        ("workspace 3", .workspace(ws3)),
        ("movetoworkspace 3", .sendToWorkspace(ws3)),
        ("movetoworkspace 3 focus", .sendToWorkspace(ws3, follow: true)),
        ("reload", .reloadConfig),
        ("killactive", .close),
        ("  movefocus   west  ", .focus(.west)),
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
    "", "   ", "nope", "movefocus", "movefocus up", "movefocus west east", "swapwindow",
    "resizeactive west", "resizeactive west abc", "resizeactive west 0", "resizeactive west nan", "resizeactive up 0.1",
    "preselect", "preselect up", "preselect east 0.05", "preselect east 0.95", "preselect east x", "preselect east 0.3 1",
    "preselect cancel now", "rotate", "rotate 45", "flip diagonal", "flip",
    "balance now", "togglefloating now", "fullscreen 1", "killactive now", "reload now",
    "workspace 0", "workspace 11", "workspace x", "workspace", "movetoworkspace 0", "movetoworkspace 11", "movetoworkspace 3 silent", "movetoworkspace 3 focus x",
    "focus west", "swap west", "send 3", "resize west 0.05", "presel west", "toggle float", "close",
    "exec", "exec   ",
])
func commandRejectsBadInput(input: String) {
    #expect(throws: CommandParseError.self) { try CommandParser.parse(input) }
}
