extension WMCore {
    // MARK: - Tiling commands
    //
    // Every command acts on the active workspace. Commands about the focused window do nothing unless that
    // window is on screen there; those that need a leaf (swap, resize, presel) also do nothing for a
    // floating focused window.

    /// Focuses the nearest tiled window in `direction`; nothing happens at an edge.
    mutating func focusNeighbor(_ direction: Direction) -> [Effect] {
        guard let id = activeFocused, let next = neighbor(of: id, toward: direction) else { return [] }
        focusChanged(to: next)
        return [.focus(next)]
    }

    /// Swaps the focused leaf with the nearest tiled window in `direction`. Focus stays on the moved window.
    mutating func swapWithNeighbor(_ direction: Direction) -> [Effect] {
        guard let id = activeFocusedLeaf, let active = state.activeWorkspace,
            let other = neighbor(of: id, toward: direction)
        else { return [] }
        state.workspaces[active]?.tree.swap(id, other)
        return reconcile()
    }

    /// Grows the focused leaf toward `direction` by `delta` (negative shrinks).
    mutating func resizeFocused(_ direction: Direction, delta: Double) -> [Effect] {
        guard let id = activeFocusedLeaf, let active = state.activeWorkspace,
            state.workspaces[active]?.tree.resize(id, toward: direction, delta: delta) == true
        else { return [] }
        return reconcile()
    }

    /// Preselects where the next window goes beside the focused leaf, replacing any earlier presel.
    mutating func preselFocused(_ direction: Direction, ratio: Double?) -> [Effect] {
        guard let id = activeFocusedLeaf, let active = state.activeWorkspace else { return [] }
        state.workspaces[active]?.presel = Presel(target: id, direction: direction, ratio: ratio)
        return reconcile()
    }

    mutating func cancelPresel() -> [Effect] {
        guard let active = state.activeWorkspace, state.workspaces[active]?.presel != nil else { return [] }
        state.workspaces[active]?.presel = nil
        return reconcile()
    }

    /// Applies a structural change (rotate, flip, balance) to the active workspace's whole tree.
    mutating func transformActiveTree(_ transform: (inout BSPTree) -> Void) -> [Effect] {
        guard let active = state.activeWorkspace, var workspace = state.workspaces[active] else { return [] }
        transform(&workspace.tree)
        state.workspaces[active] = workspace
        return reconcile()
    }

    /// Tiled → floating keeps the window where its leaf put it, or with `size` (shares of the visible
    /// frame) centres it in the visible frame at that size; floating → tiled re-inserts it with the
    /// normal policy, honouring the presel, and ignores `size`.
    mutating func toggleFloat(size: Size?) -> [Effect] {
        guard let id = activeFocused, let window = state.windows[id], let monitor = state.managedMonitor?.monitor
        else { return [] }
        switch window.mode {
        case .tiled:
            let leafFrame = state.workspaces[window.workspace].flatMap { tiledFrames(of: $0.tree, on: monitor)[id] }
            let frame = leafFrame ?? window.lastObserved
            removeFromTree(id)
            state.workspaces[window.workspace]?.floating.append(id)
            state.windows[id]?.mode = .floating
            if let size {
                let visible = monitor.visibleFrame
                let width = visible.width * size.width, height = visible.height * size.height
                let centred = Rect(
                    x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height)
                state.windows[id]?.floatingFrame = UnitRect(centred, in: monitor.frame)
            } else {
                state.windows[id]?.floatingFrame = UnitRect(frame, in: monitor.frame)
                // The window already sits at its leaf frame, so it needs no write, unless it is WM-fullscreen.
                if !window.isWMFullscreen { state.windows[id]?.lastRequested = frame }
            }
        case .floating:
            state.workspaces[window.workspace]?.floating.removeAll { $0 == id }
            state.windows[id]?.mode = .tiled
            insertIntoTreeIfShown(id)
        }
        focusChanged(to: id)
        return reconcile() + [.focus(id)]
    }

    /// WM fullscreen covers the visible frame; a tiled window keeps its leaf, so the others stay in place.
    mutating func toggleFullscreen() -> [Effect] {
        guard let id = activeFocused else { return [] }
        state.windows[id]?.isWMFullscreen.toggle()
        return reconcile() + [.focus(id)]
    }

    // MARK: - Helpers

    /// The focused window when it is on screen on the active workspace.
    private var activeFocused: WindowID? {
        guard let id = state.focused, let window = state.windows[id], window.workspace == state.activeWorkspace,
            window.isLaidOut
        else { return nil }
        return id
    }

    /// The focused window when it is a leaf of the active workspace's tree.
    private var activeFocusedLeaf: WindowID? {
        guard let id = activeFocused, let active = state.activeWorkspace,
            state.workspaces[active]?.tree.contains(id) == true
        else { return nil }
        return id
    }

    /// The tiled window of the active workspace nearest to `id` in `direction`, preferring the one focused most
    /// recently among those adjacent on that side. A tiled window is measured
    /// from its leaf (even when WM-fullscreen), a floating one from its own frame.
    private func neighbor(of id: WindowID, toward direction: Direction) -> WindowID? {
        guard let monitor = state.managedMonitor?.monitor, let active = state.activeWorkspace,
            let workspace = state.workspaces[active], let window = state.windows[id]
        else { return nil }
        var candidates = tiledFrames(of: workspace.tree, on: monitor)
        let source: Rect?
        switch window.mode {
        case .tiled: source = candidates[id]
        case .floating: source = window.floatingFrame?.denormalized(in: monitor.frame) ?? window.lastObserved
        }
        candidates[id] = nil
        guard let source else { return nil }
        return LayoutEngine.neighbor(
            from: source, direction: direction, candidates: candidates, recency: focusRecency(in: active))
    }
}
