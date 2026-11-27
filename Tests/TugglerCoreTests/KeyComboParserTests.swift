import Testing
@testable import TugglerCore

@Test func keyComboParsesBasicCombo() throws {
    let combo = try KeyComboParser.parse("alt-h")
    #expect(combo == KeyCombo(keyCode: 4, modifiers: .alt))
}

@Test func keyComboAliasesCaseAndOrder() throws {
    let expected = KeyCombo(keyCode: 4, modifiers: [.cmd, .alt, .ctrl, .shift])
    #expect(try KeyComboParser.parse("cmd-alt-ctrl-shift-h") == expected)
    #expect(try KeyComboParser.parse("Shift-CONTROL-Option-Command-H") == expected)
    #expect(try KeyComboParser.parse("h-shift-ctrl-opt-cmd") == expected)
}

@Test func keyComboParsesNamedKeys() throws {
    #expect(try KeyComboParser.parse("ctrl-left") == KeyCombo(keyCode: 123, modifiers: .ctrl))
    #expect(try KeyComboParser.parse("alt-return").keyCode == 36)
    #expect(try KeyComboParser.parse("f20").modifiers == [])
    #expect(try KeyComboParser.parse("alt-minus").keyCode == 27)
}

@Test(arguments: ["", "alt", "alt-", "-h", "alt--h", "alt-alt-h", "cmd-command-h", "alt-h-j", "alt-fn-h", "alt-nope"])
func keyComboRejectsBadInput(input: String) {
    #expect(throws: KeyComboParseError.self) { try KeyComboParser.parse(input) }
}

@Test func keyNamesCoverSyntaxWithUniqueCodes() {
    var expected = (97...122).map { String(UnicodeScalar($0)) } + (0...9).map(String.init)
    expected += (1...20).map { "f\($0)" }
    expected += ["left", "right", "up", "down", "return", "tab", "space", "escape", "backspace", "delete",
                 "home", "end", "pageup", "pagedown", "minus", "equal", "leftbracket", "rightbracket",
                 "backslash", "semicolon", "quote", "comma", "period", "slash", "grave"]
    for name in expected { #expect(KeyNames.codes[name] != nil, "\(name)") }
    #expect(KeyNames.codes.count == expected.count)
    #expect(Set(KeyNames.codes.values).count == KeyNames.codes.count)
}
