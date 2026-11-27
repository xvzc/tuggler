import AppKit
import Foundation
import TugglerConfig
import TugglerCore
import TugglerPlatform
import TugglerRuntime
import os

private let coreLogger = Logger(subsystem: "io.github.xvzc.tuggler", category: "core")

/// Composition root: builds the components, runs the startup sequence and owns termination.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let menu = MenuBarController()
    private let permissions = Permissions()
    private let secureInputMonitor = SecureInputMonitor()
    private var signalHandling: SignalHandling?

    private var windowSystem: AXWindowSystem?
    private var eventTap: EventTapService?
    private var configWatcher: ConfigWatcher?
    private var controller: WMController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        signalHandling = SignalHandling { [weak self] in
            self?.shutdown()
            exit(0)
        }
        menu.onTogglePause = { [weak self] paused in self?.controller?.setPaused(paused) }
        menu.onReload = { [weak self] in self?.reloadConfig() }
        menu.onSelectWorkspace = { [weak self] workspace in self?.controller?.perform(.workspace(workspace)) }
        menu.onQuit = { NSApp.terminate(nil) }

        menu.setPermissionNote("Waiting for Accessibility permission")
        permissions.waitForAccessibility { [weak self] in
            self?.menu.setPermissionNote(nil)
            self?.startWindowManager()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        shutdown()
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        shutdown()
    }

    /// Idempotent: restores parked windows and stops the platform services.
    private func shutdown() {
        permissions.cancelWaiting()
        secureInputMonitor.stop()
        configWatcher?.stop()
        controller?.shutdown()
        eventTap?.stop()
        windowSystem?.stop()
    }

    // MARK: - Startup

    private func startWindowManager() {
        let windowSystem = AXWindowSystem()
        let eventTap = EventTapService()
        let border = BorderWindow()
        let (config, startupError) = loadConfig()
        let controller = WMController(
            windowSystem: windowSystem, overlay: PreselOverlayWindow(), border: border, shell: ShellRunner(), inputSource: InputSourceSelector(),
            hiddenStore: HiddenStateStore(), keymapSink: eventTap,
            clickGuardSink: eventTap, windowDragSink: eventTap, config: config,
            logger: { level, message in Self.log(level, message) })
        self.windowSystem = windowSystem
        self.eventTap = eventTap
        self.controller = controller

        controller.onReloadRequested = { [weak self] in self?.reloadConfig() }
        controller.onStatusChange = { [menu] status in menu.update(status) }
        eventTap.onCommand = { [weak controller] command in controller?.perform(command) }
        eventTap.onPointer = { [weak controller] event in controller?.handle(event) }
        eventTap.onSystemGesture = { [weak border] active in border?.systemGesture(active: active) }
        if let startupError { controller.applyConfig(.failure(startupError)) }

        eventTap.start { [menu] needsInputMonitoring in
            menu.setInputMonitoringNote(needsInputMonitoring ? "Input Monitoring permission needed" : nil)
        }
        startConfigWatcher()
        controller.start()
        secureInputMonitor.start { [menu] enabled in
            menu.setSecureInputNote(enabled ? "Secure Input active – keybindings suspended" : nil)
        }
        if secureInputMonitor.isSecureInputEnabled {
            menu.setSecureInputNote("Secure Input active – keybindings suspended")
        }
    }

    private func startConfigWatcher() {
        let watcher = ConfigWatcher(fileURL: URL(fileURLWithPath: ConfigLoader.defaultPath)) { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.reloadConfig() } }
        }
        watcher.start()
        configWatcher = watcher
    }

    // MARK: - Config

    /// Missing file yields the defaults. An unreadable or invalid file also yields the defaults, plus the
    /// error to show.
    private func loadConfig() -> (config: TugglerConfig, error: ConfigErrorList?) {
        let contents: String
        do {
            contents = try String(contentsOfFile: ConfigLoader.defaultPath, encoding: .utf8)
        } catch CocoaError.fileReadNoSuchFile {
            menu.setConfigNote("No config file")
            return (ConfigLoader.defaults, nil)
        } catch {
            menu.setConfigNote(nil)
            let readError = ConfigError(path: ConfigLoader.defaultPath, message: error.localizedDescription)
            return (ConfigLoader.defaults, ConfigErrorList(errors: [readError]))
        }
        menu.setConfigNote(nil)
        switch ConfigLoader.load(contents: contents) {
        case .success(let config): return (config, nil)
        case .failure(let errors): return (ConfigLoader.defaults, errors)
        }
    }

    private func reloadConfig() {
        guard let controller else { return }
        let (config, error) = loadConfig()
        controller.applyConfig(error.map { .failure($0) } ?? .success(config))
    }

    nonisolated private static func log(_ level: LogLevel, _ message: String) {
        switch level {
        case .debug: coreLogger.debug("\(message, privacy: .public)")
        case .info: coreLogger.info("\(message, privacy: .public)")
        case .warning: coreLogger.warning("\(message, privacy: .public)")
        case .error: coreLogger.error("\(message, privacy: .public)")
        }
    }
}
