import Testing
@testable import TugglerCore

@Test func commandParsesEveryForm() throws {
    let ws3 = try #require(WorkspaceIndex(3))
    let cases: [(String, Command)] = [
        ("window-focus west", .focus(.west)),
        ("window-swap north", .swap(.north)),
        ("window-resize east 0.05", .resize(.east, delta: 0.05)),
        ("window-resize south -0.1", .resize(.south, delta: -0.1)),
        ("window-preselect east", .presel(.east, ratio: nil)),
        ("window-preselect south 0.3", .presel(.south, ratio: 0.3)),
        ("window-preselect-cancel", .preselCancel),
        ("layout-rotate 90", .rotate(.cw90)),
        ("layout-rotate 180", .rotate(.r180)),
        ("layout-rotate 270", .rotate(.cw270)),
        ("layout-flip horizontal", .flip(.horizontal)),
        ("layout-flip vertical", .flip(.vertical)),
        ("layout-balance", .balance),
        ("window-toggle-float", .toggleFloat(size: nil)),
        ("window-toggle-float 0.6 0.7", .toggleFloat(size: Size(width: 0.6, height: 0.7))),
        ("window-toggle-float 1 1", .toggleFloat(size: Size(width: 1, height: 1))),
        ("window-toggle-fullscreen", .toggleFullscreen),
        ("workspace-go-to 3", .workspace(ws3)),
        ("window-move-to-workspace 3", .sendToWorkspace(ws3)),
        ("window-move-to-workspace 3 follow", .sendToWorkspace(ws3, follow: true)),
        ("config-reload", .reloadConfig),
        ("window-close", .close),
        ("  window-focus   west  ", .focus(.west)),
    ]
    for (input, expected) in cases {
        #expect(try CommandParser.parse(input) == expected, "\(input)")
    }
}

@Test func commandExecKeepsRestVerbatim() throws {
    #expect(try CommandParser.parse("exec open -na  Terminal") == .exec("open -na  Terminal"))
    #expect(
        try CommandParser.parse("input-source-select com.apple.inputmethod.Korean.2SetKorean")
            == .selectInputSource("com.apple.inputmethod.Korean.2SetKorean"))
    #expect(try CommandParser.parse("exec   echo   \"a  b\" ") == .exec("echo   \"a  b\" "))
}

@Test(arguments: [
    "", "   ", "nope", "window-focus", "window-focus up", "window-focus west east", "window-swap",
    "window-resize west", "window-resize west abc", "window-resize west 0", "window-resize west nan", "window-resize up 0.1",
    "window-preselect", "window-preselect up", "window-preselect east 0.05", "window-preselect east 0.95", "window-preselect east x", "window-preselect east 0.3 1",
    "window-preselect-cancel now", "layout-rotate", "layout-rotate 45", "layout-flip diagonal", "layout-flip",
    "layout-balance now", "window-toggle-float now", "window-toggle-float 0.5", "window-toggle-float 0.05 0.5", "window-toggle-float 0.5 1.1", "window-toggle-float x 0.5", "window-toggle-float 0.5 0.5 0.5", "window-toggle-fullscreen 1", "window-close now", "config-reload now",
    "workspace-go-to 0", "workspace-go-to 11", "workspace-go-to x", "workspace-go-to", "window-move-to-workspace 0", "window-move-to-workspace 11", "window-move-to-workspace 3 silent", "window-move-to-workspace 3 follow x",
    "focus west", "swap west", "send 3", "resize west 0.05", "presel west", "toggle float", "close",
    "exec", "exec   ", "input-source-select", "input-source-select a b",
    "window-preselect cancel", "window-move-to-workspace 3 focus",
])
func commandRejectsBadInput(input: String) {
    #expect(throws: CommandParseError.self) { try CommandParser.parse(input) }
}

@Test(arguments: [
    ("movefocus west", "window-focus"), ("preselect cancel", "window-preselect / window-preselect-cancel"),
    ("movetoworkspace 3 focus", "window-move-to-workspace"), ("workspace 1", "workspace-go-to"),
    ("reload", "config-reload"), ("select-inputsource com.apple.keylayout.ABC", "input-source-select"),
])
func oldCommandNamesPointAtTheNewOnes(input: String, renamed: String) {
    #expect(throws: CommandParseError(input: input, message: "unknown command '\(input.split(separator: " ")[0])' (renamed to \(renamed))")) {
        try CommandParser.parse(input)
    }
}
