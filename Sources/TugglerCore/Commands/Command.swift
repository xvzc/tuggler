public enum Command: Equatable, Sendable {
    case focus(Direction)
    case swap(Direction)
    case resize(Direction, delta: Double)          // fraction, e.g. 0.05; negative shrinks
    case presel(Direction, ratio: Double?)         // ratio = new window's share, 0.1...0.9
    case preselCancel
    case rotate(Rotation)
    case flip(FlipAxis)
    case balance
    case toggleFloat(size: Size?)                 // size: share of the visible frame, 0.1...1.0; centred
    case toggleFullscreen
    case close                                     // presses the focused window's close button
    case workspace(WorkspaceIndex)
    case sendToWorkspace(WorkspaceIndex, follow: Bool = false)  // follow: switch there, focus the window
    case exec(String)                              // /bin/sh -c
    case selectInputSource(String)                 // input source or input mode ID
    case reloadConfig
}
