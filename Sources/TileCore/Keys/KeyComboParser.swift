public struct KeyComboParseError: Error, Equatable, Sendable {
    public var input: String
    public var message: String

    public init(input: String, message: String) {
        self.input = input
        self.message = message
    }
}

public enum KeyComboParser {
    private static let modifierNames: [String: Modifiers] = [
        "cmd": .cmd, "command": .cmd,
        "alt": .alt, "opt": .alt, "option": .alt,
        "ctrl": .ctrl, "control": .ctrl,
        "shift": .shift,
    ]

    public static func parse(_ s: String) throws(KeyComboParseError) -> KeyCombo {
        let parts = s.lowercased().split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.allSatisfy({ !$0.isEmpty }) else {
            throw KeyComboParseError(input: s, message: "empty key or modifier name")
        }

        var modifiers: Modifiers = []
        var keyCode: UInt16?
        for part in parts {
            if let modifier = modifierNames[part] {
                guard !modifiers.contains(modifier) else {
                    throw KeyComboParseError(input: s, message: "duplicate modifier '\(part)'")
                }
                modifiers.insert(modifier)
            } else if let code = KeyNames.codes[part] {
                guard keyCode == nil else {
                    throw KeyComboParseError(input: s, message: "more than one key")
                }
                keyCode = code
            } else {
                throw KeyComboParseError(input: s, message: "unknown key or modifier '\(part)'")
            }
        }
        guard let keyCode else {
            throw KeyComboParseError(input: s, message: "missing key")
        }
        return KeyCombo(keyCode: keyCode, modifiers: modifiers)
    }
}
