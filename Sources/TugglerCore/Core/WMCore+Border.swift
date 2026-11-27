extension WMCore {
    /// The border to show around the focused window, or nil when none should be shown: nothing tuggler manages
    /// has focus, the focused window is not on screen on the active workspace (parked, minimized, natively
    /// fullscreen), it fills the screen with tuggler's fullscreen, the user is dragging or resizing it with the
    /// mouse (a ring redrawn after each move trails behind the window), or the effective settings disable it. The `[border]` settings are overlaid with the
    /// `border` of the first rule matching the window's current bundle id and title, so a title change or
    /// a config reload takes effect at once.
    public var border: BorderTarget? {
        guard let id = state.focused, let window = state.windows[id], window.workspace == state.activeWorkspace,
            window.isLaidOut, !window.isWMFullscreen, !isMouseDragged(id)
        else { return nil }
        var settings = config.border
        if let override = config.rules.borderOverride(bundleID: window.info.bundleID, title: window.info.title) {
            settings = settings.applying(override)
        }
        guard settings.enabled else { return nil }
        return BorderTarget(window: id, frame: window.displayedFrame, style: settings.style)
    }
}

extension ManagedWindow {
    /// Where the window is on screen as far as tuggler knows: the frame tuggler just wrote while its read-back is
    /// pending (so tuggler's own moves, modifier drags included, move the border at once), else the frame last
    /// reported by the window system (so user drags and frames an app refused are followed).
    var displayedFrame: Rect {
        frameWrite == .awaitingReadBack ? (lastRequested ?? reportedFrame) : reportedFrame
    }
}

extension WMCore {
    /// Whether the window is being moved (by its title bar or with alt+cmd) or resized by an edge while the
    /// button is held.
    func isMouseDragged(_ id: WindowID) -> Bool {
        pointer.move?.window == id || pointer.titleDragging == id || (pointer.isPressed && pointer.resizing == id)
    }
}
