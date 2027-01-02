import BaoEFIDomain

/// Something that happened in the app, for the person to look up later.
/// It must never contain a serial number (US-14): people send their log to others.
public struct LogEvent: Hashable, Sendable {
    public enum Level: String, Hashable, Sendable {
        case info = "INFO", warning = "WARN", error = "ERROR"
    }

    public enum Area: String, Hashable, Sendable {
        case app = "App", drives = "Drives", copy = "Copy", openCore = "OpenCore", edit = "Edit", checks = "Checks", write = "Write", restore = "Restore", backups = "Backups"
    }

    public let level: Level
    public let area: Area
    /// One line.
    public let text: String
    /// Lines with more about it.
    public let details: [String]
    /// The id of the backup that a write used. The steps of the write are in its own log.
    public let backup: String?

    public init(_ level: Level, _ area: Area, _ text: String, details: [String] = [], backup: String? = nil) {
        self.level = level
        self.area = area
        self.text = text
        self.details = details
        self.backup = backup
    }

    public init(_ area: Area, _ text: String, details: [String] = [], backup: String? = nil) {
        self.init(.info, area, text, details: details, backup: backup)
    }
}

public struct LogEntry: Hashable, Sendable {
    public let time: Timestamp
    public let event: LogEvent

    public init(time: Timestamp, event: LogEvent) {
        self.time = time
        self.event = event
    }
}

/// Keeps the events after the app has quit.
public protocol EventLog: Sendable {
    /// Returns what was really stored. Not async, so that events keep their order and the last one
    /// before the app quits is not lost. Nothing in the app may fail because its log cannot be written.
    func add(_ event: LogEvent) -> LogEntry
    /// What was added before this start of the app, oldest first.
    func earlier() async -> [LogEntry]
    /// The file that new events go to.
    var path: String { get }
}
