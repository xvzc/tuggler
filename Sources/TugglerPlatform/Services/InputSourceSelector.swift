import Carbon
import os
import TugglerCore

/// Selects keyboard input sources through Text Input Sources Services for `input-source-select`.
@MainActor
public final class InputSourceSelector: InputSourceSelecting {
    private nonisolated static let logger = Logger(subsystem: "io.github.xvzc.tuggler", category: "input-source")

    public init() {}

    public func select(_ id: String) {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        // Enabled sources only: a disabled one cannot be selected.
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource],
            let source = list.first
        else {
            Self.logger.error("input-source-select: no enabled input source id=\(id, privacy: .public)")
            return
        }
        let status = TISSelectInputSource(source)
        if status != noErr {
            Self.logger.error(
                "input-source-select failed status=\(status, privacy: .public) id=\(id, privacy: .public)")
        }
    }
}
