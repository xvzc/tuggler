/// The left mouse button and what it is doing to a window.
struct PointerState: Sendable {
    /// Between `buttonPressed` and `buttonReleased`.
    var isPressed = false
    /// Where the latest press went down, where the pointer last was during it, and where it came up (nil until
    /// it came up).
    var pressPoint: Point?
    var dragPoint: Point?
    var releasePoint: Point?
    /// The tiled window the user is resizing with the mouse: set by its first size change reported during a
    /// press, kept after the release until `releaseSettled` so the trailing reports are followed too.
    var resizing: WindowID?
    /// The tiled or WM-fullscreen window the user drags by its title bar: set by the first move without a size
    /// change reported during a press for the window the press went down on, until the release.
    var titleDragging: WindowID?
    /// The title-dragged window written its slot at the release, until `releaseSettled`. Its reports that trail
    /// the release still show where macOS dropped it; they are recorded without re-applying the slot, and the
    /// write's read-back stays authoritative.
    var dropped: WindowID?
    var move: WindowMove?
}

/// A window following the pointer during a modifier drag.
struct WindowMove: Sendable {
    var window: WindowID
    /// The pointer's offset from the window's origin at the press.
    var grab: Point
    var size: Size

    func frame(at point: Point) -> Rect {
        Rect(origin: Point(x: point.x - grab.x, y: point.y - grab.y), size: size)
    }
}

extension WMCore {
    /// Whether the mouse is moving or resizing windows: the button is held, or a modifier move or title-bar
    /// drag is in progress. Windows then follow the pointer and must not lag behind it.
    var isPointerGestureActive: Bool {
        pointer.isPressed || pointer.move != nil || pointer.titleDragging != nil
    }

    /// Windows a modifier drag may move: those on screen on the active workspace, except WM-fullscreen ones.
    public var draggableWindows: Set<WindowID> {
        Set(state.windows.keys.filter { movableWindow($0) != nil })
    }

    // MARK: - Mouse resize

    /// A new press ends what is left of the previous press's resize or title-bar drag.
    mutating func buttonPressed(at point: Point) -> [Effect] {
        let effects = endMouseResize() + endTitleDrag() + endDropGrace()
        pointer.isPressed = true
        pointer.pressPoint = point
        pointer.dragPoint = point
        pointer.releasePoint = nil
        return effects
    }

    /// A title-dragged tiled window swaps leaves live with the tiled window whose slot the pointer enters.
    mutating func buttonDragged(to point: Point) -> [Effect] {
        pointer.dragPoint = point
        guard let id = pointer.titleDragging else { return [] }
        return swapIntoSlot(id, under: point) ? reconcile() : []
    }

    /// A title-bar drag ends at once, so the window snaps into its slot without waiting for `releaseSettled`.
    mutating func buttonReleased(at point: Point) -> [Effect] {
        pointer.isPressed = false
        pointer.releasePoint = point
        return endTitleDrag()
    }

    /// Ends the grace after a title-bar drop. A window left away from its target although its write was read
    /// back (moved again after the write landed) is written once more.
    mutating func endDropGrace() -> [Effect] {
        guard let id = pointer.dropped else { return [] }
        pointer.dropped = nil
        guard let window = state.windows[id], window.isLaidOut, window.frameWrite == .settled,
            let monitor = state.managedMonitor?.monitor, let active = state.activeWorkspace,
            window.workspace == active, let target = layoutTargets(of: active, on: monitor)[id],
            !window.lastObserved.isApproximatelyEqual(to: target, tolerance: Self.feedbackTolerance)
        else { return [] }
        state.windows[id]?.lastRequested = nil
        return reconcile()
    }

    /// Ends everything the button was doing; a title-dragged window has no release point and goes back to its slot.
    mutating func cancelPointer() -> [Effect] {
        pointer.isPressed = false
        pointer.releasePoint = nil
        return endMouseResize() + endTitleDrag() + endDropGrace() + endMove(at: nil)
    }

    /// Follows a user's mouse resize of a tiled window on the active workspace: the dividers on its moved edges
    /// follow those edges and the other windows are laid out again, but the window itself is never written while
    /// the resize lasts, so tuggler does not fight the drag. Only a size change reported during a press, with no
    /// write of tuggler's own pending, starts a resize; it then lasts until `releaseSettled`. Returns nil when the
    /// report is not part of one.
    mutating func followMouseResize(_ id: WindowID, to frame: Rect) -> [Effect]? {
        guard pointer.resizing == id
                || (pointer.isPressed && pointer.resizing == nil && pointer.titleDragging == nil),
            let window = state.windows[id], window.mode == .tiled, !window.isWMFullscreen,
            window.frameWrite == .settled, let monitor = state.managedMonitor?.monitor,
            let active = state.activeWorkspace, window.workspace == active, var workspace = state.workspaces[active],
            let slot = tiledFrames(of: workspace.tree, on: monitor)[id]
        else { return nil }
        if pointer.resizing == nil {
            // A window moved without changing size is a title-bar drag. Its size is compared with the last
            // observed one too, because an app sizing itself to a grid stays a few points off its slot.
            guard Self.sizeDiffers(frame, slot), Self.sizeDiffers(frame, window.lastObserved) else { return nil }
            pointer.resizing = id
        }
        let area = LayoutEngine.tilingArea(visibleFrame: monitor.visibleFrame, padding: config.layout.padding)
        if let tree = LayoutEngine.tree(
            workspace.tree, followingEdgesOf: id, from: window.lastObserved, to: frame, in: area,
            gap: config.layout.windowGap, tolerance: Self.feedbackTolerance)
        {
            workspace.tree = tree
            state.workspaces[active] = workspace
        }
        state.windows[id]?.lastObserved = frame
        // Counts the new slot as written: the window is already where the user puts it.
        let newSlot = tiledFrames(of: workspace.tree, on: monitor)[id]
        state.windows[id]?.lastRequested = newSlot
        return reconcile()
    }

    /// Ends the mouse resize. A window left away from its slot (an edge on the tiling area's boundary was
    /// dragged, a ratio hit its clamp, an app sized itself to a grid) is written its slot once.
    mutating func endMouseResize() -> [Effect] {
        guard let id = pointer.resizing else { return [] }
        pointer.resizing = nil
        guard let window = state.windows[id], let slot = window.lastRequested,
            !window.lastObserved.isApproximatelyEqual(to: slot, tolerance: Self.feedbackTolerance)
        else { return [] }
        state.windows[id]?.lastRequested = nil
        return reconcile()
    }

    /// Leaves a tiled or WM-fullscreen window the user drags by its title bar where macOS puts it until the release
    /// settles, instead of snapping it back at every frame report of the drag. Only a move without a size change,
    /// reported during a press that went down on the window, with no write of tuggler's own pending, starts such a
    /// drag; `windowFrameChanged` then only records the window's reports, and the layout never writes it. Like a
    /// modifier drag, a tiled window that is not WM-fullscreen swaps leaves live when the pointer enters another
    /// tiled window's slot, starting with where the pointer is now. Returns nil when the report does not start one.
    mutating func followTitleDrag(_ id: WindowID, to frame: Rect) -> [Effect]? {
        guard pointer.isPressed, pointer.titleDragging == nil, pointer.resizing == nil,
            let press = pointer.pressPoint, let window = state.windows[id],
            window.mode == .tiled || window.isWMFullscreen, window.frameWrite == .settled,
            let monitor = state.managedMonitor?.monitor, let active = state.activeWorkspace,
            window.workspace == active, let target = layoutTargets(of: active, on: monitor)[id],
            target.contains(press) || window.lastObserved.contains(press),
            !Self.sizeDiffers(frame, window.lastObserved)
        else { return nil }
        pointer.titleDragging = id
        state.windows[id]?.lastObserved = frame
        return pointer.dragPoint.map { swapIntoSlot(id, under: $0) } == true ? reconcile() : []
    }

    /// Ends the title-bar drag. After a last swap check at the release point, the window is written its current
    /// slot (or WM-fullscreen frame), unless it is already there, and its trailing reports get a grace (see
    /// `PointerState.dropped`).
    mutating func endTitleDrag() -> [Effect] {
        guard let id = pointer.titleDragging else { return [] }
        pointer.titleDragging = nil
        guard let window = state.windows[id], window.isLaidOut, let monitor = state.managedMonitor?.monitor,
            let active = state.activeWorkspace, window.workspace == active
        else { return [] }
        if let point = pointer.releasePoint { _ = swapIntoSlot(id, under: point) }
        pointer.dropped = id
        let target = layoutTargets(of: active, on: monitor)[id]
        let isHome = target.map { window.lastObserved.isApproximatelyEqual(to: $0, tolerance: Self.feedbackTolerance) }
        state.windows[id]?.lastRequested = isHome == true ? target : nil
        return reconcile()
    }

    private static func sizeDiffers(_ a: Rect, _ b: Rect) -> Bool {
        abs(a.width - b.width) > feedbackTolerance || abs(a.height - b.height) > feedbackTolerance
    }

    // MARK: - Modifier drag

    /// Starts moving the window with the pointer and focuses it; the app never sees the click.
    mutating func beginMove(_ id: WindowID, at point: Point) -> [Effect] {
        guard pointer.move == nil, let window = movableWindow(id) else { return [] }
        let origin = window.lastObserved.origin
        pointer.move = WindowMove(
            window: id, grab: Point(x: point.x - origin.x, y: point.y - origin.y), size: window.lastObserved.size)
        focusHold = nil
        focusChanged(to: id)
        return [.focus(id)]
    }

    /// Moves the window to the pointer. A tiled window entering another tiled window's slot swaps leaves with it
    /// at once, so the other window takes the vacated slot while the moved one keeps following the pointer.
    mutating func dragMove(to point: Point) -> [Effect] {
        guard let move = pointer.move else { return [] }
        guard movableWindow(move.window) != nil else { return endMove(at: nil) }
        let effects = swapIntoSlot(move.window, under: point) ? reconcile() : []
        let frame = move.frame(at: point)
        state.windows[move.window]?.lastRequested = frame
        state.windows[move.window]?.frameWrite = .awaitingReadBack
        return effects + [.setFrame(move.window, frame, animated: false)]
    }

    /// Ends the move: a tiled window snaps into its (possibly new) slot, a floating one keeps the frame it was
    /// dropped at (its last moved frame when `point` is nil). A window that left the screen meanwhile (parked,
    /// minimized, WM-fullscreen) gets whatever the layout gives it.
    mutating func endMove(at point: Point?) -> [Effect] {
        guard let move = pointer.move else { return [] }
        pointer.move = nil
        let id = move.window
        guard let window = movableWindow(id), let monitor = state.managedMonitor?.monitor else {
            state.windows[id]?.lastRequested = nil
            return reconcile()
        }
        switch window.mode {
        case .tiled:
            if let point { _ = swapIntoSlot(id, under: point) }
            state.windows[id]?.lastRequested = nil
        case .floating:
            let frame = point.map(move.frame(at:)) ?? window.lastRequested ?? window.lastObserved
            state.windows[id]?.floatingFrame = UnitRect(frame, in: monitor.frame)
        }
        return reconcile()
    }

    /// The window when a modifier drag may move it: on screen on the active workspace and not WM-fullscreen.
    private func movableWindow(_ id: WindowID) -> ManagedWindow? {
        guard let window = state.windows[id], window.workspace == state.activeWorkspace, window.isLaidOut,
            !window.isWMFullscreen
        else { return nil }
        return window
    }

    /// Swaps a tiled window's leaf with the leaf whose slot holds `point`. Returns whether it swapped. A
    /// WM-fullscreen window covers every slot, so it never swaps.
    private mutating func swapIntoSlot(_ id: WindowID, under point: Point) -> Bool {
        guard state.windows[id]?.isWMFullscreen == false, let monitor = state.managedMonitor?.monitor,
            let active = state.activeWorkspace, var workspace = state.workspaces[active], workspace.tree.contains(id),
            let other = tiledFrames(of: workspace.tree, on: monitor).first(where: {
                $0.key != id && $0.value.contains(point)
            })?.key
        else { return false }
        workspace.tree.swap(id, other)
        state.workspaces[active] = workspace
        return true
    }
}
