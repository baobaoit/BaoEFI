import BaoEFIApplication
import BaoEFIDomain

/// Copying the EFI, and finding out which OpenCore it has.
extension AppModel {
    public func copy() async {
        guard case .start = screen, let selection else { return }
        let action = begin(.copying(.checking)), device = name(of: selection), start = ContinuousClock.now
        events.add(LogEvent(.copy, "\(device): copy started"))
        do {
            let copied = try await showingStages { try await useCases.copyEFI(selection, onStage: $0) }
            events.add(.copied(copied, device, took: .now - start))
            await reloadBackups()
            guard action == self.action else { return }
            await identify(copied)
        } catch {
            events.add(.failure(.copy, "\(device): copy", error))
            guard action == self.action else { return }
            screen = .start
            message = Texts.message(for: error)
        }
    }

    private func identify(_ copied: CopiedEFI, lookForNewReleases: Bool = false) async {
        let previous = screen
        let action = begin(.identifying(copied))
        do {
            let readiness = try await useCases.prepareOpenCore(for: copied.session.backup, lookForNewReleases: lookForNewReleases)
            guard action == self.action else { return }
            events.add(.identified(readiness))
            openCore[copied.session.backup.partition] = readiness.identification
            screen = .identified(Identified(copied: copied, readiness: readiness))
        } catch {
            guard action == self.action else { return }
            events.add(.failure(.openCore, "Looking for OpenCore", error))
            if case .identified = previous { screen = previous } else { screen = .start }
            message = Texts.message(for: error)
        }
    }

    /// After the version was not recognized, or ocvalidate could not be downloaded.
    public func tryAgain() async {
        guard case .identified(let identified) = screen, !identified.canContinue else { return }
        await identify(identified.copied, lookForNewReleases: identified.readiness == .notRecognized)
    }

    public func continueToEdit() async {
        guard case .identified(let identified) = screen, let build = identified.build else { return }
        let action = begin(.editing(Editing(session: identified.copied.session, openCore: build, warnings: identified.copied.warnings)))
        guard let folder = await useCases.preferences.folder(), action == self.action else { return }
        await chooseFolder(folder)
    }

    /// Ends the current work. The backup and the person's folder stay.
    public func discard() {
        switch screen {
        case .identifying, .identified, .editing, .reviewing:
            events.add(LogEvent(.edit, "Changes discarded"))
            goToStart()
        default: return
        }
    }
}

private extension OpenCoreReadiness {
    var identification: OpenCoreIdentification {
        switch self {
        case .ready(let build), .validatorUnavailable(let build, _): .identified(build)
        case .notInstalled: .notInstalled
        case .notRecognized: .notRecognized
        }
    }
}
