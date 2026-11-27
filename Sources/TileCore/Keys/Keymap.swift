/// What a key combo runs, and whether the key still reaches the focused app.
public struct KeyBinding: Equatable, Sendable {
    public var command: Command
    /// The key press and release are delivered to the focused app as well as running the command.
    public var passthrough: Bool

    public init(command: Command, passthrough: Bool = false) {
        self.command = command
        self.passthrough = passthrough
    }
}

public struct Keymap: Equatable, Sendable {
    public var bindings: [KeyCombo: KeyBinding]

    public init(bindings: [KeyCombo: KeyBinding]) {
        self.bindings = bindings
    }

    /// Exact lookup; the caller passes modifiers already reduced to {cmd, alt, ctrl, shift}.
    public func match(keyCode: UInt16, modifiers: Modifiers) -> KeyBinding? {
        bindings[KeyCombo(keyCode: keyCode, modifiers: modifiers)]
    }
}
