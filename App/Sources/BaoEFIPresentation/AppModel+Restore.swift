import BaoEFIApplication
import BaoEFIDomain

/// Restoring a backup, and what can be done about a damaged EFI.
extension AppModel {
    public func askToRestore(_ backup: Backup) async {
        guard canAskToRestore else { return }
        if case .askingToRestore = screen {} else { screenBeforeQuestion = screen }
        let isRepair = screenBeforeQuestion == .unsettled || unrepaired?.partition == backup.partition
        var question = RestoreQuestion(backup: backup, scope: isRepair ? .repair : .openCore)
        let action = begin(.askingToRestore(question))
        do {
            // The use case knows better than the screen before what has to be restored.
            switch try await useCases.restoreBackup.check(backup) {
            case .openCore(let target):
                question.scope = .openCore
                question.target = target
            case .repair, .wholePartition: question.scope = .repair
            }
            question.openCore = (try? await useCases.prepareOpenCore.identify(backup)) ?? .notRecognized
        } catch {
            events.add(.failure(.restore, "Checking a backup", error, backup: backup.id))
            question.problem = Texts.message(for: error)
        }
        if action == self.action { screen = .askingToRestore(question) }
    }

    public func cancelRestore() {
        guard case .askingToRestore = screen else { return }
        action += 1
        screen = screenBeforeQuestion
        if case .start = screen { goToStart() }
    }

    public func restore() async {
        guard case .askingToRestore(let question) = screen, question.canRestore else { return }
        await restore(question.backup, question.scope, question.target)
    }

    /// After the whole partition was restored: the same backup once more, but only `EFI/OC` and with the `Target` for this drive.
    public func setTarget() async {
        guard case .finished(let finished) = screen, finished.canSetTarget else { return }
        await askToRestore(finished.writing.backup)
    }

    /// Puts a damaged EFI back to the backup it was damaged with.
    public func repair() async {
        guard let damage else { return }
        await restore(damage.writing.backup, .repair)
    }

    private func restore(_ backup: Backup, _ scope: RestoreQuestion.Scope, _ target: RestoredTarget = .asInBackup) async {
        let origin = screen
        let (kind, useCaseScope): (Writing.Kind, RestoreBackup.Scope) = switch scope {
        case .openCore: (.restoreOpenCore, .openCore(target))
        case .wholePartition(let damaged): (.restore, .wholePartition(current: damaged.current))
        case .repair: (.repair, .repair)
        }
        let writing = Writing(backup: backup, kind: kind), device = device(of: backup)
        _ = begin(.writing(writing))
        events.add(.started(writing, device))
        do {
            let result = try await showingStages { try await useCases.restoreBackup(backup, useCaseScope, onStage: $0) }
            events.add(.ended(Writing(backup: result.write.backup, kind: kind, setsTarget: result.write.setsTarget), result.outcome, device))
            if result.outcome == .restored { openCore[backup.partition] = try? await useCases.prepareOpenCore.identify(backup) }
            // A damaged EFI stays damaged if nothing was written.
            if case .notWritten(let reason) = result.outcome, scope == .repair || reason == .cancelled {
                screen = origin
                if reason != .cancelled { message = Texts.title(of: result.outcome, kind) }
                if screenBeforeQuestion == .unsettled, let damage = result.write.damage {
                    screenBeforeQuestion = .finished(Finished(writing: Writing(result.write), outcome: damage, wasResumed: true, editing: nil))
                }
            } else {
                screen = .finished(await finished(Writing(backup: result.write.backup, kind: kind, setsTarget: result.write.setsTarget), result.outcome))
                endEdit()
            }
        } catch let damaged as RestoreBackup.WholePartitionDamaged {
            events.add(LogEvent(.error, .restore, "\(device): nothing was written, the whole partition is damaged", details: [Texts.name(of: damaged.finding)], backup: backup.id))
            guard case .askingToRestore(var question) = origin else { return screen = origin }
            question.scope = .wholePartition(damaged)
            screen = .askingToRestore(question)
        } catch {
            events.add(.failure(.restore, "\(device): restore", error, backup: backup.id))
            screen = origin
            message = Texts.message(for: error)
        }
        await reloadBackups()
    }

    func finished(_ writing: Writing, _ outcome: WriteOutcome, wasResumed: Bool = false) async -> Finished {
        var finished = Finished(writing: writing, outcome: outcome, wasResumed: wasResumed, editing: nil)
        if outcome == .restored, writing.kind != .restoreOpenCore { finished.unsuitedTarget = await useCases.restoreBackup.unsuitedTarget(after: writing.backup) }
        return finished
    }

    public var canGiveUpDrive: Bool {
        guard let damage, partitions != nil else { return false }
        return partition(damage.partition) == nil
    }

    /// For a damaged drive that is gone for good, so that it no longer blocks the others.
    public func giveUpDrive() async {
        guard canGiveUpDrive else { return }
        do {
            try await useCases.forgetDamage()
            events.add(LogEvent(.warning, .write, "A damaged drive that is not connected was given up"))
            goToStart()
            await chooseDrive()
        } catch {
            events.add(.failure(.write, "Giving up the drive", error))
            message = Texts.message(for: error)
        }
    }
}
