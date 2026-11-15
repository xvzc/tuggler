public struct Keymap: Equatable, Sendable {
    public var bindings: [KeyCombo: Command]

    public init(bindings: [KeyCombo: Command]) {
        self.bindings = bindings
    }

    /// Exact lookup; the caller passes modifiers already reduced to {cmd, alt, ctrl, shift}.
    public func match(keyCode: UInt16, modifiers: Modifiers) -> Command? {
        bindings[KeyCombo(keyCode: keyCode, modifiers: modifiers)]
    }
}
