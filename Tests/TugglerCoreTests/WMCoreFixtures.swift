@testable import TugglerCore

/// Shared fixtures for the WMCore tests: a 1440×900 main monitor with a 25pt menu bar, no gap and no
/// padding, so tiled frames are easy to state.
enum Fixture {
    static let frame = Rect(x: 0, y: 0, width: 1440, height: 900)
    static let visible = Rect(x: 0, y: 25, width: 1440, height: 875)
    /// Where a window of `width` from a workspace before the active one is parked on a lone monitor: the
    /// bottom-left corner, 1pt revealed.
    static func parkedOrigin(width: Double, in visible: Rect = visible) -> Point {
        Point(x: visible.minX - width + 1, y: visible.maxY - 1)
    }
    /// Where a window from a workspace after the active one is parked on a lone monitor: the bottom-right
    /// corner, 1pt revealed.
    static func parkedOriginRight(in visible: Rect = visible) -> Point {
        Point(x: visible.maxX - 1, y: visible.maxY - 1)
    }
    static let main = Monitor(id: MonitorID(rawValue: 1), frame: frame, visibleFrame: visible, isMain: true)

    static let ws1 = WorkspaceIndex(1)!
    static let ws2 = WorkspaceIndex(2)!
    static let ws3 = WorkspaceIndex(3)!

    static func layout(gap: Double = 0) -> LayoutSettings {
        LayoutSettings(
            scheme: .longestSide, splitRatio: 0.5, windowGap: gap,
            padding: Insets(top: 0, bottom: 0, left: 0, right: 0))
    }

    static func core(rules: [Rule] = [], monitors: [Monitor] = [main]) -> WMCore {
        WMCore(config: CoreConfig(layout: layout(), rules: RuleSet(rules: rules)), monitors: monitors)
    }

    static let standard = WindowTraits(
        role: "AXWindow", subrole: "AXStandardWindow", isSizeSettable: true, hasFullscreenButton: true,
        hasZoomButton: true, isModal: false)
    static let dialog = WindowTraits(
        role: "AXWindow", subrole: "AXDialog", isSizeSettable: true, hasFullscreenButton: false,
        hasZoomButton: false, isModal: false)

    static func window(
        _ id: WindowID, pid: ProcessID = 100, bundleID: String? = "com.example.app", title: String = "",
        frame: Rect = Rect(x: 100, y: 100, width: 400, height: 300), traits: WindowTraits = standard,
        minimized: Bool = false
    ) -> WindowInfo {
        WindowInfo(
            id: id, pid: pid, bundleID: bundleID, appName: nil, title: title, frame: frame, traits: traits,
            isMinimized: minimized, isNativeFullscreen: false)
    }

    static let left = Rect(x: 0, y: 25, width: 720, height: 875)
    static let right = Rect(x: 720, y: 25, width: 720, height: 875)

    /// Three settled tiled windows: 1 top left, 3 bottom left, 2 on the right (see `topLeft`,
    /// `bottomLeft`, `right`), with `focused` focused.
    static func threeWindows(focused: WindowID = 1, pids: [WindowID: ProcessID] = [:]) -> WMCore {
        var core = core()
        for id: WindowID in [1, 2, 3] {
            _ = core.settle(core.handle(.windowCreated(window(id, pid: pids[id] ?? 100))))
        }
        _ = core.handle(.windowFocused(focused))
        return core
    }

    static let topLeft = Rect(x: 0, y: 25, width: 720, height: 438)
    static let bottomLeft = Rect(x: 0, y: 463, width: 720, height: 437)
}

extension [Effect] {
    var setFrames: [WindowID: Rect] {
        var result: [WindowID: Rect] = [:]
        for case .setFrame(let id, let rect, _) in self { result[id] = rect }
        return result
    }

    var setPositions: [WindowID: Point] {
        var result: [WindowID: Point] = [:]
        for case .setPosition(let id, let point, _) in self { result[id] = point }
        return result
    }

    var setParkedFrames: [WindowID: Rect] {
        var result: [WindowID: Rect] = [:]
        for case .setParkedFrame(let id, let rect, _) in self { result[id] = rect }
        return result
    }

    var persisted: [HiddenWindowRecord]? {
        for case .persistHidden(let records) in self { return records }
        return nil
    }

    var focused: [WindowID] {
        compactMap { if case .focus(let id) = $0 { id } else { nil } }
    }

    var preselPreviews: [Rect?] {
        compactMap { if case .preselPreview(let rect) = $0 { rect } else { nil } }
    }

    var logs: [String] {
        compactMap { if case .log(_, let message) = $0 { message } else { nil } }
    }
}

extension WMCore {
    /// Feeds back what a well-behaved window system reports after applying the frame writes: each write
    /// lands exactly where requested. Returns the effects of those reports.
    mutating func settle(_ effects: [Effect]) -> [Effect] {
        var result: [Effect] = []
        for effect in effects {
            switch effect {
            case .setFrame(let id, let rect, _):
                result += handle(.frameApplied(id, requested: rect, actual: rect))
            case .setParkedFrame(let id, let rect, _):
                result += handle(.frameApplied(id, requested: rect, actual: rect))
            case .setPosition(let id, let point, _):
                let size = state.windows[id]?.parkedSize ?? Size(width: 0, height: 0)
                let rect = Rect(origin: point, size: size)
                result += handle(.frameApplied(id, requested: rect, actual: rect))
            default:
                break
            }
        }
        return result
    }

    func isParked(_ id: WindowID) -> Bool {
        if case .parked = state.windows[id]?.visibility { true } else { false }
    }
}
