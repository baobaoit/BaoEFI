import BaoEFIApplication
import BaoEFIDomain
import Foundation
import Synchronization

/// The log of the app as a text file, readable without the app. An event is a line such as
///
///     2027-01-02 10:16:08 +0700 INFO  Write     disk0s1: Written and verified
///
/// Its details are in the lines below, with four spaces in front of them.
public final class EventLogFile: EventLog {
    private static let indent = "    ", backupPrefix = "Backup: "

    private let folders: AppFolders
    private let home: String
    /// A full file becomes the old one, and the old one before that is deleted.
    private let limit: Int
    private let now: @Sendable () -> Date
    /// How many events this start of the app has added. Also keeps writing and reading apart.
    private let added = Mutex(0)

    public convenience init(folders: AppFolders) {
        self.init(folders: folders, home: NSHomeDirectory())
    }

    init(folders: AppFolders, home: String, limit: Int = 1_000_000, now: @escaping @Sendable () -> Date = { Date() }) {
        self.folders = folders
        self.home = home
        self.limit = limit
        self.now = now
    }

    public var path: String { folders.events.path }

    public func add(_ event: LogEvent) -> LogEntry {
        let entry = LogEntry(time: Timestamp(secondsSince1970: Int(now().timeIntervalSince1970)), event: LogEvent(
            event.level, event.area, oneLine(event.text), details: event.details.map(oneLine), backup: event.backup
        ))
        let text = Data(Self.text(of: entry).utf8)
        added.withLock { added in
            if (try? append(text)) != nil { added += 1 }
        }
        return entry
    }

    public func earlier() async -> [LogEntry] {
        let (text, added) = added.withLock { (Self.contents(of: folders.oldEvents) + Self.contents(of: folders.events), $0) }
        return Self.entries(in: text).dropLast(added)
    }

    // MARK: File

    private func append(_ text: Data) throws {
        try folders.createRoot()
        let files = FileManager.default, file = folders.events
        if let size = try? files.attributesOfItem(atPath: file.path)[.size] as? Int, size + text.count > limit {
            try? files.removeItem(at: folders.oldEvents)
            try files.moveItem(at: file, to: folders.oldEvents)
        }
        if !files.fileExists(atPath: file.path) {
            guard files.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: text)
    }

    private static func contents(of file: URL) -> String {
        (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    // MARK: Text

    /// A line break would look like another event. The name of the person's home folder is nobody's business.
    private func oneLine(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        guard home.count > 1 else { return line }
        var result = "", rest = line[...]
        while let found = rest.range(of: home) {
            let next = rest[found.upperBound...].first
            // Not in the name of another folder that only begins like this one.
            let isWhole = next.map { !$0.isLetter && !$0.isNumber && !"-_.".contains($0) } ?? true
            result += rest[..<found.lowerBound] + (isWhole ? "~" : home)
            rest = rest[found.upperBound...]
        }
        return result + rest
    }

    private static func text(of entry: LogEntry) -> String {
        let event = entry.event
        let time = dateFormat().string(from: Date(timeIntervalSince1970: TimeInterval(entry.time.secondsSince1970)))
        let level = event.level.rawValue.padding(toLength: 5, withPad: " ", startingAt: 0), area = event.area.rawValue.padding(toLength: 9, withPad: " ", startingAt: 0)
        let more = event.details + (event.backup.map { [backupPrefix + $0] } ?? [])
        return (["\(time) \(level) \(area) \(event.text)"] + more.map { indent + $0 }).joined(separator: "\n") + "\n"
    }

    /// Lines that are not from this app, or were cut off by a power failure, are left out.
    private static func entries(in text: String) -> [LogEntry] {
        let format = dateFormat()
        var entries: [LogEntry] = []
        for line in text.split(whereSeparator: \.isNewline) {
            if line.hasPrefix(indent) {
                guard let last = entries.popLast() else { continue }
                entries.append(last.adding(line.dropFirst(indent.count), backupPrefix: backupPrefix))
                continue
            }
            let parts = line.split(separator: " ", maxSplits: 5, omittingEmptySubsequences: true)
            guard parts.count == 6, let time = format.date(from: parts[..<3].joined(separator: " ")),
                  let level = LogEvent.Level(rawValue: String(parts[3])), let area = LogEvent.Area(rawValue: String(parts[4])) else { continue }
            let event = LogEvent(level, area, String(parts[5].drop { $0 == " " }))
            entries.append(LogEntry(time: Timestamp(secondsSince1970: Int(time.timeIntervalSince1970)), event: event))
        }
        return entries
    }

    private static func dateFormat() -> DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return format
    }
}

private extension LogEntry {
    func adding(_ line: Substring, backupPrefix: String) -> LogEntry {
        let isBackup = line.hasPrefix(backupPrefix)
        return LogEntry(time: time, event: LogEvent(
            event.level, event.area, event.text, details: event.details + (isBackup ? [] : [String(line)]),
            backup: isBackup ? String(line.dropFirst(backupPrefix.count)) : event.backup
        ))
    }
}
