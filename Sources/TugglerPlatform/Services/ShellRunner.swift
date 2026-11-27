import Foundation
import os
import TugglerCore

/// Runs `exec` commands through `/bin/sh -c` with the environment tuggler inherited from launchd.
/// The child is not awaited; a non-zero exit is only logged.
@MainActor
public final class ShellRunner: ShellRunning {
    private nonisolated static let logger = Logger(subsystem: "io.github.xvzc.tuggler", category: "shell")

    public init() {}

    public func run(_ command: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { finished in
            guard finished.terminationStatus != 0 else { return }
            Self.logger.error(
                "exec failed status=\(finished.terminationStatus, privacy: .public) command=\(command, privacy: .public)"
            )
        }
        do {
            try process.run()
        } catch {
            Self.logger.error(
                "exec could not start: \(error.localizedDescription, privacy: .public) command=\(command, privacy: .public)"
            )
        }
    }
}
