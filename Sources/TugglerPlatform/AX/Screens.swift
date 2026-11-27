import AppKit
import TugglerCore

/// The only place (besides the presel overlay) that converts between AppKit and CG/AX coordinates.
@MainActor
enum Screens {
    /// All screens in top-left-origin global coordinates. The main monitor is the menu-bar screen
    /// (`CGMainDisplayID`), not `NSScreen.main`.
    static func monitors() -> [Monitor] {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return [] }
        let primaryHeight = primary.frame.height
        let mainDisplayID = CGMainDisplayID()
        return screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            else { return nil }
            let displayID = number.uint32Value
            return Monitor(
                id: MonitorID(rawValue: displayID),
                frame: ScreenGeometry.fromAppKit(rect(screen.frame), primaryHeight: primaryHeight),
                visibleFrame: ScreenGeometry.fromAppKit(rect(screen.visibleFrame), primaryHeight: primaryHeight),
                isMain: displayID == mainDisplayID
            )
        }
    }

    private static func rect(_ r: CGRect) -> Rect {
        Rect(x: r.minX, y: r.minY, width: r.width, height: r.height)
    }
}
