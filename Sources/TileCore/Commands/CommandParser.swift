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
        fatalError("unimplemented")
    }
}
