import CryptoKit
import Darwin
import Dispatch
import Foundation

/// Calls `onChange` (on a utility queue) when the content of the config file changes.
///
/// Watches the parent directory and the file itself, so editors that rename-save, write in place
/// or swap a symlink are all noticed, as is a config directory that is a symlink being re-pointed.
/// Nothing is created: while the directory is missing, it is polled every 5s until it appears.
///
/// All mutable state is confined to `queue`.
public final class ConfigWatcher: @unchecked Sendable {
    private static let debounce: DispatchTimeInterval = .milliseconds(200)
    private static let directoryPollInterval: DispatchTimeInterval = .seconds(5)

    private let fileURL: URL
    private let onChange: @Sendable () -> Void
    private let queue = DispatchQueue(label: "io.github.xvzc.tuggler.config-watcher", qos: .utility)

    private var started = false
    private var directorySource: DispatchSourceFileSystemObject?
    private var fileSource: DispatchSourceFileSystemObject?
    private var watchedDirectoryPath: String?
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
        startPolling()
        guard watchDirectory() else { return }
        watchFile()
    }

    private func detachSources() {
        directorySource?.cancel()
        directorySource = nil
        fileSource?.cancel()
        fileSource = nil
        watchedDirectoryPath = nil
    }

    private func detach() {
        pollTimer?.cancel()
        pollTimer = nil
        pendingCheck?.cancel()
        pendingCheck = nil
        detachSources()
    }

    /// The directory fd follows symlinks, so a config directory that is itself a symlink (for
    /// example one managed by home-manager) keeps being watched at its old target after the link
    /// is re-pointed. Re-attaches when the resolved path changed and returns whether it did.
    private func reattachIfDirectoryMoved() -> Bool {
        guard directorySource != nil, resolvedDirectoryPath() != watchedDirectoryPath else { return false }
        detachSources()
        attach()
        scheduleCheck()
        return true
    }

    private func resolvedDirectoryPath() -> String {
        directoryURL.resolvingSymlinksInPath().path
    }

    /// Returns false when the directory does not exist (or cannot be opened).
    private func watchDirectory() -> Bool {
        // Open the resolved path and record that same string, so a link re-pointed in between
        // is still detected as a move later.
        let resolvedPath = resolvedDirectoryPath()
        let descriptor = open(resolvedPath, O_EVTONLY)
        guard descriptor >= 0 else { return false }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: queue)
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else { return }
            if source.data.contains(.delete) || source.data.contains(.rename) {
                // The directory itself went away or was replaced: start over.
                self.detachSources()
                self.attach()
                self.scheduleCheck()
                return
            }
            if self.reattachIfDirectoryMoved() { return }
            // An entry changed: the file may have been replaced or re-linked, so re-open it.
            self.watchFile()
            self.scheduleCheck()
        }
        source.setCancelHandler { close(descriptor) }
        directorySource = source
        watchedDirectoryPath = resolvedPath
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

    /// Runs while started: waits for a missing directory to appear and notices a re-pointed
    /// directory symlink, which produces no event on the old target.
    private func startPolling() {
        guard pollTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(
            deadline: .now() + Self.directoryPollInterval, repeating: Self.directoryPollInterval)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            if self.directorySource == nil {
                self.attach()
                if self.directorySource != nil { self.scheduleCheck() }
            } else {
                _ = self.reattachIfDirectoryMoved()
            }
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
