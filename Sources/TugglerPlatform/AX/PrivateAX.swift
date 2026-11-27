import ApplicationServices

/// Private HIServices call that maps an `AXUIElement` window to its `CGWindowID`.
/// Declared once here; it is the only private API tuggler uses.
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError
