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
            window.resizeOnArrival = false
            window.parkResizeRequested = nil
            window.lastRequested = nil
            state.windows[id] = window
        }
    }

    /// Parks every on-screen window outside the active workspace and returns the writes. Windows of an earlier
    /// workspace park on the left, those of a later one on the right; a parked window whose side changed with
    /// the active workspace jumps across. A tiled or WM-fullscreen window slides away at its current size and
    /// is resized to its slot in its workspace's layout once it has arrived (`parkApplied`), so it reappears
    /// at the right size; parked windows whose slot changed are resized at once. With `reparking`, every
    /// parked window gets its park position recomputed and written again.
    mutating func parkWindows(outside active: WorkspaceIndex, reparking: Bool) -> [Effect] {
        guard let monitor = state.managedMonitor?.monitor else { return [] }
        let monitors = state.monitors.values.map(\.monitor)
        var targets: [WorkspaceIndex: [WindowID: Rect]] = [:]
        var effects: [Effect] = []
        for id in state.windows.keys.sorted() {
            guard var window = state.windows[id], window.workspace != active, window.isParkable else { continue }
            let side = LayoutEngine.parkSide(for: window.workspace, active: active, on: monitor, among: monitors)
            if targets[window.workspace] == nil {
                targets[window.workspace] = layoutTargets(of: window.workspace, on: monitor)
            }
            // A free-floating window keeps its own frame.
            let target =
                window.mode == .floating && !window.isWMFullscreen ? nil : targets[window.workspace]?[id]
            switch window.visibility {
            case .shown:
                let current = window.lastObserved
                // A WM-fullscreen window's observed frame is the fullscreen one, not its floating frame.
                if window.mode == .floating && !window.isWMFullscreen {
                    window.floatingFrame = UnitRect(current, in: monitor.frame)
                }
                let origin = parkOrigin(for: current.size, side: side, on: monitor)
                window.visibility = .parked(origin: origin, restore: target ?? current)
                window.parkedSize = current.size
                window.resizeOnArrival = target.map { !Self.sameSize($0.size, current.size) } ?? false
                window.parkResizeRequested = nil
                window.lastRequested = nil
                effects.append(.setPosition(id, origin))
            case .parked(let parkedOrigin, let oldRestore):
                let restore = target ?? oldRestore
                // The side is read from where the window sits, since an app may have clamped its origin.
                let parkedSide: ParkSide =
                    parkedOrigin.x + window.parkedSize.width / 2 < monitor.visibleFrame.midX ? .left : .right
                let crossing = parkedSide != side
                let resize =
                    target != nil && !window.resizeOnArrival && !Self.sameSize(restore.size, window.parkedSize)
                    && !(window.parkResizeRequested.map { Self.sameSize($0, restore.size) } ?? false)
                if resize {
                    let frame = Rect(origin: parkOrigin(for: restore.size, side: side, on: monitor), size: restore.size)
                    window.visibility = .parked(origin: frame.origin, restore: restore)
                    window.parkResizeRequested = restore.size
                    effects.append(parkedResize(id, to: frame, from: window.parkedSize, on: monitor))
                } else if reparking || crossing {
                    // Already off screen: crossing to the other side jumps instead of sliding across the screen.
                    let origin = parkOrigin(for: window.parkedSize, side: side, on: monitor)
                    window.visibility = .parked(origin: origin, restore: restore)
                    effects.append(.setPosition(id, origin, animated: false))
                } else {
                    window.visibility = .parked(origin: parkedOrigin, restore: restore)
                }
            }
            state.windows[id] = window
        }
        return effects
    }

    private func parkOrigin(for size: Size, side: ParkSide, on monitor: Monitor) -> Point {
        LayoutEngine.parkedOrigin(
            for: Rect(origin: Point(x: 0, y: 0), size: size), visibleFrame: monitor.visibleFrame, side: side,
            reveal: Self.parkReveal)
    }

    /// The write resizing a parked window to `frame`. Only the bottom-right corner lets a window grow and shrink
    /// out of sight (its top-left origin stays put while its far edge moves off screen), so a window parked on
    /// the left is resized there and jumps back; AX cannot move and resize in one step. A right side shared
    /// with another monitor is not used.
    private func parkedResize(_ id: WindowID, to frame: Rect, from size: Size, on monitor: Monitor) -> Effect {
        let rightIsFree = LayoutEngine.isFree(.right, of: monitor, among: state.monitors.values.map(\.monitor))
        let through = rightIsFree ? parkOrigin(for: size, side: .right, on: monitor) : frame.origin
        return .setParkedFrame(id, frame, through: through)
    }

    static func sameSize(_ a: Size, _ b: Size) -> Bool {
        abs(a.width - b.width) <= layoutTolerance && abs(a.height - b.height) <= layoutTolerance
    }

    /// The on-screen parts of the parked windows, as screen rects. A window an app clamped further on screen
    /// contributes its larger visible area.
    public var parkedRevealRects: [Rect] {
        guard let screen = state.managedMonitor?.monitor.frame else { return [] }
        return state.windows.keys.sorted().compactMap { id -> Rect? in
            guard let window = state.windows[id], case .parked(let origin, _) = window.visibility else {
                return nil
            }
            let left = max(origin.x, screen.minX)
            let top = max(origin.y, screen.minY)
            let right = min(origin.x + window.parkedSize.width, screen.maxX)
            let bottom = min(origin.y + window.parkedSize.height, screen.maxY)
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
            return .setFrame(id, Self.clamped(frame, inside: monitor.visibleFrame), animated: false)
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
            effects.append(.setFrame(record.windowID, frame, animated: false))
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

    /// Records where and at what size a park write actually landed: some apps clamp off-screen positions, and
    /// the actual origin is what crash recovery later looks for. A window that has just arrived is then
    /// resized to its `restore` frame, off screen.
    mutating func parkApplied(_ id: WindowID, requested: Rect, actual: Rect) -> [Effect] {
        guard var window = state.windows[id], case .parked(let origin, let restore) = window.visibility,
            Self.isClose(requested.origin, origin, tolerance: Self.feedbackTolerance)
        else { return [] }
        window.parkedSize = actual.size
        var parkedOrigin = origin
        var effects: [Effect] = []
        if !Self.isClose(actual.origin, requested.origin, tolerance: Self.feedbackTolerance) {
            parkedOrigin = actual.origin
            if clampLogged.insert(id).inserted {
                let app = window.info.bundleID ?? window.info.appName ?? "pid \(window.info.pid)"
                effects.append(.log(level: .warning,
                    "clamped: \(app) window \(id) parked at (\(actual.minX), \(actual.minY)), "
                    + "requested (\(requested.minX), \(requested.minY))"))
            }
        }
        var resize: Effect?
        if window.resizeOnArrival {
            window.resizeOnArrival = false
            if !Self.sameSize(restore.size, actual.size), let managed = state.managedMonitor,
                let active = managed.activeWorkspace
            {
                let side = LayoutEngine.parkSide(
                    for: window.workspace, active: active, on: managed.monitor,
                    among: state.monitors.values.map(\.monitor))
                let frame = Rect(
                    origin: parkOrigin(for: restore.size, side: side, on: managed.monitor), size: restore.size)
                parkedOrigin = frame.origin
                window.parkResizeRequested = restore.size
                resize = parkedResize(id, to: frame, from: actual.size, on: managed.monitor)
            }
        }
        window.visibility = .parked(origin: parkedOrigin, restore: restore)
        state.windows[id] = window
        // The parked set is persisted before the resize moves the origin, as before any park write.
        return effects + persistHiddenEffects() + (resize.map { [$0] } ?? [])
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
