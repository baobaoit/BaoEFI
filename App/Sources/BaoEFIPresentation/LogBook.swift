import BaoEFIApplication
import Observation

/// What the log window shows: everything the app has done, also before it was last closed.
@MainActor
@Observable
public final class LogBook {
    public struct Row: Identifiable, Hashable, Sendable {
        /// Stays the same when something is added. What was there before this start of the app is negative.
        public let id: Int
        public let entry: LogEntry
    }

    public enum Filter: Hashable, Sendable, CaseIterable {
        case all, warnings, errors
    }

    private var earlier: [LogEntry]?
    private var added: [LogEntry] = []
    private let log: any EventLog

    init(_ log: any EventLog) {
        self.log = log
    }

    public var path: String { log.path }

    public func add(_ event: LogEvent) {
        added.append(log.add(event))
    }

    /// Only the window needs the earlier ones, so they are read when it opens.
    public func load() async {
        if earlier == nil { earlier = await log.earlier() }
    }

    /// Newest first.
    public func rows(_ filter: Filter = .all, matching search: String = "") -> [Row] {
        let earlier = earlier ?? []
        let wanted = search.lowercased()
        return (earlier + added).enumerated().reversed().compactMap { index, entry in
            guard filter.includes(entry.event.level), wanted.isEmpty || entry.event.searchText.contains(wanted) else { return nil }
            return Row(id: index - earlier.count, entry: entry)
        }
    }
}

extension LogBook.Filter {
    func includes(_ level: LogEvent.Level) -> Bool {
        switch self {
        case .all: true
        case .warnings: level != .info
        case .errors: level == .error
        }
    }
}

private extension LogEvent {
    var searchText: String { ([area.rawValue, text] + details).joined(separator: "\n").lowercased() }
}
