import Testing
@testable import TileCore

@Test func keymapMatchesExactModifiersOnly() {
    let combo = KeyCombo(keyCode: 4, modifiers: .alt)
    let keymap = Keymap(bindings: [combo: .balance])
    #expect(keymap.match(keyCode: 4, modifiers: .alt) == .balance)
    #expect(keymap.match(keyCode: 4, modifiers: [.alt, .shift]) == nil)
    #expect(keymap.match(keyCode: 4, modifiers: []) == nil)
    #expect(keymap.match(keyCode: 5, modifiers: .alt) == nil)
}
