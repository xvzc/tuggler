import AppKit
import TileRuntime

/// The status item and its menu. Holds only display state; actions are forwarded through closures.
@MainActor
final class MenuBarController {
    private let statusItem: NSStatusItem
    private let statusLine = NSMenuItem()
    private let configErrorLine = NSMenuItem()
    private let notesSeparator = NSMenuItem.separator()
    private let pauseItem = NSMenuItem()

    private var noteItems: [NSMenuItem] = []
    private var status: ControllerStatus?

    private var permissionNote: String?
    private var configNote: String?
    private var inputMonitoringNote: String?
    private var secureInputNote: String?

    var onTogglePause: (@MainActor (_ paused: Bool) -> Void)?
    var onReload: (@MainActor () -> Void)?
    var onQuit: (@MainActor () -> Void)?

    init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusLine.isEnabled = false
        configErrorLine.isEnabled = false

        pauseItem.target = self
        pauseItem.action = #selector(togglePause)
        let reloadItem = NSMenuItem(title: "Reload Config", action: #selector(reload), keyEquivalent: "")
        reloadItem.target = self
        let quitItem = NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "")
        quitItem.target = self

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.items = [
            statusLine, configErrorLine, notesSeparator, .separator(), pauseItem, reloadItem, .separator(), quitItem,
        ]
        statusItem.menu = menu
        refresh()
    }

    func update(_ status: ControllerStatus) {
        self.status = status
        refresh()
    }

    func setPermissionNote(_ note: String?) {
        permissionNote = note
        refresh()
    }

    func setConfigNote(_ note: String?) {
        configNote = note
        refresh()
    }

    func setInputMonitoringNote(_ note: String?) {
        inputMonitoringNote = note
        refresh()
    }

    func setSecureInputNote(_ note: String?) {
        secureInputNote = note
        refresh()
    }

    private func refresh() {
        if let workspace = status?.activeWorkspace {
            statusItem.button?.title = "tile \(workspace.rawValue)"
        } else {
            statusItem.button?.title = "tile"
        }
        statusLine.title = status.map { Self.statusText($0) } ?? "Starting"

        if let error = status?.configError {
            configErrorLine.isHidden = false
            configErrorLine.title = "Config error: " + (error.split(separator: "\n").first.map(String.init) ?? error)
            configErrorLine.toolTip = error
        } else {
            configErrorLine.isHidden = true
            configErrorLine.toolTip = nil
        }

        rebuildNotes()
        pauseItem.title = (status?.paused ?? false) ? "Resume" : "Pause"
        pauseItem.isEnabled = status != nil
    }

    private static func statusText(_ status: ControllerStatus) -> String {
        if status.paused { return "Paused" }
        guard let workspace = status.activeWorkspace else { return "Active" }
        return "Active – workspace \(workspace.rawValue)"
    }

    private func rebuildNotes() {
        guard let menu = statusItem.menu else { return }
        for item in noteItems { menu.removeItem(item) }
        let notes = [permissionNote, configNote, inputMonitoringNote, secureInputNote].compactMap { $0 }
        noteItems = notes.map { note in
            let item = NSMenuItem(title: note, action: nil, keyEquivalent: "")
            item.isEnabled = false
            return item
        }
        let separatorIndex = menu.index(of: notesSeparator)
        for (offset, item) in noteItems.enumerated() {
            menu.insertItem(item, at: separatorIndex + offset)
        }
        notesSeparator.isHidden = noteItems.isEmpty
    }

    @objc private func togglePause() { onTogglePause?(!(status?.paused ?? false)) }
    @objc private func reload() { onReload?() }
    @objc private func quit() { onQuit?() }
}
