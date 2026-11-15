public struct WindowTraits: Equatable, Sendable {
    public var role: String?
    public var subrole: String?
    public var isSizeSettable: Bool
    public var hasFullscreenButton: Bool
    public var hasZoomButton: Bool
    public var isModal: Bool

    public init(
        role: String?, subrole: String?, isSizeSettable: Bool,
        hasFullscreenButton: Bool, hasZoomButton: Bool, isModal: Bool
    ) {
        self.role = role
        self.subrole = subrole
        self.isSizeSettable = isSizeSettable
        self.hasFullscreenButton = hasFullscreenButton
        self.hasZoomButton = hasZoomButton
        self.isModal = isModal
    }
}

public struct WindowInfo: Equatable, Sendable {
    public var id: WindowID
    public var pid: ProcessID
    public var bundleID: String?
    public var appName: String?
    public var title: String
    public var frame: Rect
    public var traits: WindowTraits
    public var isMinimized: Bool
    public var isNativeFullscreen: Bool

    public init(
        id: WindowID, pid: ProcessID, bundleID: String?, appName: String?, title: String,
        frame: Rect, traits: WindowTraits, isMinimized: Bool, isNativeFullscreen: Bool
    ) {
        self.id = id
        self.pid = pid
        self.bundleID = bundleID
        self.appName = appName
        self.title = title
        self.frame = frame
        self.traits = traits
        self.isMinimized = isMinimized
        self.isNativeFullscreen = isNativeFullscreen
    }
}

public struct AppInfo: Equatable, Sendable {
    public var pid: ProcessID
    public var bundleID: String?
    public var name: String?

    public init(pid: ProcessID, bundleID: String?, name: String?) {
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
    }
}
