public struct CommandParseError: Error, Equatable, Sendable {
    public var input: String
    public var message: String

    public init(input: String, message: String) {
        self.input = input
        self.message = message
    }
}

public enum CommandParser {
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
        case "focus":
            try requireArgCount(1...1, usage: "focus <dir>")
            return .focus(try direction(args[0]))
        case "swap":
            try requireArgCount(1...1, usage: "swap <dir>")
            return .swap(try direction(args[0]))
        case "resize":
            try requireArgCount(2...2, usage: "resize <dir> <delta>")
            let delta = try finiteNumber(args[1], what: "delta")
            guard delta != 0 else { throw fail("resize delta must not be zero") }
            return .resize(try direction(args[0]), delta: delta)
        case "presel":
            if args == ["cancel"] { return .preselCancel }
            try requireArgCount(1...2, usage: "presel <dir> [ratio] | presel cancel")
            let dir = try direction(args[0])
            guard args.count == 2 else { return .presel(dir, ratio: nil) }
            let ratio = try finiteNumber(args[1], what: "ratio")
            guard (0.1...0.9).contains(ratio) else {
                throw fail("presel ratio must be within 0.1...0.9")
            }
            return .presel(dir, ratio: ratio)
        case "rotate":
            try requireArgCount(1...1, usage: "rotate 90|180|270")
            switch args[0] {
            case "90": return .rotate(.cw90)
            case "180": return .rotate(.r180)
            case "270": return .rotate(.cw270)
            default: throw fail("invalid rotation '\(args[0])' (expected 90, 180 or 270)")
            }
        case "flip":
            try requireArgCount(1...1, usage: "flip horizontal|vertical")
            guard let axis = FlipAxis(rawValue: args[0]) else {
                throw fail("invalid flip axis '\(args[0])' (expected horizontal or vertical)")
            }
            return .flip(axis)
        case "balance":
            try requireArgCount(0...0, usage: "balance")
            return .balance
        case "toggle":
            try requireArgCount(1...1, usage: "toggle float|fullscreen")
            switch args[0] {
            case "float": return .toggleFloat
            case "fullscreen": return .toggleFullscreen
            default: throw fail("invalid toggle target '\(args[0])' (expected float or fullscreen)")
            }
        case "workspace":
            try requireArgCount(1...1, usage: "workspace <1-10>")
            return .workspace(try workspace(args[0]))
        case "send":
            try requireArgCount(1...1, usage: "send <1-10>")
            return .sendToWorkspace(try workspace(args[0]))
        case "reload":
            try requireArgCount(0...0, usage: "reload")
            return .reloadConfig
        case "close":
            try requireArgCount(0...0, usage: "close")
            return .close
        case "exec":
            // The shell command is everything after "exec" and its separating whitespace, verbatim.
            let rest = trimmedLeading.dropFirst(name.count).drop(while: \.isWhitespace)
            guard !rest.isEmpty else { throw fail("usage: exec <shell command>") }
            return .exec(String(rest))
        default:
            throw fail("unknown command '\(name)'")
        }
    }
}
