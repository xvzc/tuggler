extension WMCore {
    // MARK: - Classification (rules first, then heuristics)

    enum Classification: Equatable {
        case unmanaged
        case ignored
        case managed(WindowMode, WorkspaceIndex)
    }

    /// Rules are evaluated once, here; the first match wins. tuggler's own windows are never reported by the
    /// window system, so they need no check.
    func classify(_ info: WindowInfo) -> Classification {
        guard info.traits.role == "AXWindow" else { return .unmanaged }
        // Ordinary windows cannot sit in the menu bar strip. A window entirely inside it is a helper such as
        // the toolbar window a native fullscreen window creates; focusing it would enter that fullscreen space.
        if let visible = state.managedMonitor?.monitor.visibleFrame, info.frame.maxY <= visible.minY + 1 {
            return .ignored
        }
        let outcome = config.rules.outcome(bundleID: info.bundleID, title: info.title)
        if outcome?.ignore == true { return .ignored }
        let isFloating = outcome?.float ?? Self.prefersFloating(info.traits)
        let workspace = outcome?.workspace ?? state.activeWorkspace ?? WorkspaceIndex.all[0]
        return .managed(isFloating ? .floating : .tiled, workspace)
    }

    /// Dialogs, panels, fixed-size and modal windows float.
    static func prefersFloating(_ traits: WindowTraits) -> Bool {
        traits.subrole != "AXStandardWindow" || !traits.isSizeSettable
            || (!traits.hasFullscreenButton && !traits.hasZoomButton) || traits.isModal
    }

    // MARK: - Events

    mutating func monitorsChanged(_ monitors: [Monitor]) -> [Effect] {
        guard !monitors.isEmpty else {
            return [.log(level: .warning, "no monitors reported; keeping the previous monitor layout")]
        }
        // Observed frames are adopted against the monitor they were observed on.
        adoptObservedFrames()
        setMonitors(monitors)
        return reconcile(reassert: true)
    }

    /// Adopts windows in ascending WindowID order. Windows already known are skipped, so an enumeration
    /// overlapping with creation events is harmless. `areNew` tells created windows from enumerated ones.
    mutating func windowsAppeared(_ windows: [WindowInfo], areNew: Bool) -> [Effect] {
        var effects: [Effect] = []
        for info in windows.sorted(by: { $0.id < $1.id }) {
            guard state.windows[info.id] == nil, !state.ignored.contains(info.id) else { continue }
            switch classify(info) {
            case .unmanaged:
                state.ignored.insert(info.id)
            case .ignored:
                state.ignored.insert(info.id)
                effects.append(.log(level: .debug, "window \(info.id) (\(info.bundleID ?? "?")) ignored by rule"))
            case .managed(let mode, let workspace):
                manage(info, mode: mode, workspace: workspace, isNew: areNew)
            }
        }
        return effects + reconcile()
    }

    private mutating func manage(
        _ reported: WindowInfo, mode: WindowMode, workspace: WorkspaceIndex, isNew: Bool
    ) {
        var info = reported
        if let frame = recoveredFrames.removeValue(forKey: info.id) { info.frame = frame }
        var window = ManagedWindow(
            info: info, workspace: workspace, mode: mode, isMinimized: info.isMinimized,
            isNativeFullscreen: info.isNativeFullscreen, lastObserved: info.frame)
        if mode == .floating {
            // Floating windows keep the frame they appeared with.
            window.floatingFrame = state.managedMonitor.map { UnitRect(info.frame, in: $0.monitor.frame) }
            window.lastRequested = info.frame
        }
        state.windows[info.id] = window
        addToWorkspace(info.id, workspace)
        if workspace == state.activeWorkspace { focusHold = nil }
        if isNew && workspace != state.activeWorkspace { openedInBackground.insert(info.id) }
    }

    mutating func appTerminated(_ pid: ProcessID) -> [Effect] {
        let ids = state.windows.filter { $0.value.info.pid == pid }.keys
        guard !ids.isEmpty else { return [] }
        return unmanage(Set(ids))
    }

    mutating func windowDestroyed(_ id: WindowID) -> [Effect] {
        recoveredFrames[id] = nil
        if state.ignored.remove(id) != nil { return [] }
        guard state.windows[id] != nil else { return [] }
        return unmanage([id])
    }

    /// Forgets the windows. When one of them had focus on the active workspace, the window taking over its
    /// area gets focus, or tuggler itself when none is left.
    private mutating func unmanage(_ ids: Set<WindowID>) -> [Effect] {
        let lostFocus = state.focused.flatMap { ids.contains($0) ? state.windows[$0] : nil }
        for id in ids.sorted() { unmanage(id) }
        var effects = reconcile()
        if let lostFocus, let active = state.activeWorkspace, lostFocus.workspace == active {
            // Focus goes back to the window focused before (e.g. a chat window's main window), else to the
            // tiled window taking over the vacated area.
            let next =
                previouslyFocused(in: active)
                ?? successor(in: active, vacating: lostFocus.lastRequested ?? lostFocus.lastObserved)
            if let next {
                focusChanged(to: next)
                effects.append(.focus(next))
                // The successor may belong to a quitting app (e.g. Chrome's "Hold to quit" bubble), so its
                // focus report may never come while macOS activates an app on another workspace.
                focusHold = FocusHold()
            } else {
                effects.append(holdEmptyWorkspace())
            }
        }
        return effects
    }

    private mutating func unmanage(_ id: WindowID) {
        removeFromWorkspace(id)
        state.windows[id] = nil
        openedInBackground.remove(id)
        clampLogged.remove(id)
        if state.focused == id { state.focused = nil }
        if pointer.resizing == id { pointer.resizing = nil }
        if pointer.titleDragging == id { pointer.titleDragging = nil }
        if pointer.dropped == id { pointer.dropped = nil }
        if pointer.move?.window == id { pointer.move = nil }
    }

    /// An external focus change to a window on an inactive workspace switches to that workspace, except for
    /// a window still in `openedInBackground`: focus then goes back to the active workspace. While a focus
    /// hold is set, that window's focus is refused instead (focus goes back to the active workspace's
    /// focused window, or tuggler itself), and only a window of another app than the refused one is followed.
    mutating func windowFocused(_ id: WindowID?) -> [Effect] {
        guard let id, let window = state.windows[id] else {
            state.focused = nil
            focusHold = nil
            return []
        }
        if var hold = focusHold {
            if window.workspace != state.activeWorkspace,
                hold.refusedPID == nil || hold.refusedPID == window.info.pid
            {
                hold.refusedPID = window.info.pid
                focusHold = hold
                if let focused = state.focused, state.windows[focused]?.workspace == state.activeWorkspace {
                    return [.focus(focused)]
                }
                state.focused = nil
                return [.focusNone]
            }
            focusHold = nil
        }
        if openedInBackground.contains(id) { return refocusActiveWorkspace() }
        openedInBackground.removeAll()
        focusChanged(to: id)
        guard window.workspace != state.activeWorkspace, window.isParkable else { return [] }
        return switchWorkspace(to: window.workspace, emitFocus: false)
    }

    /// Focuses the focused window again when it is on screen on the active workspace, else the active
    /// workspace's focus candidate. Its focus report then clears `openedInBackground`.
    private mutating func refocusActiveWorkspace() -> [Effect] {
        guard let active = state.activeWorkspace else { return [] }
        var target: WindowID?
        if let focused = state.focused, let window = state.windows[focused], window.workspace == active,
            window.isLaidOut
        {
            target = focused
        } else {
            target = focusCandidate(in: active)
        }
        guard let target else { return [] }
        focusChanged(to: target)
        return [.focus(target)]
    }

    /// Minimized windows leave the tree and return to it when unminimized.
    mutating func windowMinimized(_ id: WindowID, _ isMinimized: Bool) -> [Effect] {
        guard let window = state.windows[id], window.isMinimized != isMinimized else { return [] }
        if isMinimized { removeFromTree(id) }
        state.windows[id]?.isMinimized = isMinimized
        state.windows[id]?.lastRequested = nil
        if !isMinimized { insertIntoTreeIfShown(id) }
        return switchToFocusedWindowsWorkspace(id) ?? reconcile()
    }

    /// Natively fullscreen windows leave the tree and return to it when they leave native fullscreen.
    mutating func windowNativeFullscreenChanged(_ id: WindowID, _ isFullscreen: Bool) -> [Effect] {
        guard let window = state.windows[id], window.isNativeFullscreen != isFullscreen else { return [] }
        if isFullscreen { removeFromTree(id) }
        state.windows[id]?.isNativeFullscreen = isFullscreen
        state.windows[id]?.lastRequested = nil
        if !isFullscreen { insertIntoTreeIfShown(id) }
        return switchToFocusedWindowsWorkspace(id) ?? reconcile()
    }

    /// A focused window coming back on screen (unminimized, out of native fullscreen) on an inactive
    /// workspace switches to that workspace rather than being parked. Its focus report may have arrived
    /// first and not switched, because the window could not be parked or shown at that time.
    private mutating func switchToFocusedWindowsWorkspace(_ id: WindowID) -> [Effect]? {
        guard state.focused == id, let window = state.windows[id], window.isParkable,
            window.workspace != state.activeWorkspace
        else { return nil }
        return switchWorkspace(to: window.workspace, emitFocus: false)
    }

    mutating func windowTitleChanged(_ id: WindowID, _ title: String) -> [Effect] {
        state.windows[id]?.info.title = title
        return []
    }

    /// Feedback suppression: reports matching our last request or the last observed frame are ignored.
    /// A real change to a floating window is adopted as its new frame; a laid-out window gets its target
    /// re-applied while its re-apply budget lasts. A window seen settled at its target gets its budget back,
    /// so every user drag snaps back while an app that keeps fighting the target is re-applied only once.
    /// While a floating window's own write awaits its read-back, its reports are ignored: a resize moves the
    /// window before sizing it, and that intermediate frame must not become its floating frame.
    /// A tiled window the user resizes with the mouse moves the dividers instead (see `followMouseResize`), one
    /// dragged by its title bar is left where the user puts it until the release (see `followTitleDrag`) and its
    /// reports trailing the drop are only recorded (see `PointerState.dropped`), and the reports of a window
    /// moved with a modifier drag are only recorded: it is where tuggler put it.
    mutating func windowFrameChanged(_ id: WindowID, _ frame: Rect) -> [Effect] {
        state.windows[id]?.reportedFrame = frame
        guard var window = state.windows[id], window.isLaidOut else { return [] }
        if pointer.move?.window == id || pointer.titleDragging == id {
            state.windows[id]?.lastObserved = frame
            return []
        }
        if let requested = window.lastRequested,
            requested.isApproximatelyEqual(to: frame, tolerance: Self.feedbackTolerance)
        {
            // The window is at its target, so a lost read-back no longer matters.
            state.windows[id]?.reapplyBudget = Self.reapplyBudget
            state.windows[id]?.frameWrite = .settled
            return []
        }
        if pointer.dropped == id {
            state.windows[id]?.lastObserved = frame
            return []
        }
        let isFreeFloating = window.mode == .floating && !window.isWMFullscreen
        if isFreeFloating && window.lastRequested != nil && window.frameWrite != .settled {
            // Recorded, not adopted: a reassert adopts it if the read-back never arrives.
            state.windows[id]?.lastObserved = frame
            return []
        }
        if window.lastObserved.isApproximatelyEqual(to: frame, tolerance: Self.feedbackTolerance) { return [] }
        if let effects = followMouseResize(id, to: frame) ?? followTitleDrag(id, to: frame) { return effects }
        window.lastObserved = frame
        if window.frameWrite == .awaitingReadBack { window.frameWrite = .changedSinceWrite }
        var effects: [Effect] = []
        if isFreeFloating {
            window.lastRequested = frame
            window.floatingFrame = state.managedMonitor.map { UnitRect(frame, in: $0.monitor.frame) }
        } else if let target = window.lastRequested, window.reapplyBudget > 0 {
            window.reapplyBudget -= 1
            window.frameWrite = .awaitingReadBack
            effects.append(.setFrame(id, target, animated: false))
        }
        state.windows[id] = window
        return effects
    }

    /// A write's read-back. For a shown window only the answer to the latest request counts, and only when no
    /// external change was reported after that write: it updates the observed frame, restores the re-apply
    /// budget when it landed at the target, and otherwise becomes a floating window's frame. For a parked
    /// window the actual park origin is recorded.
    mutating func frameApplied(_ id: WindowID, requested: Rect, actual: Rect?) -> [Effect] {
        guard let window = state.windows[id] else { return [] }
        guard let actual else {
            // A failed write gets no other read-back; reports for the window are trusted again.
            if window.visibility == .shown, let last = window.lastRequested,
                last.isApproximatelyEqual(to: requested, tolerance: Self.layoutTolerance)
            {
                state.windows[id]?.frameWrite = .settled
            }
            // A park that may not have happened is not followed by the resize meant for off screen.
            if case .parked = window.visibility { state.windows[id]?.resizeOnArrival = false }
            return [.log(level: .warning, "frame write failed for window \(id) (\(window.info.bundleID ?? "?"))")]
        }
        switch window.visibility {
        case .parked:
            return parkApplied(id, requested: requested, actual: actual)
        case .shown:
            guard var window = state.windows[id], let last = window.lastRequested,
                last.isApproximatelyEqual(to: requested, tolerance: Self.layoutTolerance)
            else { return [] }
            defer { state.windows[id] = window }
            let isStale = window.frameWrite == .changedSinceWrite
            window.frameWrite = .settled
            if isStale { return [] }
            window.lastObserved = actual
            window.reportedFrame = actual
            if actual.isApproximatelyEqual(to: last, tolerance: Self.feedbackTolerance) {
                window.reapplyBudget = Self.reapplyBudget
            } else if window.mode == .floating && !window.isWMFullscreen {
                window.lastRequested = actual
                window.floatingFrame = state.managedMonitor.map { UnitRect(actual, in: $0.monitor.frame) }
            }
            return []
        }
    }
}
