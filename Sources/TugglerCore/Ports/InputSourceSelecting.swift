@MainActor public protocol InputSourceSelecting: AnyObject {
    /// Selects the enabled keyboard input source or input mode whose ID is `id`, e.g.
    /// `com.apple.keylayout.ABC`. An unknown ID is only logged.
    func select(_ id: String)
}
