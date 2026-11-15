import CryptoKit
import Darwin
import Dispatch
import Foundation

/// Calls `onChange` (on a utility queue) when the content of the config file changes.
///
/// Watches the parent directory and the file itself, so editors that rename-save, write in place
/// or swap a symlink are all noticed. Nothing is created: while the directory is missing, it is
/// polled every 5s until it appears.
///
/// All mutable state is confined to `queue`.
public final class ConfigWatcher: @unchecked Sendable {
    private static let debounce: DispatchTimeInterval = .milliseconds(200)
    private static let directoryPollInterval: DispatchTimeInterval = .seconds(5)

    private let fileURL: URL
    private let onChange: @Sendable () -> Void
    private let queue = DispatchQueue(label: "io.github.xvzc.tile.config-watcher", qos: .utility)

    private var started = false
    private var directorySource: DispatchSourceFileSystemObject?
    private var fileSource: DispatchSourceFileSystemObject?
    private var pollTimer: DispatchSourceTimer?
    private var pendingCheck: DispatchWorkItem?
    private var lastHash: SHA256.Digest?

    public init(fileURL: URL, onChange: @escaping @Sendable () -> Void) {
        self.fileURL = fileURL
        self.onChange = onChange
    }

    public func start() {
        queue.async {
            guard !self.started else { return }
            self.started = true
            self.lastHash = self.currentHash()
            self.attach()
        }
    }

    public func stop() {
        queue.async {
            self.started = false
            self.detach()
        }
    }

    // MARK: - Queue-confined

    private var directoryURL: URL { fileURL.deletingLastPathComponent() }

    private func attach() {
        guard started else { return }
        guard watchDirectory() else {
            startPollingForDirectory()
            return
        }
        watchFile()
    }

    private func detach() {
        pollTimer?.cancel()
        pollTimer = nil
        pendingCheck?.cancel()
        pendingCheck = nil
        directorySource?.cancel()
        directorySource = nil
        fileSource?.cancel()
        fileSource = nil
    }

    /// Returns false when the directory does not exist (or cannot be opened).
    private func watchDirectory() -> Bool {
        let descriptor = open(directoryURL.path, O_EVTONLY)
        guard descriptor >= 0 else { return false }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: queue)
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else { return }
            if source.data.contains(.delete) || source.data.contains(.rename) {
                // The directory itself went away or was replaced: start over.
                self.detach()
                self.attach()
                self.scheduleCheck()
                return
            }
            // An entry changed: the file may have been replaced or re-linked, so re-open it.
            self.watchFile()
            self.scheduleCheck()
        }
        source.setCancelHandler { close(descriptor) }
        directorySource = source
        source.resume()
        return true
    }

    private func watchFile() {
        fileSource?.cancel()
        fileSource = nil
        let descriptor = open(fileURL.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .delete, .rename, .extend], queue: queue)
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else { return }
            if source.data.contains(.delete) || source.data.contains(.rename) {
                self.watchFile()
            }
            self.scheduleCheck()
        }
        source.setCancelHandler { close(descriptor) }
        fileSource = source
        source.resume()
    }

    private func startPollingForDirectory() {
        guard pollTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(
            deadline: .now() + Self.directoryPollInterval, repeating: Self.directoryPollInterval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: self.directoryURL.path, isDirectory: &isDirectory),
                isDirectory.boolValue
            else { return }
            self.pollTimer?.cancel()
            self.pollTimer = nil
            self.attach()
            self.scheduleCheck()
        }
        pollTimer = timer
        timer.resume()
    }

    private func scheduleCheck() {
        pendingCheck?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.reportIfContentChanged() }
        pendingCheck = item
        queue.asyncAfter(deadline: .now() + Self.debounce, execute: item)
    }

    private func reportIfContentChanged() {
        guard started else { return }
        let hash = currentHash()
        guard hash != lastHash else { return }
        lastHash = hash
        onChange()
    }

    /// nil when the file is missing or unreadable.
    private func currentHash() -> SHA256.Digest? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return SHA256.hash(data: data)
    }
}
