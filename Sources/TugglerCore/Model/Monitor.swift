public struct Monitor: Equatable, Sendable {
    public var id: MonitorID
    public var frame: Rect
    public var visibleFrame: Rect
    public var isMain: Bool

    public init(id: MonitorID, frame: Rect, visibleFrame: Rect, isMain: Bool) {
        self.id = id
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.isMain = isMain
    }
}
