import BaoEFIApplication
import BaoEFIDomain

/// The list of drives, and which of them is selected.
extension AppModel {
    public var partitions: PartitionList? { drives?.partitions }
    public var listedAt: Timestamp? { drives?.listedAt }
    public var selectedPartition: EFIPartition? { selection.flatMap(partition) }

    public func partition(_ id: PartitionID) -> EFIPartition? {
        partitions?.entries.first { $0.partition.id == id }?.partition
    }

    /// For the sidebar, such as "OpenCore 1.0.8 · disk0s1".
    public func subtitle(of partition: EFIPartition) -> String {
        guard let identification = openCore[partition.id] else { return partition.device }
        return "\(Texts.name(of: identification)) · \(partition.device)"
    }

    /// Keeps the list of drives up to date, for as long as the window is open.
    public func followPartitions() async {
        let changes = await useCases.listPartitions.changes()
        await listDrives()
        for await _ in changes { await listDrives() }
    }

    public var canRefresh: Bool { !isRefreshing && !isBusy }

    /// For the person, if the list does not look right.
    public func refresh() async {
        guard canRefresh else { return }
        await listDrives()
    }

    private func listDrives() async {
        listing += 1
        let listing = listing
        isRefreshing = true
        let found = try? await useCases.listPartitions()
        guard listing == self.listing else { return }
        isRefreshing = false
        cannotListDrives = found == nil
        let event = found.map { LogEvent.found($0.partitions) } ?? LogEvent(.error, .drives, "The drives could not be listed")
        if event != loggedDrives { events.add(event) }
        loggedDrives = event
        guard let found else { return }
        drives = found
        await chooseDrive()
    }

    /// Selects a usable drive if the selected one is gone. Work that has begun is not disturbed.
    func chooseDrive() async {
        let usable = partitions?.entries.filter { $0.lock == nil }.map(\.partition.id) ?? []
        if let damaged = unrepaired?.partition, usable.contains(damaged), damaged != selection {
            selection = damaged
            return await reloadBackups()
        }
        switch screen {
        case .start, .starting, .unsettled: break
        default: if selection != nil { return }
        }
        if let selection, usable.contains(selection) { return }
        selection = usable.first { $0 == backupInUse?.partition } ?? usable.first
        await reloadBackups()
    }

    // MARK: Sidebar

    public func select(_ id: PartitionID) {
        guard id != selection, canChooseDrive, partitions?.entries.contains(where: { $0.partition.id == id && $0.lock == nil }) == true else { return }
        selection = id
        backups = []
        guard work == .unsettled else { return goToStart() }
        _ = begin(.unsettled)
        Task { await reloadBackups() }
    }

    /// The selection as a list sees it.
    public var chosenDrive: PartitionID? {
        get { selection }
        set { if let newValue { select(newValue) } }
    }
}
