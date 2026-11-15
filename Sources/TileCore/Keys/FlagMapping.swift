public enum FlagMapping {
    private static let cmdMask: UInt64 = 0x100000
    private static let altMask: UInt64 = 0x80000
    private static let ctrlMask: UInt64 = 0x40000
    private static let shiftMask: UInt64 = 0x20000

    /// Maps CGEventFlags raw bits to Modifiers, ignoring every other bit (CapsLock, fn, numpad, ...).
    public static func modifiers(fromCGEventFlagsRawValue raw: UInt64) -> Modifiers {
        var result: Modifiers = []
        if raw & cmdMask != 0 { result.insert(.cmd) }
        if raw & altMask != 0 { result.insert(.alt) }
        if raw & ctrlMask != 0 { result.insert(.ctrl) }
        if raw & shiftMask != 0 { result.insert(.shift) }
        return result
    }
}
