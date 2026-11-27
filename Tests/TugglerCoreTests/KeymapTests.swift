import Testing
@testable import TugglerCore

@Test func keymapMatchesExactModifiersOnly() {
    let combo = KeyCombo(keyCode: 4, modifiers: .alt)
    let keymap = Keymap(bindings: [combo: KeyBinding(command: .balance)])
    #expect(keymap.match(keyCode: 4, modifiers: .alt) == KeyBinding(command: .balance))
    #expect(keymap.match(keyCode: 4, modifiers: [.alt, .shift]) == nil)
    #expect(keymap.match(keyCode: 4, modifiers: []) == nil)
    #expect(keymap.match(keyCode: 5, modifiers: .alt) == nil)
}
