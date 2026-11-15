import TileConfig
import TileCore

@MainActor public final class WMController {
    public init(
        windowSystem: WindowSystem, overlay: OverlayPresenting, shell: ShellRunning,
        hiddenStore: HiddenStateStoring, keymapSink: KeymapSink, config: TileConfig,
        logger: @escaping @Sendable (LogLevel, String) -> Void
    ) {
        fatalError("unimplemented")
    }

    /// Recovery, then adoption.
    public func start() { fatalError("unimplemented") }

    public func handle(_ event: WindowEvent) { fatalError("unimplemented") }

    public func perform(_ command: Command) { fatalError("unimplemented") }

    /// Keeps the previous config on failure.
    public func applyConfig(_ result: Result<TileConfig, ConfigErrorList>) { fatalError("unimplemented") }

    public var lastConfigError: ConfigErrorList? { fatalError("unimplemented") }

    public var onStatusChange: (@MainActor (ControllerStatus) -> Void)?

    public func setPaused(_ paused: Bool) { fatalError("unimplemented") }

    /// Synchronous restore + clear hidden file.
    public func shutdown() { fatalError("unimplemented") }
}
