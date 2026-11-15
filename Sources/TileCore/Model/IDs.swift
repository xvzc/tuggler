public typealias WindowID = UInt32      // CGWindowID
public typealias ProcessID = Int32      // pid_t

public struct MonitorID: Hashable, Sendable, Codable {
    public let rawValue: UInt32         // CGDirectDisplayID

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

public struct WorkspaceIndex: Hashable, Comparable, Sendable, Codable {
    public let rawValue: Int

    /// Accepts 1...10 only.
    public init?(_ value: Int) {
        guard (1...10).contains(value) else { return nil }
        rawValue = value
    }

    public static let all: [WorkspaceIndex] = (1...10).compactMap { WorkspaceIndex($0) }

    public static func < (lhs: WorkspaceIndex, rhs: WorkspaceIndex) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public enum Direction: String, CaseIterable, Sendable { case west, south, north, east }
