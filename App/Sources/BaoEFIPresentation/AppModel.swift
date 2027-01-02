import BaoEFIApplication
import BaoEFIDomain
import Observation

/// The state of the window and everything that can be done in it. An action that does not
/// belong to the current screen does nothing.
@MainActor
@Observable
public final class AppModel {
    /// Nil until the drives have been listed.
    var drives: ConnectedDrives?
    /// The last attempt to list the drives failed. An older list may still be there.
    public internal(set) var cannotListDrives = false
    public internal(set) var isRefreshing = false
    public internal(set) var selection: PartitionID?
    /// Backups of the selected drive, newest first.
    public internal(set) var backups: [Backup] = []
    public internal(set) var totalBackupSize = 0
    public internal(set) var freeSpace: Int?
    var exporting: Backup?
    /// The OpenCore of each drive, as far as it has been looked at.
    var openCore: [PartitionID: OpenCoreIdentification] = [:]
    public internal(set) var screen = Screen.starting
    /// Something to tell the person once.
    public var message: String?

    /// What has happened, for the log window.
    public let events: LogBook
    let useCases: UseCases
    /// What was last logged about the drives. They are listed more often than they change.
    @ObservationIgnored var loggedDrives: LogEvent?
    /// Counts up with every new action, so that the result of an abandoned one is recognized.
    @ObservationIgnored var action = 0
    /// Counts up with every list of drives, so that one that arrives late is recognized.
    @ObservationIgnored var listing = 0
    /// Where to go back to from the question about restoring.
    @ObservationIgnored var screenBeforeQuestion = Screen.start
    /// The backup whose edited copy exists.
    @ObservationIgnored var edited: Backup?
    @ObservationIgnored private(set) var cleanUp: Task<Void, Never>?

    public init(useCases: UseCases) {
        self.useCases = useCases
        events = LogBook(useCases.events)
    }

    // MARK: Names for the log

    func device(of backup: Backup) -> String { name(of: backup.partition) }

    /// The drives may not have been listed yet, or this one is gone.
    func name(of id: PartitionID) -> String { partition(id)?.device ?? "EFI partition \(id)" }

    // MARK: Moving between screens

    func begin(_ screen: Screen) -> Int {
        action += 1
        self.screen = screen
        return action
    }

    func endEdit() {
        guard let backup = edited else { return }
        edited = nil
        cleanUp = Task { await useCases.endEdit(backup) }
    }

    func goToStart() {
        _ = begin(.start)
        endEdit()
        let usable = partitions?.entries.filter { $0.lock == nil }.map(\.partition.id) ?? []
        if let selection, !usable.contains(selection) { self.selection = usable.first }
        Task { await reloadBackups() }
    }

    /// Runs a copy or a write and shows each stage it reports, in order.
    func showingStages<Result: Sendable>(_ work: (@escaping StageHandler) async throws -> Result) async throws -> Result {
        let (stages, reporter) = AsyncStream.makeStream(of: Stage.self)
        let action = action
        let display = Task { for await stage in stages where action == self.action { show(stage) } }
        defer { reporter.finish() }
        let result = try await work { reporter.yield($0) }
        reporter.finish()
        await display.value
        return result
    }

    private func show(_ stage: Stage) {
        switch screen {
        case .copying: screen = .copying(stage)
        case .writing(var writing):
            writing.advance(to: stage)
            screen = .writing(writing)
        default: return
        }
    }
}
