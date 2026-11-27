import Testing
@testable import TugglerCore

@Test func flagMappingMapsEachModifier() {
    #expect(FlagMapping.modifiers(fromCGEventFlagsRawValue: 0x100000) == .cmd)
    #expect(FlagMapping.modifiers(fromCGEventFlagsRawValue: 0x80000) == .alt)
    #expect(FlagMapping.modifiers(fromCGEventFlagsRawValue: 0x40000) == .ctrl)
    #expect(FlagMapping.modifiers(fromCGEventFlagsRawValue: 0x20000) == .shift)
    #expect(FlagMapping.modifiers(fromCGEventFlagsRawValue: 0x1E0000) == [.cmd, .alt, .ctrl, .shift])
}

@Test func flagMappingIgnoresOtherBits() {
    let capsLock: UInt64 = 0x10000
    let numericPad: UInt64 = 0x200000
    let fn: UInt64 = 0x800000
    let deviceDependent: UInt64 = 0x20
    #expect(FlagMapping.modifiers(fromCGEventFlagsRawValue: capsLock | numericPad | fn | deviceDependent) == [])
    #expect(FlagMapping.modifiers(fromCGEventFlagsRawValue: 0x80000 | fn | numericPad) == .alt)
}
