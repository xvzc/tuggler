extension WMCore {
    /// Shows the workspace's parked windows again. Their frames are written by the following layout pass,
    /// because a cleared `lastRequested` always differs from the target.
    mutating func unparkWindows(of index: WorkspaceIndex, on monitor: Monitor) {
        for id in state.windows.keys.sorted() {
            guard var window = state.windows[id], window.workspace == index, window.isParkable,
                case .parked = window.visibility
            else { continue }
            if window.mode == .floating {
                let unit = window.floatingFrame ?? UnitRect(window.lastObserved, in: monitor.frame)
                let frame = Self.clamped(
                    unit.denormalized(in: monitor.frame), keepingVisible: Self.minimumVisibleFloating,
                    in: monitor.visibleFrame)
                window.floatingFrame = UnitRect(frame, in: monitor.frame)
            }
            window.visibility = .shown
            window.lastRequested = nil
            state.windows[id] = window
        }
    }

    /// Parks every on-screen window outside the active workspace and returns the position writes.
    /// With `reparking`, already parked windows get their park position recomputed and written again.
    mutating func parkWindows(outside active: WorkspaceIndex, reparking: Bool) -> [Effect] {
        guard let monitor = state.managedMonitor?.monitor else { return [] }
        let side = LayoutEngine.parkSide(for: monitor, among: state.monitors.values.map(\.monitor))
        var effects: [Effect] = []
        for id in state.windows.keys.sorted() {
            guard var window = state.windows[id], window.workspace != active, window.isParkable else { continue }
            let restore: Rect
            switch window.visibility {
            case .shown:
                restore = window.lastObserved
                // A WM-fullscreen window's observed frame is the fullscreen one, not its floating frame.
                if window.mode == .floating && !window.isWMFullscreen {
                    window.floatingFrame = UnitRect(restore, in: monitor.frame)
                }
            case .parked(_, let parkedRestore):
                guard reparking else { continue }
                restore = parkedRestore
            }
            let origin = LayoutEngine.parkedOrigin(
                for: restore, visibleFrame: monitor.visibleFrame, side: side, reveal: Self.parkReveal)
            window.visibility = .parked(origin: origin, restore: restore)
            window.lastRequested = nil
            state.windows[id] = window
            effects.append(.setPosition(id, origin))
        }
        return effects
    }

    /// The on-screen parts of the parked windows, as screen rects. A window an app clamped further on screen
    /// contributes its larger visible area.
    public var parkedRevealRects: [Rect] {
        guard let screen = state.managedMonitor?.monitor.frame else { return [] }
        return state.windows.keys.sorted().compactMap { id -> Rect? in
            guard let window = state.windows[id], case .parked(let origin, let restore) = window.visibility else {
                return nil
            }
            let left = max(origin.x, screen.minX)
            let top = max(origin.y, screen.minY)
            let right = min(origin.x + restore.width, screen.maxX)
            let bottom = min(origin.y + restore.height, screen.maxY)
            guard right > left, bottom > top else { return nil }
            return Rect(x: left, y: top, width: right - left, height: bottom - top)
        }
    }

    /// `.persistHidden` with the current parked set, or nothing when it did not change since the last one
    /// (unless `force`).
    mutating func persistHiddenEffects(force: Bool = false) -> [Effect] {
        let records = state.windows.keys.sorted().compactMap { id -> HiddenWindowRecord? in
            guard let window = state.windows[id], case .parked(let origin, let restore) = window.visibility else {
                return nil
            }
            return HiddenWindowRecord(
                windowID: id, pid: window.info.pid, bundleID: window.info.bundleID, parkedOrigin: origin,
                restoreFrame: restore)
        }
        guard force || records != persistedHidden else { return [] }
        persistedHidden = records
        return [.persistHidden(records)]
    }

    /// Unpark frames for every parked window: floating windows at their relative frame, others at their
    /// restore frame, both kept inside the visible frame.
    func restoreParkedEffects() -> [Effect] {
        guard let monitor = state.managedMonitor?.monitor else { return [] }
        return state.windows.keys.sorted().compactMap { id -> Effect? in
            guard let window = state.windows[id], case .parked(_, let restore) = window.visibility else {
                return nil
            }
            var frame = restore
            if window.mode == .floating, let unit = window.floatingFrame {
                frame = unit.denormalized(in: monitor.frame)
            }
            return .setFrame(id, Self.clamped(frame, inside: monitor.visibleFrame))
        }
    }

    /// Puts back windows a previous run left parked. A record applies only when its window still exists in
    /// the same process and still sits at the recorded parked origin; anything else was moved since and is
    /// left alone.
    mutating func recoverParked(_ records: [HiddenWindowRecord], current: [WindowInfo]) -> [Effect] {
        let visibleFrame = state.managedMonitor?.monitor.visibleFrame
        let currentByID = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var effects: [Effect] = []
        for record in records {
            guard let info = currentByID[record.windowID], info.pid == record.pid else { continue }
            guard abs(info.frame.minX - record.parkedOrigin.x) <= Self.feedbackTolerance,
                abs(info.frame.minY - record.parkedOrigin.y) <= Self.feedbackTolerance
            else {
                effects.append(.log(level: .info, "recovery skipped window \(record.windowID): moved since it was parked"))
                continue
            }
            let frame = visibleFrame.map { Self.clamped(record.restoreFrame, inside: $0) } ?? record.restoreFrame
            effects.append(.setFrame(record.windowID, frame))
            if var window = state.windows[record.windowID] {
                window.info.frame = frame
                window.lastObserved = frame
                window.reportedFrame = frame
                if window.mode == .floating {
                    window.lastRequested = frame
                    window.floatingFrame = state.managedMonitor.map { UnitRect(frame, in: $0.monitor.frame) }
                }
                state.windows[record.windowID] = window
            } else {
                recoveredFrames[record.windowID] = frame
            }
        }
        return effects
    }

    /// Records where a park write actually landed. Some apps clamp off-screen positions; the actual origin
    /// is what crash recovery later looks for.
    mutating func parkApplied(_ id: WindowID, requested: Rect, actual: Rect) -> [Effect] {
        guard let window = state.windows[id], case .parked(let origin, let restore) = window.visibility,
            Self.isClose(requested.origin, origin, tolerance: Self.feedbackTolerance),
            !Self.isClose(actual.origin, requested.origin, tolerance: Self.feedbackTolerance)
        else { return [] }
        state.windows[id]?.visibility = .parked(origin: actual.origin, restore: restore)
        guard clampLogged.insert(id).inserted else { return persistHiddenEffects() }
        let app = window.info.bundleID ?? window.info.appName ?? "pid \(window.info.pid)"
        let message =
            "clamped: \(app) window \(id) parked at (\(actual.minX), \(actual.minY)), "
            + "requested (\(requested.minX), \(requested.minY))"
        return [.log(level: .warning, message)] + persistHiddenEffects()
    }

    // MARK: - Geometry helpers

    static func isClose(_ a: Point, _ b: Point, tolerance: Double) -> Bool {
        abs(a.x - b.x) <= tolerance && abs(a.y - b.y) <= tolerance
    }

    /// The rect moved (and shrunk if needed) to lie fully inside `bounds`.
    static func clamped(_ rect: Rect, inside bounds: Rect) -> Rect {
        let width = min(rect.width, bounds.width)
        let height = min(rect.height, bounds.height)
        return Rect(
            x: min(max(rect.minX, bounds.minX), bounds.maxX - width),
            y: min(max(rect.minY, bounds.minY), bounds.maxY - height),
            width: width, height: height)
    }

    /// The rect moved so at least `minimum` points of it stay inside `bounds` horizontally and vertically,
    /// with its top edge never above `bounds`.
    static func clamped(_ rect: Rect, keepingVisible minimum: Double, in bounds: Rect) -> Rect {
        Rect(
            x: min(max(rect.minX, bounds.minX - rect.width + minimum), bounds.maxX - minimum),
            y: min(max(rect.minY, bounds.minY), bounds.maxY - minimum),
            width: rect.width, height: rect.height)
    }
}
