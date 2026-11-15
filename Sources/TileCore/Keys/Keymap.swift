public struct Keymap: Equatable, Sendable {
    public var bindings: [KeyCombo: Command]

    public init(bindings: [KeyCombo: Command]) {
        self.bindings = bindings
    }

    public func match(keyCode: UInt16, modifiers: Modifiers) -> Command? {
        fatalError("unimplemented")
    }
}
