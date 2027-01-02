import BaoEFIApplication
import BaoEFIDomain

/// The backups of the selected drive, as the sidebar shows them.
extension AppModel {
    public func reloadBackups() async {
        let selection = selection
        let loaded = selection == nil ? [] : (try? await useCases.manageBackups.backups(of: selection!)) ?? []
        totalBackupSize = (try? await useCases.manageBackups.totalSize()) ?? 0
        freeSpace = await useCases.manageBackups.freeSpace()
        // Another drive may have been chosen in the meantime.
        if selection == self.selection { backups = loaded }
    }

    public func mark(_ backup: Backup, knownGood: Bool) async {
        await managing(backup, knownGood ? "Marking as known good" : "Removing the known good mark") { _ = try await self.useCases.manageBackups.mark(backup, knownGood: knownGood) }
    }

    /// What the sidebar says below a backup.
    public func note(for backup: Backup) -> String? {
        if backup.id == exporting?.id { return "Exporting…" }
        if backup.id == backupBeforeEdit?.id { return "Before the current work" }
        return backup.isKnownGood ? "Known good" : nil
    }

    /// The state that the current edit started from. A backup that is being restored is not that.
    private var backupBeforeEdit: Backup? {
        switch work {
        case .writing(let writing) where writing.kind != .edit: nil
        case .finished(let finished) where finished.writing.kind != .edit: nil
        default: self.backup(of: work)
        }
    }

    /// Nil if the backup can be deleted.
    public func reasonNotToDelete(_ backup: Backup) -> String? {
        if !backup.canBeDeleted { return "Remove the Known Good mark first." }
        if backup.id == exporting?.id { return "This backup is being exported." }
        var inUse = [backupInUse]
        if case .askingToRestore(let question) = screen {
            inUse.append(self.backup(of: screenBeforeQuestion))
            if case .wholePartition(let damaged) = question.scope { inUse.append(damaged.current) }
        }
        return inUse.contains { $0?.id == backup.id } ? "You are working with this backup." : nil
    }

    public func delete(_ backup: Backup) async {
        guard reasonNotToDelete(backup) == nil else { return }
        await managing(backup, "Deleting a backup") { try await self.useCases.manageBackups.delete(backup) }
    }

    public var canExport: Bool { exporting == nil }

    public func export(_ backup: Backup, to folder: FolderPath) async {
        guard canExport else { return }
        exporting = backup
        await managing(backup, "Exporting to \(folder.path)") {
            defer { self.exporting = nil }
            try await self.useCases.manageBackups.export(backup, to: folder)
            self.message = "The backup was exported and compared with the original. If it is on another drive, eject that drive in Finder before you unplug it."
        }
    }

    private func managing(_ backup: Backup, _ what: String, _ work: () async throws -> Void) async {
        do {
            try await work()
            events.add(LogEvent(.backups, "\(what): done", backup: backup.id))
        } catch {
            events.add(.failure(.backups, what, error, backup: backup.id))
            message = Texts.message(for: error)
        }
        await reloadBackups()
    }
}
