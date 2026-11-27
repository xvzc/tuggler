extension WMCore {
    // MARK: - Commands

    /// Makes `index` the active workspace. Its windows come back, the previous workspace's windows are
    /// parked, and its last focused window gets focus (emitted only when `emitFocus` is set; an external
    /// focus change has already focused it).
    mutating func switchWorkspace(to index: WorkspaceIndex, emitFocus: Bool) -> [Effect] {
        guard let monitorID = state.managedMonitor?.monitor.id, state.activeWorkspace != index,
            state.workspaces[index] != nil
        else { return [] }
        state.monitors[monitorID]?.activeWorkspace = index
        focusHold = nil
        openedInBackground = openedInBackground.filter { state.windows[$0]?.workspace != index }
        var effects = reconcile()
        let target = focusCandidate(in: index)
        state.focused = target
        if emitFocus {
            if let target { effects.append(.focus(target)) } else { effects.append(holdEmptyWorkspace()) }
        }
        return effects
    }

    /// Leaves nothing focused on the active workspace and asks for tuggler itself to be frontmost, so
    /// keystrokes cannot reach a window parked on another workspace.
    mutating func holdEmptyWorkspace() -> Effect {
        state.focused = nil
        focusHold = FocusHold()
        return .focusNone
    }

    /// Moves the focused window to `index` (parked there while it is inactive) and focuses the window that
    /// takes over its place (tuggler itself when none is left). With `follow`, switches to `index` instead and
    /// focuses the moved window there.
    mutating func send(to index: WorkspaceIndex, follow: Bool = false) -> [Effect] {
        guard let id = state.focused, let window = state.windows[id], window.workspace != index,
            state.workspaces[index] != nil
        else { return [] }
        let source = window.workspace
        let vacated = window.lastRequested ?? window.lastObserved
        removeFromWorkspace(id)
        state.focused = nil
        addToWorkspace(id, index)
        noteFocus(id, in: index)
        if follow && source == state.activeWorkspace { return switchWorkspace(to: index, emitFocus: true) }
        var effects = reconcile()
        if source == state.activeWorkspace {
            if let next = successor(in: source, vacating: vacated) {
                focusChanged(to: next)
                effects.append(.focus(next))
            } else {
                effects.append(holdEmptyWorkspace())
            }
        }
        return effects
    }

    // MARK: - Membership

    /// Places a managed window on a workspace: into its tree when tiled and laid out, otherwise into the
    /// floating list (floating) or nowhere until it returns (minimized or natively fullscreen tiled windows).
    mutating func addToWorkspace(_ id: WindowID, _ index: WorkspaceIndex) {
        guard let window = state.windows[id] else { return }
        state.windows[id]?.workspace = index
        switch window.mode {
        case .floating: state.workspaces[index]?.floating.append(id)
        case .tiled: insertIntoTreeIfShown(id)
        }
    }

    /// Takes a window out of its workspace entirely, forgetting it as that workspace's focus.
    mutating func removeFromWorkspace(_ id: WindowID) {
        guard let index = state.windows[id]?.workspace else { return }
        removeFromTree(id)
        state.workspaces[index]?.floating.removeAll { $0 == id }
        if state.workspaces[index]?.lastFocused == id { state.workspaces[index]?.lastFocused = nil }
        if state.workspaces[index]?.lastFocusedTiled == id { state.workspaces[index]?.lastFocusedTiled = nil }
        state.workspaces[index]?.focusHistory.removeAll { $0 == id }
    }

    /// Removes the window's leaf, cancelling a presel aimed at it.
    mutating func removeFromTree(_ id: WindowID) {
        guard let index = state.windows[id]?.workspace, var workspace = state.workspaces[index],
            workspace.tree.contains(id)
        else { return }
        workspace.tree.remove(id)
        if workspace.presel?.target == id { workspace.presel = nil }
        state.workspaces[index] = workspace
    }

    /// Inserts a tiled window that is neither minimized nor natively fullscreen into its workspace's tree,
    /// honouring and consuming the workspace's presel.
    mutating func insertIntoTreeIfShown(_ id: WindowID) {
        guard let window = state.windows[id], window.mode == .tiled, window.isParkable,
            var workspace = state.workspaces[window.workspace], !workspace.tree.contains(id)
        else { return }
        let frames = state.managedMonitor.map { tiledFrames(of: workspace.tree, on: $0.monitor) } ?? [:]
        let target = insertionTarget(in: workspace, frames: frames)
        let presel = workspace.presel.flatMap { workspace.tree.contains($0.target) ? $0 : nil }
        let plan = InsertionPolicy.plan(
            target: target, targetRect: target.flatMap { frames[$0] },
            depth: target.flatMap { workspace.tree.depth(of: $0) } ?? 0, scheme: config.layout.scheme,
            defaultRatio: config.layout.splitRatio, presel: presel)
        workspace.tree.insert(id, plan: plan)
        if presel != nil { workspace.presel = nil }
        state.workspaces[window.workspace] = workspace
    }

    /// The focused tiled leaf, else the workspace's last focused tiled leaf, else the largest leaf
    /// (the first in tree order among equals), else nil for an empty tree.
    private func insertionTarget(in workspace: Workspace, frames: [WindowID: Rect]) -> WindowID? {
        if let focused = state.focused, workspace.tree.contains(focused) { return focused }
        if let last = workspace.lastFocusedTiled, workspace.tree.contains(last) { return last }
        var largest: (id: WindowID, area: Double)?
        for id in workspace.tree.leaves {
            let area = frames[id].map { $0.width * $0.height } ?? 0
            if largest == nil || area > largest!.area { largest = (id, area) }
        }
        return largest?.id
    }

    // MARK: - Focus

    /// Records a focus change on the window's workspace.
    mutating func focusChanged(to id: WindowID) {
        guard let window = state.windows[id] else { return }
        state.focused = id
        noteFocus(id, in: window.workspace)
    }

    private mutating func noteFocus(_ id: WindowID, in index: WorkspaceIndex) {
        state.workspaces[index]?.lastFocused = id
        if state.workspaces[index]?.tree.contains(id) == true {
            state.workspaces[index]?.lastFocusedTiled = id
        }
        state.workspaces[index]?.focusHistory.removeAll { $0 == id }
        state.workspaces[index]?.focusHistory.append(id)
    }

    /// The window focused most recently before, among those still managed on the workspace and not minimized
    /// or natively fullscreen.
    func previouslyFocused(in index: WorkspaceIndex) -> WindowID? {
        state.workspaces[index]?.focusHistory.last { isValidFocusTarget($0, in: index) }
    }

    /// How recently each valid window of the workspace had focus; higher is more recent.
    func focusRecency(in index: WorkspaceIndex) -> [WindowID: Int] {
        let history = state.workspaces[index]?.focusHistory ?? []
        var recency: [WindowID: Int] = [:]
        for (order, id) in history.enumerated() where isValidFocusTarget(id, in: index) { recency[id] = order }
        return recency
    }

    private func isValidFocusTarget(_ id: WindowID, in index: WorkspaceIndex) -> Bool {
        guard let window = state.windows[id] else { return false }
        return window.workspace == index && window.isParkable
    }

    /// The window to focus when a workspace becomes active: its last focused window, else its first tiled
    /// leaf, else its most recently added floating window.
    func focusCandidate(in index: WorkspaceIndex) -> WindowID? {
        guard let workspace = state.workspaces[index] else { return nil }
        if let last = workspace.lastFocused, let window = state.windows[last], window.workspace == index,
            window.isParkable
        {
            return last
        }
        return workspace.tree.leaves.first ?? lastFocusableFloating(in: workspace)
    }

    /// The window that takes over a vacated area: the tiled window now overlapping it most (the first in
    /// tree order among equals), else the most recently added floating window.
    func successor(in index: WorkspaceIndex, vacating vacated: Rect) -> WindowID? {
        guard let workspace = state.workspaces[index] else { return nil }
        let frames = state.managedMonitor.map { tiledFrames(of: workspace.tree, on: $0.monitor) } ?? [:]
        var best: (id: WindowID, overlap: Double)?
        for id in workspace.tree.leaves {
            let overlap = frames[id].map { Self.overlapArea($0, vacated) } ?? 0
            if best == nil || overlap > best!.overlap { best = (id, overlap) }
        }
        return best?.id ?? lastFocusableFloating(in: workspace)
    }

    private func lastFocusableFloating(in workspace: Workspace) -> WindowID? {
        workspace.floating.last { state.windows[$0]?.isParkable == true }
    }

    private static func overlapArea(_ a: Rect, _ b: Rect) -> Double {
        max(0, min(a.maxX, b.maxX) - max(a.minX, b.minX)) * max(0, min(a.maxY, b.maxY) - max(a.minY, b.minY))
    }
}
