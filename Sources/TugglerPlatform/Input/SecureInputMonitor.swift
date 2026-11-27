import Carbon.HIToolbox
import Foundation
import os

private let logger = Logger(subsystem: "io.github.xvzc.tuggler", category: "SecureInput")

/// Polls `IsSecureEventInputEnabled()` every 2 seconds; while secure input is on, the event tap
/// receives no keystrokes.
@MainActor
public final class SecureInputMonitor {
    public private(set) var isSecureInputEnabled = false
    private var timer: Timer?

    public init() {}

    /// Calls `onChange` whenever the secure input state changes.
    public func start(onChange: @escaping @MainActor (Bool) -> Void) {
        timer?.invalidate()
        isSecureInputEnabled = IsSecureEventInputEnabled()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let current = IsSecureEventInputEnabled()
                guard current != self.isSecureInputEnabled else { return }
                self.isSecureInputEnabled = current
                logger.info("Secure Input \(current ? "enabled" : "disabled")")
                onChange(current)
            }
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }
}
