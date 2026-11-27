import AppKit
import TugglerCore

/// One reusable click-through window that outlines where the next window would be placed.
@MainActor
final class PreselOverlayWindow: OverlayPresenting {
    private static let borderWidth: CGFloat = 2
    private static let fillAlpha: CGFloat = 0.25

    private let window: NSWindow

    init() {
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .floating
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false

        let content = NSView()
        content.wantsLayer = true
        window.contentView = content
    }

    func showPresel(_ rect: Rect?) {
        guard let rect, let primary = NSScreen.screens.first else {
            window.orderOut(nil)
            return
        }
        let appKitRect = ScreenGeometry.toAppKit(rect, primaryHeight: primary.frame.height)
        applyAccentColor()
        window.setFrame(
            CGRect(x: appKitRect.minX, y: appKitRect.minY, width: appKitRect.width, height: appKitRect.height),
            display: true)
        window.orderFrontRegardless()
    }

    /// Resolved on each show so the overlay follows accent color and appearance changes.
    private func applyAccentColor() {
        guard let layer = window.contentView?.layer else { return }
        let accent = NSColor.controlAccentColor
        layer.backgroundColor = accent.withAlphaComponent(Self.fillAlpha).cgColor
        layer.borderColor = accent.cgColor
        layer.borderWidth = Self.borderWidth
    }
}
