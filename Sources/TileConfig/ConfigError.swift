public struct ConfigError: Error, Equatable, Sendable {
    public var path: String  // e.g. "keys.alt-q"
    public var message: String

    public init(path: String, message: String) {
        self.path = path
        self.message = message
    }

    /// Single line for the menu.
    public var description: String { "\(path): \(message)" }
}

public struct ConfigErrorList: Error, Equatable, Sendable {
    public var errors: [ConfigError]

    public init(errors: [ConfigError]) {
        self.errors = errors
    }
}
