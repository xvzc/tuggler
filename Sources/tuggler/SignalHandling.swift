import Foundation

/// Turns SIGTERM, SIGINT and SIGHUP into a main-queue callback so shutdown can run synchronously.
@MainActor
final class SignalHandling {
    private static let handledSignals = [SIGTERM, SIGINT, SIGHUP]

    private var sources: [any DispatchSourceSignal] = []

    /// `onSignal` runs on the main queue.
    init(onSignal: @escaping @MainActor () -> Void) {
        for handled in Self.handledSignals {
            signal(handled, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: handled, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { onSignal() } }
            source.resume()
            sources.append(source)
        }
    }
}
