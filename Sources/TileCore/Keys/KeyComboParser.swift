public struct KeyComboParseError: Error, Equatable, Sendable {
    public var input: String
    public var message: String

    public init(input: String, message: String) {
        self.input = input
        self.message = message
    }
}

public enum KeyComboParser {
    public static func parse(_ s: String) throws(KeyComboParseError) -> KeyCombo {
        fatalError("unimplemented")
    }
}
