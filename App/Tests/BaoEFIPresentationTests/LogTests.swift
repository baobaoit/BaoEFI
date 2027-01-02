import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFIPresentation
@testable import BaoEFITestSupport
import Testing

@MainActor
private extension TestApp {
    /// Oldest first.
    var log: [LogEvent] { model.events.rows().reversed().map(\.entry.event) }
    var lines: [String] { log.map { "\($0.level.rawValue) \($0.area.rawValue): \($0.text)" } }
    /// Everything that gets into the file.
    var everything: String { log.map { ([$0.text] + $0.details).joined(separator: "\n") }.joined(separator: "\n") }
}

@MainActor
@Suite("T8.2 What the app logs")
struct EventTests {
    @Test("The whole way")
    func wholeWay() async {
        let app = await TestApp()
        await app.go(to: .written)
        #expect(app.lines == [
            "INFO Drives: Found 2 EFI partitions: disk0s1, disk4s1",
            "INFO Copy: disk0s1: copy started",
            "INFO Copy: disk0s1: copied, both reads are the same",
            "INFO OpenCore: Found OpenCore 1.0.8 RELEASE, ocvalidate is ready",
            "INFO Edit: Folder read: 2 changes",
            "INFO Checks: All checks passed",
            "INFO Write: disk0s1: write started",
            "INFO Write: disk0s1: Written and verified",
        ])
        #expect(app.log[0].details == ["disk0s1: Internal SSD, internal", "disk4s1: USB Drive, USB"])
        #expect(app.log[4].details.starts(with: ["/Users/me/OC", "Replace config.plist", "Update Kexts/Lilu.kext"]))
        #expect(app.log[7].backup == "draft")
    }

    @Test("How a write ended", arguments: [
        (WriteOutcome.notWritten(.cancelled), LogEvent.Level.info), (.notWritten(.changed), .error), (.notWritten(.refused("Why.")), .error),
        (.rolledBack, .error), (.damaged, .error), (.interrupted, .error),
    ])
    func outcome(outcome: WriteOutcome, level: LogEvent.Level) async throws {
        let app = await TestApp()
        await app.mac.set { $0.outcome = outcome }
        await app.go(to: .written)
        let last = try #require(app.log.last)
        #expect(last.level == level)
        #expect(last.area == .write)
        #expect(last.text == "disk0s1: \(Texts.title(of: outcome, .edit))")
        #expect(last.details.isEmpty == (level == .info))
        if outcome == .notWritten(.refused("Why.")) { #expect(last.details == ["Nothing was written. Why."]) }
    }

    @Test("A copy that failed leaves a trace, a closed password dialog is not an error")
    func copyFails() async {
        let app = await TestApp()
        await app.go(to: .start)
        await app.mac.set { $0.copyFailure = .unstableReads }
        await app.model.copy()
        #expect(app.lines.last == "ERROR Copy: disk0s1: copy: failed")
        #expect(app.log.last?.details == [app.model.message ?? ""])
        await app.mac.set { $0.copyFailure = .cancelled }
        await app.model.copy()
        #expect(app.lines.last == "INFO Copy: disk0s1: copy: cancelled")
    }

    @Test("A download that failed, and OpenCore that is not known")
    func openCore() async {
        let offline = await TestApp()
        await offline.mac.set { $0.downloadFailure = .offline }
        await offline.go(to: .identified)
        #expect(offline.lines.last == "ERROR OpenCore: ocvalidate 1.0.8 could not be downloaded")
        #expect(offline.log.last?.details == [Texts.text(for: .offline)])
        let unknown = await TestApp()
        await unknown.mac.set { $0.efi["OpenCore.efi"] = "77" }
        await unknown.go(to: .identified)
        #expect(unknown.lines.last == "WARN OpenCore: OpenCore not recognized")
    }

    @Test("Problems that the checks found, and a folder that cannot be read")
    func problems() async {
        let app = await TestApp()
        await app.mac.set { $0.messages = ["Lilu.kext is wrong"] }
        await app.go(to: .edited)
        #expect(app.lines.last == "ERROR Checks: 1 problem found")
        #expect(app.log.last?.details == ["ocvalidate: Lilu.kext is wrong"])
        await app.mac.set { $0.unreadableFolder = UnreadableFolder(.noConfigPlist) }
        await app.model.reload()
        #expect(app.lines.last == "ERROR Edit: Reading /Users/me/OC: failed")
        #expect(app.log.last?.details.first?.hasPrefix("There is no config.plist") == true)
    }

    @Test("Restoring, and the backups")
    func restore() async {
        let app = await TestApp()
        await app.mac.set { $0.saved = [.sample(), .sample(id: "good")]; $0.outcome = .written }
        await app.go(to: .start)
        await app.model.askToRestore(.sample())
        await app.model.restore()
        #expect(app.lines.suffix(2) == ["INFO Restore: disk0s1: restore of EFI/OC started", "INFO Restore: disk0s1: EFI/OC restored and verified"])
        app.model.done()
        await app.model.delete(.sample(id: "good"))
        #expect(app.lines.last == "INFO Backups: Deleting a backup: done")
        await app.mac.set { $0.exportDigest = FileDigest("99") }
        await app.model.export(.sample(), to: FolderPath("/Volumes/USB"))
        #expect(app.lines.last == "ERROR Backups: Exporting to /Volumes/USB: failed")
    }

    @Test("A list of drives is logged only when it differs from the last one")
    func drives() async {
        let app = await TestApp()
        await app.go(to: .start)
        await app.model.refresh()
        #expect(app.log.count == 1)
        await app.mac.set { $0.listFails = true }
        await app.model.refresh()
        await app.model.refresh()
        #expect(app.lines.suffix(1) == ["ERROR Drives: The drives could not be listed"])
        #expect(app.log.count == 2)
        await app.mac.set { $0.listFails = false; $0.connected = [.ssd] }
        await app.model.refresh()
        #expect(app.lines.last == "INFO Drives: Found 1 EFI partition: disk0s1")
    }

    @Test("How the write ended that was running when the app quit")
    func resumed() async {
        let app = await TestApp()
        await app.mac.set { $0.pending = PendingWrite(backup: .sample(), kind: .edit); $0.statuses = [.finished(.written)] }
        await app.model.launch()
        #expect(app.lines == ["WARN Write: Looking up how the last write ended", "INFO Write: EFI partition AAAA-1: Written and verified"])
        let unknown = await TestApp()
        await unknown.mac.set { $0.recordIsUnreadable = true }
        await unknown.model.launch()
        #expect(unknown.lines == ["ERROR Write: It is not known how the last write ended"])
    }

    /// US-14. ocvalidate is the only one whose words the app does not choose.
    @Test("No serial number ever gets into the log")
    func serials() async {
        // As in `SerialNumbers` of FakeMac, which does not give them away either.
        let values = [
            "C02TESTTESTTEST01", "C02TESTTEST1", "11111111-2222-4333-8444-555555555555", "M0000000000000001", "W00000000001",
            "C02OTHEROTHEROT02", "C02OTHEROTH2", "66666666-7777-4888-9999-000000000000",
        ]
        for onEFI in [SerialNumbers.mine, .sample, .others] {
            for inFolder in [SerialNumbers.mine, .sample, .others] {
                let app = await TestApp()
                await app.mac.set {
                    $0.configs = ["1": .init(rest: "1", values: .with(serials: onEFI)), "2": .init(rest: "2", values: .with(target: 65, serials: inFolder))]
                    $0.messages = [
                        "PlatformInfo->Generic->MLB has a borked value: C02TESTTESTTEST01", "SystemSerialNumber C02TESTTEST1 is wrong",
                        "SystemUUID 11111111-2222-4333-8444-555555555555 is wrong",
                    ]
                }
                await app.go(to: .written)
                #expect(app.log.contains { $0.area == .checks && $0.level == .error })
                for value in values { #expect(!app.everything.contains(value)) }
            }
        }
    }
}

@MainActor
@Suite("T8.3 The log window")
struct LogBookTests {
    private func entry(_ event: LogEvent, _ time: Int = 1) -> LogEntry { LogEntry(time: Timestamp(secondsSince1970: time), event: event) }

    private func book() async -> LogBook {
        let book = LogBook(FakeLog(old: [
            entry(LogEvent(.error, .checks, "1 problem found", details: ["Lilu.kext is empty"])), entry(LogEvent(.warning, .openCore, "OpenCore not found")),
        ]))
        book.add(LogEvent(.copy, "disk0s1: copied"))
        await book.load()
        return book
    }

    @Test("The newest comes first, the ones from before below")
    func order() async {
        let book = await book()
        #expect(book.rows().map(\.entry.event.text) == ["disk0s1: copied", "OpenCore not found", "1 problem found"])
    }

    @Test("A row keeps its identity when something is added or the window opens again, so the selection stays")
    func identity() async {
        let book = await book(), before = book.rows()
        book.add(LogEvent(.app, "new"))
        await book.load()
        #expect(Array(book.rows().dropFirst()) == before)
        #expect(Set(book.rows().map(\.id)).count == 4)
    }

    @Test("Warnings include the errors", arguments: [(LogBook.Filter.all, 3), (.warnings, 2), (.errors, 1)])
    func filter(filter: LogBook.Filter, count: Int) async {
        #expect(await book().rows(filter).count == count)
    }

    @Test("The search looks at everything that the window shows", arguments: [("LILU", 1), ("opencore", 1), ("Checks", 1), ("disk0s1", 1), ("nothing", 0), ("", 3)])
    func search(text: String, count: Int) async {
        #expect(await book().rows(matching: text).count == count)
    }

    @Test("The steps of a write, also after its backup was deleted")
    func writeLog() async {
        let app = await TestApp()
        await app.mac.set { $0.saved = [.sample()] }
        #expect(await app.model.writeLog(of: entry(LogEvent(.write, "x", backup: "old"))) == "log of old")
        #expect(await app.model.writeLog(of: entry(LogEvent(.write, "x", backup: "gone")))?.contains("deleted") == true)
        #expect(await app.model.writeLog(of: entry(LogEvent(.write, "x"))) == nil)
    }
}
