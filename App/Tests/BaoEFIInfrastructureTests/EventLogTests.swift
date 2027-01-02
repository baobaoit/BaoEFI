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
        ("/Users/baobab/OC", "/Users/baobab/OC"), ("/Users/bao.old", "/Users/bao.old"), ("/Users/bao2", "/Users/bao2"), ("/Users/bao-old", "/Users/bao-old"), ("/Users/bao_old", "/Users/bao_old"),
        ("/Volumes/USB", "/Volumes/USB"),
    ])
    func home(text: String, expected: String) throws {
        defer { clean() }
        let entry = log().add(LogEvent(.app, text, details: [text]))
        #expect(entry.event.text == expected)
        #expect(entry.event.details == [expected])
    }

    @Test("The app itself leaves out the home folder of the person who uses it")
    func realHome() {
        defer { clean() }
        #expect(EventLogFile(folders: folders).add(LogEvent(.app, "\(NSHomeDirectory())/OC")).event.text == "~/OC")
    }

    @Test("Without a home folder of its own, a text stays as it is", arguments: ["/", ""])
    func noHome(home: String) {
        defer { clean() }
        #expect(log(home: home).add(LogEvent(.app, "/ and /Volumes")).event.text == "/ and /Volumes")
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
        let inNewFile = try String(contentsOf: folders.events, encoding: .utf8).split(separator: "\n").count
        #expect(texts.count > inNewFile, "The old file is read too")
        #expect(texts == ((101 - texts.count)...100).map { "event \($0)" })
        #expect(await log.earlier() == [])
    }

    @Test("A file may be filled to the limit, but not beyond it", arguments: [(0, false), (-1, true)])
    func exactLimit(difference: Int, startsNewFile: Bool) throws {
        defer { clean() }
        _ = log().add(LogEvent(.app, "event"))
        let size = try Data(contentsOf: folders.events).count
        _ = log(limit: size * 2 + difference).add(LogEvent(.app, "event"))
        #expect(FileManager.default.fileExists(atPath: folders.oldEvents.path) == startsNewFile)
    }

    @Test("The limit of the app is 1 MB")
    func realLimit() {
        defer { clean() }
        let log = EventLogFile(folders: folders), text = String(repeating: "x", count: 499_000)
        for (count, isFull) in [(1, false), (2, false), (3, true)] {
            _ = log.add(LogEvent(.app, text))
            #expect(FileManager.default.fileExists(atPath: folders.oldEvents.path) == isFull, "\(count)")
        }
    }

    @Test("An event that could not be written does not hide an earlier one")
    func failedOnce() async throws {
        defer { clean() }
        let old = log().add(LogEvent(.app, "old")), second = log(), elsewhere = folder.appending(path: "elsewhere")
        try FileManager.default.moveItem(at: folders.root, to: elsewhere)
        try Data().write(to: folders.root)
        _ = second.add(LogEvent(.app, "lost"))
        try FileManager.default.removeItem(at: folders.root)
        try FileManager.default.moveItem(at: elsewhere, to: folders.root)
        _ = second.add(LogEvent(.app, "new"))
        #expect(await second.earlier() == [old])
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
