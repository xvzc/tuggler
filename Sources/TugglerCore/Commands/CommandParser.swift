public struct CommandParseError: Error, Equatable, Sendable {
    public var input: String
    public var message: String

    public init(input: String, message: String) {
        self.input = input
        self.message = message
    }
}

public enum CommandParser {
    /// Names used before the `<target>-<action>` scheme, so their errors can point at the new name.
    private static let renamedCommands: [String: String] = [
        "movefocus": "window-focus", "swapwindow": "window-swap", "resizeactive": "window-resize",
        "preselect": "window-preselect / window-preselect-cancel", "togglefloating": "window-toggle-float",
        "fullscreen": "window-toggle-fullscreen", "killactive": "window-close",
        "movetoworkspace": "window-move-to-workspace", "rotate": "layout-rotate", "flip": "layout-flip",
        "balance": "layout-balance", "workspace": "workspace-go-to", "reload": "config-reload",
        "select-inputsource": "input-source-select",
    ]

    public static func parse(_ s: String) throws(CommandParseError) -> Command {
        func fail(_ message: String) -> CommandParseError {
            CommandParseError(input: s, message: message)
        }

        let trimmedLeading = s.drop(while: \.isWhitespace)
        let words = trimmedLeading.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let name = words.first else { throw fail("empty command") }
        let args = Array(words.dropFirst())

        func direction(_ word: String) throws(CommandParseError) -> Direction {
            guard let value = Direction(rawValue: word) else {
                throw fail("invalid direction '\(word)' (expected west, south, north or east)")
            }
            return value
        }
        func workspace(_ word: String) throws(CommandParseError) -> WorkspaceIndex {
            guard let number = Int(word), let value = WorkspaceIndex(number) else {
                throw fail("invalid workspace '\(word)' (expected 1-10)")
            }
            return value
        }
        func finiteNumber(_ word: String, what: String) throws(CommandParseError) -> Double {
            guard let value = Double(word), value.isFinite else {
                throw fail("invalid \(what) '\(word)'")
            }
            return value
        }
        func requireArgCount(_ range: ClosedRange<Int>, usage: String) throws(CommandParseError) {
            guard range.contains(args.count) else { throw fail("usage: \(usage)") }
        }

        switch name {
        case "window-focus":
            try requireArgCount(1...1, usage: "window-focus <dir>")
            return .focus(try direction(args[0]))
        case "window-swap":
            try requireArgCount(1...1, usage: "window-swap <dir>")
            return .swap(try direction(args[0]))
        case "window-resize":
            try requireArgCount(2...2, usage: "window-resize <dir> <delta>")
            let delta = try finiteNumber(args[1], what: "delta")
            guard delta != 0 else { throw fail("window-resize delta must not be zero") }
            return .resize(try direction(args[0]), delta: delta)
        case "window-preselect":
            try requireArgCount(1...2, usage: "window-preselect <dir> [ratio]")
            let dir = try direction(args[0])
            guard args.count == 2 else { return .presel(dir, ratio: nil) }
            let ratio = try finiteNumber(args[1], what: "ratio")
            guard (0.1...0.9).contains(ratio) else {
                throw fail("window-preselect ratio must be within 0.1...0.9")
            }
            return .presel(dir, ratio: ratio)
        case "window-preselect-cancel":
            try requireArgCount(0...0, usage: "window-preselect-cancel")
            return .preselCancel
        case "window-toggle-float":
            try requireArgCount(0...2, usage: "window-toggle-float [<width> <height>]")
            guard args.count != 1 else { throw fail("usage: window-toggle-float [<width> <height>]") }
            guard args.count == 2 else { return .toggleFloat(size: nil) }
            let width = try finiteNumber(args[0], what: "width")
            let height = try finiteNumber(args[1], what: "height")
            guard (0.1...1.0).contains(width), (0.1...1.0).contains(height) else {
                throw fail("window-toggle-float width and height must be within 0.1...1.0")
            }
            return .toggleFloat(size: Size(width: width, height: height))
        case "window-toggle-fullscreen":
            try requireArgCount(0...0, usage: "window-toggle-fullscreen")
            return .toggleFullscreen
        case "window-close":
            try requireArgCount(0...0, usage: "window-close")
            return .close
        case "window-move-to-workspace":
            try requireArgCount(1...2, usage: "window-move-to-workspace <1-10> [follow]")
            if args.count == 2 && args[1] != "follow" {
                throw fail("invalid window-move-to-workspace option '\(args[1])' (expected follow)")
            }
            return .sendToWorkspace(try workspace(args[0]), follow: args.count == 2)
        case "layout-rotate":
            try requireArgCount(1...1, usage: "layout-rotate 90|180|270")
            switch args[0] {
            case "90": return .rotate(.cw90)
            case "180": return .rotate(.r180)
            case "270": return .rotate(.cw270)
            default: throw fail("invalid rotation '\(args[0])' (expected 90, 180 or 270)")
            }
        case "layout-flip":
            try requireArgCount(1...1, usage: "layout-flip horizontal|vertical")
            guard let axis = FlipAxis(rawValue: args[0]) else {
                throw fail("invalid flip axis '\(args[0])' (expected horizontal or vertical)")
            }
            return .flip(axis)
        case "layout-balance":
            try requireArgCount(0...0, usage: "layout-balance")
            return .balance
        case "workspace-go-to":
            try requireArgCount(1...1, usage: "workspace-go-to <1-10>")
            return .workspace(try workspace(args[0]))
        case "config-reload":
            try requireArgCount(0...0, usage: "config-reload")
            return .reloadConfig
        case "input-source-select":
            try requireArgCount(1...1, usage: "input-source-select <input source id>")
            return .selectInputSource(args[0])
        case "exec":
            // The shell command is everything after "exec" and its separating whitespace, verbatim.
            let rest = trimmedLeading.dropFirst(name.count).drop(while: \.isWhitespace)
            guard !rest.isEmpty else { throw fail("usage: exec <shell command>") }
            return .exec(String(rest))
        default:
            if let renamed = renamedCommands[name] {
                throw fail("unknown command '\(name)' (renamed to \(renamed))")
            }
            throw fail("unknown command '\(name)'")
        }
    }
}
