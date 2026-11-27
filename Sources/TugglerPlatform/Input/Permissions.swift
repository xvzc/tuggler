import ApplicationServices
import Foundation
import os

private let logger = Logger(subsystem: "io.github.xvzc.tuggler", category: "Permissions")

/// Accessibility trust check with prompt and polling.
@MainActor
public final class Permissions {
    private var pollTimer: Timer?

    public init() {}

    public var isAccessibilityTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system Accessibility prompt when not yet trusted and returns the current trust.
    @discardableResult
    public func requestAccessibility() -> Bool {
        // The literal is the value of `kAXTrustedCheckOptionPrompt`, whose global is not
        // concurrency-safe under Swift 6.
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Prompts once, then polls every second until trusted and calls `onGranted` once.
    /// Calls `onGranted` immediately when already trusted.
    public func waitForAccessibility(onGranted: @escaping @MainActor () -> Void) {
        cancelWaiting()
        if requestAccessibility() {
            onGranted()
            return
        }
        logger.info("Waiting for Accessibility permission")
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard AXIsProcessTrusted() else { return }
                self?.cancelWaiting()
                logger.info("Accessibility permission granted")
                onGranted()
            }
        }
    }

    public func cancelWaiting() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
