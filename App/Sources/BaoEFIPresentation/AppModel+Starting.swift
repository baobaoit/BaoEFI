import BaoEFIApplication
import BaoEFIDomain

/// How the app finds out at its start how the last write ended.
extension AppModel {
    /// Finds out how a write ended that was running when the app quit. Call this once, before anything else.
    public func launch() async {
        guard screen == .starting else { return }
        do {
            let pending = try await useCases.resumeWrite.pending()
            var next = Screen.start
            if let pending {
                let writing = Writing(pending)
                screen = .writing(writing)
                events.add(LogEvent(.warning, .write, "Looking up how the last write ended", backup: pending.backup.id))
                let resumed = try await showingStages { try await useCases.resumeWrite(pending, onStage: $0) }
                events.add(.ended(writing, resumed.outcome, device(of: pending.backup)))
                next = .finished(await finished(writing, resumed.outcome, wasResumed: true))
            }
            await useCases.endEdit.deleteLeftovers()
            screen = next
        } catch is UnreadableRecord {
            screen = .unsettled
            events.add(LogEvent(.error, .write, "It is not known how the last write ended"))
        } catch {
            screen = .start
            events.add(.failure(.write, "Looking up the last write", error))
            message = Texts.message(for: error)
        }
    }

    /// For a write that may have damaged an EFI, if the person knows that it did not.
    public func ignoreUnreadableRecord() async {
        guard case .unsettled = screen else { return }
        do {
            try await useCases.forgetDamage.ignoreUnreadableRecord()
            events.add(LogEvent(.warning, .write, "The unknown end of the last write was ignored"))
            goToStart()
        } catch {
            events.add(.failure(.write, "Ignoring the last write", error))
            message = Texts.message(for: error)
        }
    }
}
