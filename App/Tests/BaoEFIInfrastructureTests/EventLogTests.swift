import BaoEFIApplication
import BaoEFIDomain
@testable import BaoEFIInfrastructure
import Foundation
import Testing

@Suite("T8.1 The log of the app")
struct EventLogTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "BaoEFI-log-\(UUID().uuidString)")
    var folders: AppFolders { AppFolders(root: folder.appending(path: "BaoEFI")) }

    private func log(home: String = "/Users/bao", limit: Int = 1_000_000, at time: TimeInterval = 1_798_000_000) -> EventLogFile {
        EventLogFile(folders: folders, home: home, limit: limit, now: { Date(timeIntervalSince1970: time) })
    }

    private func clean() { try? FileManager.default.removeItem(at: folder) }

    @Test("The next start of the app finds everything again")
    func roundTrip() async {
        defer { clean() }
        let events = [
            LogEvent(.app, "BaoEFI opened"),
            LogEvent(.warning, .openCore, "No  internet", details: ["First", "  Second: a"]),
            LogEvent(.error, .write, "disk0s1: The write did not start", details: ["Why"], backup: "2027-01-02 10.12.05 A1B2"),
        ]
        let first = log()
        let added = events.map(first.add)
        #expect(added.map(\.event) == events)
        #expect(await first.earlier() == [], "These are not from before")
        #expect(await log().earlier() == added)
    }

    @Test("What was added since the start is not among the earlier ones")
    func earlier() async {
        defer { clean() }
        let old = log().add(LogEvent(.app, "old"))
        let second = log()
        _ = second.add(LogEvent(.app, "new"))
        #expect(await second.earlier() == [old])
    }

    @Test("An event is a line that can be read without the app")
    func format() throws {
        defer { clean() }
        _ = log().add(LogEvent(.warning, .copy, "Text", details: ["More"], backup: "id"))
        let text = try String(contentsOf: folders.events, encoding: .utf8)
        #expect(text.wholeMatch(of: /2026-12-2\d \d\d:\d\d:\d\d [+-]\d{4} WARN  Copy      Text\n    More\n    Backup: id\n/) != nil, "\(text)")
    }

    @Test("A text with line breaks cannot look like other events")
    func lineBreaks() async {
        defer { clean() }
        let entry = log().add(LogEvent(.app, "a\n2027-01-02 10:00:00 +0000 ERROR Write     fake\r\nb", details: ["c\nd"]))
        #expect(entry.event.text == "a 2027-01-02 10:00:00 +0000 ERROR Write     fake b")
        #expect(entry.event.details == ["c d"])
        #expect(await log().earlier() == [entry])
    }

    @Test("The home folder is never named, because people send their log to others", arguments: [
        ("/Users/bao/OC", "~/OC"), ("in /Users/bao", "in ~"), ("/Users/bao/a, /Users/bao/b", "~/a, ~/b"),
        ("/Users/baobab/OC", "/Users/baobab/OC"), ("/Users/bao.old", "/Users/bao.old"), ("/Volumes/USB", "/Volumes/USB"),
    ])
    func home(text: String, expected: String) throws {
        defer { clean() }
        let entry = log().add(LogEvent(.app, text, details: [text]))
        #expect(entry.event.text == expected)
        #expect(entry.event.details == [expected])
    }

    @Test("A full file is kept once, so the log never takes more than twice the limit")
    func limit() async throws {
        defer { clean() }
        let log = log(limit: 500)
        for number in 1...100 { _ = log.add(LogEvent(.app, "event \(number)")) }
        let sizes = try [folders.events, folders.oldEvents].map { try Data(contentsOf: $0).count }
        #expect(sizes.allSatisfy { $0 > 0 && $0 <= 500 }, "\(sizes)")
        let texts = await self.log().earlier().map(\.event.text)
        #expect(texts.last == "event 100")
        #expect(texts == ((101 - texts.count)...100).map { "event \($0)" })
        #expect(await log.earlier() == [])
    }

    @Test("Lines that are damaged or not from this app are left out")
    func damaged() async throws {
        defer { clean() }
        let entry = log().add(LogEvent(.app, "good"))
        let good = try Data(contentsOf: folders.events)
        try (Data("    alone\nsomething\n2027-01-02 10:00:00 +0000 NOTE App x\n".utf8) + good + Data([0xFF, 0xFE]) + Data("\n2027-01-0".utf8)).write(to: folders.events)
        #expect(await log().earlier() == [entry])
    }

    @Test("Only the owner can read it")
    func permissions() throws {
        defer { clean() }
        _ = log().add(LogEvent(.app, "x"))
        func permissions(_ file: URL) throws -> Int? { try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int }
        #expect(try permissions(folders.events) == 0o600)
        #expect(try permissions(folders.root) == 0o700)
    }

    @Test("A log that cannot be written disturbs nothing")
    func unwritable() async throws {
        defer { clean() }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: folders.root)   // a file where the folder should be
        let log = log()
        #expect(log.add(LogEvent(.app, "x")).event.text == "x")
        #expect(await log.earlier() == [])
    }
}
