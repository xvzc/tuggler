import CoreGraphics

/// The undocumented event the window server posts while the Dock tracks a trackpad swipe (Mission Control, App
/// Exposé, Show Desktop, switching Spaces). Event type and fields were measured on macOS 26; if they change,
/// nothing matches and nothing else is affected.
enum DockGesture {
    static let eventType: UInt32 = 30

    /// The swipe kind: 1 horizontal (Spaces), 2 vertical (Mission Control, App Exposé), 3 Show Desktop.
    private static let kindField = CGEventField(rawValue: 123)
    /// 1 began, 2 changed, 4 ended; anything else is taken as the end.
    private static let phaseField = CGEventField(rawValue: 132)

    /// Whether the swipe is running, or nil when the event is not a Dock swipe.
    static func isActive(_ event: CGEvent) -> Bool? {
        guard let kindField, let phaseField else { return nil }
        return isActive(kind: event.getIntegerValueField(kindField), phase: event.getIntegerValueField(phaseField))
    }

    static func isActive(kind: Int64, phase: Int64) -> Bool? {
        guard (1...3).contains(kind) else { return nil }
        return phase == 1 || phase == 2
    }
}
