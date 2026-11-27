import AppKit
import TugglerCore
import TugglerRuntime

/// The status item and its menu. Holds only display state; actions are forwarded through closures.
@MainActor
final class MenuBarController {
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private let statusLine = NSMenuItem()
    private let configErrorLine = NSMenuItem()
    private let notesSeparator = NSMenuItem.separator()
    private let pauseItem = NSMenuItem()
    private let workspacesItem = NSMenuItem(title: "Workspaces", action: nil, keyEquivalent: "")
    private let workspacesMenu = NSMenu()

    private var noteItems: [NSMenuItem] = []
    private var status: ControllerStatus?

    private var permissionNote: String?
    private var configNote: String?
    private var inputMonitoringNote: String?
    private var secureInputNote: String?

    var onTogglePause: (@MainActor (_ paused: Bool) -> Void)?
    var onReload: (@MainActor () -> Void)?
    var onSelectWorkspace: (@MainActor (WorkspaceIndex) -> Void)?
    var onQuit: (@MainActor () -> Void)?

    init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        // macOS remembers where the user cmd-dragged the item under this name, across launches.
        statusItem.autosaveName = "io.github.xvzc.tuggler"
        statusLine.isEnabled = false
        configErrorLine.isEnabled = false

        pauseItem.target = self
        pauseItem.action = #selector(togglePause)
        let reloadItem = NSMenuItem(title: "Reload Config", action: #selector(reload), keyEquivalent: "")
        reloadItem.target = self
        let quitItem = NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "")
        quitItem.target = self

        workspacesMenu.autoenablesItems = false
        workspacesItem.submenu = workspacesMenu

        menu.autoenablesItems = false
        menu.items = [
            statusLine, configErrorLine, notesSeparator, .separator(), workspacesItem, .separator(), pauseItem,
            reloadItem, .separator(), quitItem,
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

    /// The widest of `texts` plus padding inside the badge.
    private static func badgeSize(fitting texts: [String]) -> NSSize {
        let widest = texts.map { ($0 as NSString).size(withAttributes: [.font: titleFont]).width }.max() ?? 0
        return NSSize(width: (widest + 10).rounded(.up), height: 16)
    }

    /// A rounded rectangle with the text cut out of it. A template image, so the menu bar tints it to match its
    /// own appearance: a light badge on a dark menu bar, a dark one on a light menu bar.
    private static func badge(_ text: String, size: NSSize) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
            let attributes: [NSAttributedString.Key: Any] = [.font: titleFont, .foregroundColor: NSColor.black]
            let textSize = (text as NSString).size(withAttributes: attributes)
            let origin = NSPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2)
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            (text as NSString).draw(at: origin, withAttributes: attributes)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static let titleFont: NSFont = {
        let base = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        guard let rounded = base.fontDescriptor.withDesign(.rounded) else { return base }
        return NSFont(descriptor: rounded, size: base.pointSize) ?? base
    }()

    private func refresh() {
        // Just the active workspace's display name (a dash before the first status) on a white badge, as wide
        // as the widest configured name so the menu bar does not shift when the workspace changes. A workspace
        // the config does not define shows its number.
        let names = status?.workspaceNames ?? [:]
        let title = status?.activeWorkspace.map { Self.displayName(of: $0, in: names) } ?? "–"
        let size = Self.badgeSize(fitting: Array(names.values) + [title])
        // The badge plus the button's usual side padding.
        statusItem.length = size.width + 8
        statusItem.button?.title = ""
        statusItem.button?.image = Self.badge(title, size: size)
        statusItem.button?.imagePosition = .imageOnly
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
        rebuildWorkspaces()
        pauseItem.title = (status?.paused ?? false) ? "Resume" : "Pause"
        pauseItem.isEnabled = status != nil
    }

    private static func statusText(_ status: ControllerStatus) -> String {
        if status.paused { return "Paused" }
        guard let workspace = status.activeWorkspace else { return "Active" }
        return "Active – \(displayName(of: workspace, in: status.workspaceNames))"
    }

    /// The configured name, or the number for a workspace the config does not define.
    private static func displayName(of workspace: WorkspaceIndex, in names: [WorkspaceIndex: String]) -> String {
        names[workspace] ?? String(workspace.rawValue)
    }

    /// One item per defined workspace in number order, the active one checked. Disabled while paused, like
    /// the key bindings.
    private func rebuildWorkspaces() {
        let names = status?.workspaceNames ?? [:]
        let isEnabled = status.map { !$0.paused } ?? false
        workspacesMenu.items = names.sorted { $0.key < $1.key }.map { workspace, name in
            let item = NSMenuItem(title: name, action: #selector(selectWorkspace(_:)), keyEquivalent: "")
            item.target = self
            item.tag = workspace.rawValue
            item.toolTip = "Workspace \(workspace.rawValue)"
            item.state = workspace == status?.activeWorkspace ? .on : .off
            item.isEnabled = isEnabled
            return item
        }
        workspacesItem.isEnabled = !names.isEmpty
    }

    private func rebuildNotes() {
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
    @objc private func selectWorkspace(_ sender: NSMenuItem) {
        guard let workspace = WorkspaceIndex(sender.tag) else { return }
        onSelectWorkspace?(workspace)
    }
    @objc private func quit() { onQuit?() }
}
