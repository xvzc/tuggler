import Foundation
import os
import TugglerCore

/// Persists the parked-window set as JSON so the next launch can restore windows after a crash.
@MainActor
public final class HiddenStateStore: HiddenStateStoring {
    private struct FileContents: Codable {
        var version: Int
        var records: [HiddenWindowRecord]
    }

    private static let currentVersion = 1
    private static let logger = Logger(subsystem: "io.github.xvzc.tuggler", category: "hidden-state")

    public static var defaultFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/tuggler/hidden-windows.json")
    }

    private let fileURL: URL

    public init(fileURL: URL = HiddenStateStore.defaultFileURL) {
        self.fileURL = fileURL
    }

    public func load() -> [HiddenWindowRecord] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        do {
            let data = try Data(contentsOf: fileURL)
            let contents = try JSONDecoder().decode(FileContents.self, from: data)
            guard contents.version == Self.currentVersion else {
                Self.logger.error("unsupported version \(contents.version, privacy: .public)")
                return []
            }
            return contents.records
        } catch {
            Self.logger.error("load failed: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    public func save(_ records: [HiddenWindowRecord]) {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(FileContents(version: Self.currentVersion, records: records))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            Self.logger.error("write failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    public func clear() {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch {
            Self.logger.error("remove failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
