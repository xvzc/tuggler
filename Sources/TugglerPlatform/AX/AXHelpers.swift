import ApplicationServices
import TugglerCore
import os

let axLog = Logger(subsystem: "io.github.xvzc.tuggler", category: "ax")

// Attribute names without a public constant in the SDK.
let axFullScreenAttribute = "AXFullScreen"
let axModalAttribute = "AXModal"
let axEnhancedUserInterfaceAttribute = "AXEnhancedUserInterface"

extension WindowOp {
    var windowID: WindowID {
        switch self {
        case .setFrame(let id, _), .animateFrame(let id, _, _, _), .setPosition(let id, _), .animatePosition(let id, _, _, _),
            .setFrameThrough(let id, _, _),
            .focus(let id), .close(let id):
            id
        }
    }
}

/// Synchronous AX reads and writes. `AXUIElement` is not Sendable: call these only on the thread
/// that owns the element (its `AppConnection` thread).
extension AXUIElement {
    func copyAttribute(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value
    }

    func string(_ name: String) -> String? { copyAttribute(name) as? String }

    func bool(_ name: String) -> Bool? { (copyAttribute(name) as? NSNumber)?.boolValue }

    func element(_ name: String) -> AXUIElement? {
        guard let value = copyAttribute(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    /// nil when the read fails; an empty array when the attribute exists but is empty.
    func elements(_ name: String) -> [AXUIElement]? {
        guard let value = copyAttribute(name) as? [AnyObject] else { return nil }
        return value.compactMap { item in
            CFGetTypeID(item) == AXUIElementGetTypeID() ? unsafeDowncast(item, to: AXUIElement.self) : nil
        }
    }

    /// True only when the app no longer knows the element; a read failing for any other reason (e.g. a
    /// timeout) does not count.
    var isDestroyed: Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, kAXRoleAttribute as CFString, &value) == .invalidUIElement
    }

    func isSettable(_ name: String) -> Bool {
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(self, name as CFString, &settable) == .success else { return false }
        return settable.boolValue
    }

    var windowID: WindowID? {
        var id: CGWindowID = 0
        guard _AXUIElementGetWindow(self, &id) == .success, id != 0 else { return nil }
        return id
    }

    var position: Point? {
        guard let value = copyAttribute(kAXPositionAttribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cgPoint, &point) else { return nil }
        return Point(x: point.x, y: point.y)
    }

    var size: Size? {
        guard let value = copyAttribute(kAXSizeAttribute), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cgSize, &size) else { return nil }
        return Size(width: size.width, height: size.height)
    }

    var frame: Rect? {
        guard let position, let size else { return nil }
        return Rect(origin: position, size: size)
    }

    func setPosition(_ point: Point) -> AXError {
        var cg = CGPoint(x: point.x, y: point.y)
        guard let value = AXValueCreate(.cgPoint, &cg) else { return .failure }
        return AXUIElementSetAttributeValue(self, kAXPositionAttribute as CFString, value)
    }

    func setSize(_ size: Size) -> AXError {
        var cg = CGSize(width: size.width, height: size.height)
        guard let value = AXValueCreate(.cgSize, &cg) else { return .failure }
        return AXUIElementSetAttributeValue(self, kAXSizeAttribute as CFString, value)
    }

    func setBool(_ name: String, _ flag: Bool) -> AXError {
        AXUIElementSetAttributeValue(self, name as CFString, flag as CFBoolean)
    }

    func windowTraits() -> WindowTraits {
        WindowTraits(
            role: string(kAXRoleAttribute),
            subrole: string(kAXSubroleAttribute),
            isSizeSettable: isSettable(kAXSizeAttribute),
            hasFullscreenButton: element(kAXFullScreenButtonAttribute) != nil,
            hasZoomButton: element(kAXZoomButtonAttribute) != nil,
            isModal: bool(axModalAttribute) ?? false
        )
    }
}
