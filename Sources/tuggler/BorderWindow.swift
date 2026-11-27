import AppKit
import TugglerCore
import os

private let borderLogger = Logger(subsystem: "io.github.xvzc.tuggler", category: "border")

/// One reusable click-through window that draws a ring around the outside of the focused window, ordered
/// directly above it so windows in front of the focused one also cover its border.
@MainActor
final class BorderWindow: BorderPresenting {
    private let window: NSWindow
    private let dumpsOrder = ProcessInfo.processInfo.environment["TUGGLER_DEBUG_DUMP"] == "1"
    /// The last requested target, shown again when the active Space changes.
    private var target: BorderTarget?
    private var spaceObserver: NSObjectProtocol?
    /// Re-applies the last target while there is one. Apps raise their window some time after tuggler's last
    /// event (leaving the ring below it), and macOS can bring a window back on screen without any event
    /// tuggler observes (Show Desktop, a Space switch animation), so the ring would otherwise stay misplaced.
    private var watchdog: Timer?
    private static let watchdogInterval: TimeInterval = 0.2
    /// Just above normal windows and below floating panels. Used while the target is the frontmost normal
    /// window: some apps re-raise their window on every keystroke (Firefox), which puts it above a ring at the
    /// normal level, and its shadow then flickers over the ring until it is re-ordered.
    private static let aboveNormal = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1)

    init() {
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .normal
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        // Managed, stationary or no Spaces behaviour shows the ring in Mission Control. A transient window
        // floats along during a Space switch animation; it is hidden once the switch is reported.
        window.collectionBehavior = [.transient, .ignoresCycle]

        let content = NSView()
        content.wantsLayer = true
        content.layer?.cornerCurve = .continuous
        window.contentView = content

        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.showBorder(self?.target) }
        }
    }

    /// Re-orders the ring on every call: ordering above another process's window does not stick. While the
    /// target is the frontmost normal window the ring sits one level up instead, where its own raises cannot
    /// cover it; otherwise it is ordered directly above the target so windows in front still cover it.
    func showBorder(_ target: BorderTarget?) {
        self.target = target
        updateWatchdog()
        // A target in another Space (the user switched Spaces) or not on screen yet gets no ring.
        let isPressed = NSEvent.pressedMouseButtons & 1 != 0
        if !isPressed { draggedWindow = nil }
        let isAway = target.map { !Self.isAt($0) } ?? false
        if !isAway || target?.window != gaveUpWaitingFor { gaveUpWaitingFor = nil }
        if isPressed, isAway, let target { draggedWindow = target.window }
        guard let target, let primary = NSScreen.screens.first, Self.isOnScreen(target.window),
            draggedWindow != target.window, !isSystemGestureActive
        else {
            stopSettling()
            window.orderOut(nil)
            return
        }
        // The window is still on its way (a move animation, e.g. returning from Show Desktop or an app easing
        // tuggler's move): the ring waits, checking once per display refresh, and appears once it has arrived.
        guard !isAway || gaveUpWaitingFor == target.window else {
            window.orderOut(nil)
            startSettling(target)
            return
        }
        stopSettling()
        place(around: target.frame, style: target.style, primaryHeight: primary.frame.height)
        let ringID = WindowID(window.windowNumber)
        if normalWindowOrder().first(where: { $0 != ringID }) == target.window {
            window.level = Self.aboveNormal
            window.orderFrontRegardless()
        } else {
            window.level = .normal
            window.order(.above, relativeTo: Int(target.window))
        }
        if dumpsOrder { checkOrder(above: target.window) }
    }

    /// Hides the ring while a Dock trackpad swipe runs (it would otherwise ride along into Mission Control or
    /// the next Space) and shows it again once the swipe ends. A swipe whose end never arrives times out.
    func systemGesture(active: Bool) {
        gestureTimeout?.invalidate()
        gestureTimeout = nil
        if active {
            gestureTimeout = Timer.scheduledTimer(withTimeInterval: Self.gestureTimeoutInterval, repeats: false) {
                [weak self] _ in
                MainActor.assumeIsolated { self?.systemGesture(active: false) }
            }
        }
        guard active != isSystemGestureActive else { return }
        isSystemGestureActive = active
        showBorder(target)
    }

    private static let gestureTimeoutInterval: TimeInterval = 1
    private var isSystemGestureActive = false
    private var gestureTimeout: Timer?

    private func place(around frame: Rect, style: BorderStyle, primaryHeight: Double) {
        let width = style.width
        let outset = Rect(
            x: frame.minX - width, y: frame.minY - width, width: frame.width + 2 * width,
            height: frame.height + 2 * width)
        let appKitRect = ScreenGeometry.toAppKit(outset, primaryHeight: primaryHeight)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let layer = window.contentView?.layer {
            layer.borderWidth = width
            layer.cornerRadius = style.radius + width
            layer.borderColor = Self.cgColor(style.color)
        }
        window.setFrame(
            CGRect(x: appKitRect.minX, y: appKitRect.minY, width: appKitRect.width, height: appKitRect.height),
            display: true)
        CATransaction.commit()
    }

    private func updateWatchdog() {
        if target == nil {
            watchdog?.invalidate()
            watchdog = nil
        } else if watchdog == nil {
            watchdog = Timer.scheduledTimer(withTimeInterval: Self.watchdogInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.reapply() }
            }
        }
    }

    /// The periodic re-apply: shows, hides or re-orders the ring only when it is not where it should be, so an
    /// idle ring costs one window-list read per tick.
    private func reapply() {
        guard let target, !isSystemGestureActive else { return }
        let shouldShow = Self.isOnScreen(target.window)
        guard shouldShow == window.isVisible else { return showBorder(target) }
        guard shouldShow else { return }
        let ringID = WindowID(window.windowNumber)
        let order = normalWindowOrder()
        let isPlaced =
            order.first(where: { $0 != ringID }) == target.window
            ? window.level == Self.aboveNormal
            : window.level == .normal && order.firstIndex(of: ringID).map {
                order.indices.contains($0 + 1) && order[$0 + 1] == target.window
            } == true
        if !isPlaced { showBorder(target) }
    }

    /// The on-screen normal-level windows, front to back, including the ring when it is at the normal level.
    private func normalWindowOrder() -> [WindowID] {
        guard
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return [] }
        return list.compactMap { info in
            guard let number = info[kCGWindowNumber as String] as? WindowID,
                (info[kCGWindowLayer as String] as? Int) == 0
            else { return nil }
            return number
        }
    }

    /// The accent colour is resolved on each show so the ring follows accent colour changes.
    private static func cgColor(_ color: BorderColor) -> CGColor {
        switch color {
        case .accent:
            NSColor.controlAccentColor.cgColor
        case .rgba(let rgba):
            CGColor(srgbRed: rgba.red, green: rgba.green, blue: rgba.blue, alpha: rgba.alpha)
        }
    }

    /// Whether macOS is moving or resizing the window under the held button (a title-bar or edge drag): the
    /// window server already has it somewhere other than where tuggler knows it. tuggler only hears of such moves
    /// through AX reports about 50ms apart, so the ring is hidden from the first drag event instead of trailing
    /// behind; the core hides it too once the drag is reported, until the release.
    /// Whether the window server has the window where tuggler says it is. Not knowing counts as yes.
    private static func isAt(_ target: BorderTarget) -> Bool {
        guard let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, target.window) as? [[String: Any]],
            let dict = list.first?[kCGWindowBounds as String] as? NSDictionary,
            let bounds = CGRect(dictionaryRepresentation: dict)
        else { return true }
        let actual = Rect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: bounds.height)
        return actual.isApproximatelyEqual(to: target.frame, tolerance: arrivalTolerance)
    }

    /// Polls a window still moving into place once per display refresh, for at most `settleLimit`, after
    /// which the ring is shown regardless.
    private func startSettling(_ target: BorderTarget) {
        if settler != nil, settlingWindow == target.window { return }
        stopSettling()
        settlingWindow = target.window
        settleDeadline = Date().addingTimeInterval(Self.settleLimit)
        let link = window.displayLink(
            target: DisplayLinkProxy { [weak self] in self?.settleTick() }, selector: #selector(DisplayLinkProxy.fire))
        link.add(to: .main, forMode: .common)
        settler = link
    }

    private func settleTick() {
        guard let target, target.window == settlingWindow else { return stopSettling() }
        if Date() >= settleDeadline {
            // Never arrived (e.g. its window-server bounds differ from its AX frame for good): show it anyway.
            gaveUpWaitingFor = target.window
            stopSettling()
            showBorder(target)
        } else if Self.isAt(target) {
            showBorder(target)
        }
    }

    private func stopSettling() {
        settler?.invalidate()
        settler = nil
        settlingWindow = nil
    }

    private static let arrivalTolerance = 2.0
    private static let settleLimit: TimeInterval = 2
    private var settler: CADisplayLink?
    private var settlingWindow: WindowID?
    private var settleDeadline = Date.distantPast
    /// The window whose arrival timed out; its ring is shown where tuggler says it is until it is seen there.
    private var gaveUpWaitingFor: WindowID?
    /// The window seen away from tuggler's frame while the button is held, i.e. dragged by macOS. Its ring stays
    /// hidden until the button is released, also while the drag pauses and both agree on the frame again.
    private var draggedWindow: WindowID?

    private static func isOnScreen(_ id: WindowID) -> Bool {
        guard let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
            let info = list.first
        else { return false }
        return info[kCGWindowIsOnscreen as String] as? Bool ?? false
    }

    /// Debug aid for `TUGGLER_DEBUG_DUMP`: warns when the ring is not directly in front of its window among the
    /// normal-level windows.
    private func checkOrder(above targetID: WindowID) {
        guard
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return }
        let ringID = WindowID(window.windowNumber)
        let ordered = list.compactMap { info -> WindowID? in
            guard let number = info[kCGWindowNumber as String] as? WindowID,
                number == ringID || (info[kCGWindowLayer as String] as? Int) == 0
            else { return nil }
            return number
        }
        guard let ringIndex = ordered.firstIndex(of: ringID), let targetIndex = ordered.firstIndex(of: targetID)
        else {
            borderLogger.warning("border \(ringID) or window \(targetID) not in the on-screen window list")
            return
        }
        if ringIndex + 1 != targetIndex {
            borderLogger.warning(
                "border \(ringID) at index \(ringIndex) is not directly above window \(targetID) at index \(targetIndex)")
        }
    }
}

/// The display link's target: CADisplayLink needs an Objective-C selector, which `BorderWindow` does not have.
@MainActor
private final class DisplayLinkProxy: NSObject {
    private let action: @MainActor () -> Void

    init(_ action: @escaping @MainActor () -> Void) { self.action = action }

    @objc func fire() { action() }
}
