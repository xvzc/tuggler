import Foundation

// Kept apart from the Testing-based files: importing Foundation and Testing together needs the
// _Testing_Foundation overlay, which a Command Line Tools-only toolchain does not ship.

/// Contents of `examples/tuggler.toml`, located relative to this source file.
func exampleConfigContents(testFile: String = #filePath) throws -> String {
    let url = URL(fileURLWithPath: testFile)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("examples/tuggler.toml")
    return try String(contentsOf: url, encoding: .utf8)
}
