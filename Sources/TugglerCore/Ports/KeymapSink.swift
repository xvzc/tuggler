@MainActor public protocol KeymapSink: AnyObject {
    func update(keymap: Keymap?, enabled: Bool)  // nil/false => pass-through
}
