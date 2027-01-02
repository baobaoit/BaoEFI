import BaoEFIApplication
import BaoEFIDomain

/// What the window can ask about the current screen, and what may be done in it.
extension AppModel {
    /// Whether to show `message`. Closing the alert forgets it.
    public var hasMessage: Bool {
        get { message != nil }
        set { if !newValue { message = nil } }
    }

    public var step: Step? {
        switch screen {
        case .starting, .unsettled, .askingToRestore: nil
        case .start, .copying, .identifying, .identified: .copy
        case .editing: .edit
        case .reviewing: .review
        case .writing(let writing): writing.kind == .edit ? .write : nil
        case .finished(let finished): finished.writing.kind == .edit ? .write : nil
        }
    }

    /// Quitting does not stop a write, but then nobody would see how it ends. It would cut off an export.
    public var canClose: Bool { reasonNotToClose == nil }

    private var reasonNotToClose: String? {
        if case .writing = screen { return "Wait until the write has finished before you close the app." }
        return exporting == nil ? nil : "Wait until the export has finished before you close the app."
    }

    /// Call this before closing the window or the app, and stay open if it returns false.
    public func askToClose() -> Bool {
        if let reasonNotToClose { message = reasonNotToClose }
        return canClose
    }

    /// Something is running that cannot be stopped.
    public var isBusy: Bool {
        switch screen {
        case .starting, .copying, .writing: true
        default: false
        }
    }

    /// Until a damaged EFI is repaired, only a restore leads away from the warning.
    var damage: Finished? {
        if case .finished(let finished) = screen, finished.outcome.mayBeDamaged { finished } else { nil }
    }

    public var canChooseDrive: Bool { !isBusy && unrepaired == nil }

    /// The damage, also while the person is choosing a backup to repair it with.
    var unrepaired: Finished? {
        if case .askingToRestore = screen, case .finished(let before) = screenBeforeQuestion, before.outcome.mayBeDamaged { before } else { damage }
    }

    /// Not while something is running whose result would get lost.
    public var canAskToRestore: Bool {
        switch screen {
        case .identifying: false
        case .editing(let editing): !editing.isReading
        default: !isBusy
        }
    }

    /// The backup of the current work.
    public var backupInUse: Backup? { backup(of: screen) }

    func backup(of screen: Screen) -> Backup? {
        switch screen {
        case .identifying(let copied): copied.session.backup
        case .identified(let identified): identified.copied.session.backup
        case .editing(let editing): editing.session.backup
        case .reviewing(let review): review.editing.session.backup
        case .writing(let writing): writing.backup
        case .finished(let finished): finished.outcome.mayBeDamaged || finished.canGoBackToEdit ? finished.writing.backup : nil
        case .askingToRestore(let question): question.backup
        case .starting, .unsettled, .start, .copying: nil
        }
    }

    /// The screen, or the one that the question whether to restore leads back to.
    var work: Screen { if case .askingToRestore = screen { screenBeforeQuestion } else { screen } }
}
