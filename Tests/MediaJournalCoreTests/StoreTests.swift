import Foundation
import Testing
@testable import MediaJournalCore

func tempStore() -> LibraryStore {
    LibraryStore(root: URL.temporaryDirectory.appending(path: "mj-\(UUID().uuidString)"))
}
private let day = 86_400.0

@Suite struct StoreTests {
    @Test func roundTrip() throws {
        let s = tempStore(); defer { try? FileManager.default.removeItem(at: s.root) }
        #expect(try s.load().items.isEmpty)
        var i = MediaItem(kind: .book, title: "Cărți & „ghilimele”", status: .ongoing, rating: 9.5, years: [2026])
        i.page = 120; i.opinion = "linia 1\nlinia 2"
        i.addedAt = Date(timeIntervalSince1970: 1_700_000_000); i.updatedAt = i.addedAt
        try s.save(Library(items: [i]))
        #expect(try s.load().items == [i])
    }
    @Test func corruptFileIsReportedAndKept() throws {
        let s = tempStore(); defer { try? FileManager.default.removeItem(at: s.root) }
        try s.save(Library(items: [MediaItem(kind: .movie, title: "A")]))
        try Data("{stricat".utf8).write(to: s.file)
        #expect(throws: StoreError.self) { try s.load() }
        #expect(try String(contentsOf: s.file, encoding: .utf8) == "{stricat")
        try s.backup()
        #expect(s.backups().isEmpty)
    }
    @Test func newerVersionRefused() throws {
        let s = tempStore(); defer { try? FileManager.default.removeItem(at: s.root) }
        try FileManager.default.createDirectory(at: s.root, withIntermediateDirectories: true)
        try Data(#"{"version":99,"items":[{"nou":1}]}"#.utf8).write(to: s.file)
        #expect(throws: StoreError.newerVersion(99)) { try s.load() }
    }
    @Test func missingFieldsGetDefaults() throws {
        let l = try LibraryStore.decoder.decode(Library.self, from: Data(#"{"version":1,"items":[{"kind":"game","title":"X","status":"Can't End"}]}"#.utf8))
        #expect(l.items[0].status == .cantEnd && l.items[0].years.isEmpty)
    }
    @Test func backupsKeepThirtyDaysAndEveryMonth() throws {
        let s = tempStore(); defer { try? FileManager.default.removeItem(at: s.root) }
        let start = Date(timeIntervalSince1970: 1_767_268_800) // 1 ian 2026, 12:00 UTC
        for d in 0..<100 { try s.save(Library(items: [MediaItem(kind: .movie, title: "\(d)")]), now: start + Double(d) * day) }
        #expect(LibraryStore.json(in: s.daily).count == 30)
        #expect(LibraryStore.json(in: s.monthly).count == 4)
    }
    @Test func restoreKeepsCurrentAside() throws {
        let s = tempStore(); defer { try? FileManager.default.removeItem(at: s.root) }
        let t = Date(timeIntervalSince1970: 1_767_268_800)
        try s.save(Library(items: [MediaItem(kind: .movie, title: "vechi")]), now: t)
        try s.save(Library(items: [MediaItem(kind: .movie, title: "nou")]), now: t + day)
        let r = try s.restore(#require(s.backups().first))
        #expect(r.items[0].title == "vechi")
        #expect(try s.load().items[0].title == "vechi")
        let aside = try FileManager.default.contentsOfDirectory(atPath: s.root.appending(path: "Backups").path).filter { $0.hasPrefix("inainte") }
        #expect(aside.count == 1)
    }
    @Test func saveSetsUnreadableFileAside() throws {
        let s = tempStore(); defer { try? FileManager.default.removeItem(at: s.root) }
        try FileManager.default.createDirectory(at: s.root, withIntermediateDirectories: true)
        try Data("{stricat".utf8).write(to: s.file)
        try s.save(Library(items: [MediaItem(kind: .movie, title: "A")]))
        let dir = s.root.appending(path: "Backups")
        let kept = try #require(FileManager.default.contentsOfDirectory(atPath: dir.path).first { $0.hasPrefix("necitit") })
        #expect(try String(contentsOf: dir.appending(path: kept), encoding: .utf8) == "{stricat")
        #expect(try s.load().items.count == 1)
    }
    @Test func newFieldsRoundTrip() throws {
        let s = tempStore(); defer { try? FileManager.default.removeItem(at: s.root) }
        var i = MediaItem(kind: .movie, title: "I", status: .finished, years: [2026])
        i.imdbID = "tt1"; i.publicScore = 8.7; i.publicScoreSource = "IMDb"; i.publicVotes = 5; i.runtime = 169; i.cast = ["A"]; i.backdropURL = "u"; i.backdropFile = "f"
        i.addedAt = Date(timeIntervalSince1970: 1_700_000_000); i.updatedAt = i.addedAt
        try s.save(Library(items: [i]))
        #expect(try s.load().items == [i])
    }
    @Test func csvEscapes() {
        var i = MediaItem(kind: .movie, title: "Zis \"bună\", tu", status: .finished, rating: 8.5, years: [2026, 2027])
        i.opinion = "a\nb"
        let c = LibraryStore.csv(Library(items: [i]))
        #expect(c.contains("\"Zis \"\"bună\"\", tu\"") && c.contains("\"8,5\"") && c.contains("\"2026, 2027\""))
    }
}

@Suite struct YearTests {
    @Test func ongoingRollsOver() {
        var l = Library(items: [MediaItem(kind: .series, title: "A", status: .ongoing, years: [2026]),
                                MediaItem(kind: .series, title: "B", status: .finished, years: [2026]),
                                MediaItem(kind: .game, title: "C", status: .onHold, years: [2026])])
        #expect(l.rollover(to: 2026) == 0)
        #expect(l.rollover(to: 2028) == 1)
        #expect(l.items.map(\.years) == [[2026, 2027, 2028], [2026], [2026]])
        #expect(l.rollover(to: 2028) == 0)
        #expect(l.years(including: 2028) == [2028, 2027, 2026])
    }
    @Test func statusChangesMoveYears() {
        var p = MediaItem(kind: .game, title: "P", status: .planned, years: [2026])
        p.setStatus(.ongoing, year: 2027)
        #expect(p.years == [2027] && p.startedAt != nil)
        var h = MediaItem(kind: .game, title: "H", status: .onHold, years: [2026])
        h.setStatus(.finished, year: 2027)
        #expect(h.years == [2026, 2027] && h.finishedAt != nil)
        h.setStatus(.dropped, year: 2029)
        #expect(h.years == [2026, 2027])
        var m = MediaItem(kind: .series, title: "M", status: .ongoing, years: [2026])
        m.setStatus(.finished, year: 2026); m.setStatus(.ongoing, year: 2026)
        #expect(m.finishedAt == nil)
    }
    @Test func bucketList() throws {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        var done = MediaItem(kind: .movie, title: "Văzut", status: .finished, rating: 9, years: [2026])
        done.finishedAt = t0; done.addedAt = t0; done.updatedAt = t0 + 50; done.wantsAgain = true
        var plan = MediaItem(kind: .game, title: "Nou", status: .planned, years: [2020]); plan.addedAt = t0 + 100
        var older = MediaItem(kind: .book, title: "Vechi", status: .planned); older.addedAt = t0 + 10
        let l = Library(items: [older, done, MediaItem(kind: .movie, title: "Nu", status: .dropped), plan])
        #expect(l.bucketList.map(\.title) == ["Nou", "Văzut", "Vechi"])
        #expect(LibraryStore.csv(l).components(separatedBy: "\"Da\"").count == 4)

        done.setStatus(.finished, year: 2027, now: t0 + 500)
        #expect(done.years == [2026, 2027] && done.finishedAt == t0 + 500 && !done.wantsAgain && done.rating == 9 && !done.inBucketList)
        done.setStatus(.finished, year: 2028, now: t0 + 900)
        #expect(done.years == [2026, 2027] && done.finishedAt == t0 + 500)

        for s in [Status.ongoing, .cantEnd] {
            var d = MediaItem(kind: .game, title: "D", status: .dropped, years: [2026]); d.wantsAgain = true
            d.setStatus(s, year: 2027)
            #expect(!d.wantsAgain && d.years == [2026, 2027])
        }
        var h = MediaItem(kind: .game, title: "H", status: .dropped); h.wantsAgain = true
        h.setStatus(.onHold, year: 2027)
        #expect(h.wantsAgain)
        #expect(try LibraryStore.decoder.decode(MediaItem.self, from: LibraryStore.encoder.encode(h)).wantsAgain)
    }
    @Test func stats() {
        let l = Library(items: [MediaItem(kind: .movie, title: "A", status: .finished, rating: 10, years: [2026]),
                                MediaItem(kind: .movie, title: "B", status: .finished, rating: 7, years: [2026, 2027]),
                                MediaItem(kind: .game, title: "C", status: .cantEnd, years: [2027])])
        let s = Stats(l.items(in: 2026))
        #expect(s.total == 2 && s.average == 8.5 && s.tens == 1 && s.distribution[9] == 1 && s.distribution[6] == 1)
        #expect(Stats(l.items(in: nil)).cantEnd == 1 && Stats([]).average == nil)
        #expect(l.top(1, in: 2027).map(\.title) == ["B"])
    }
    @Test func normalization() {
        #expect(normalizedTitle("The Odyssey (2026 film)") == "odyssey")
        #expect(normalizedTitle("Baldur’s Gate 3") == normalizedTitle("Baldur's gate 3"))
        #expect(normalizedTitle("Pokémon: Ș&Ț") == "pokemon s and t")
        #expect(normalizedTitle("The The") == "the the")
    }
    @Test func unreadableMessageIsRomanian() throws {
        let u = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json"); defer { try? FileManager.default.removeItem(at: u) }
        for (text, want) in [("{stricat", "nu este un fișier JSON valid"), (#"{"version":1}"#, "Lipsește câmpul „items”"), (#"{"version":1,"items":4}"#, "valoare neașteptată (items)")] {
            try Data(text.utf8).write(to: u)
            #expect { try LibraryStore.read(u) } throws: { e in e.localizedDescription.contains(want) && !e.localizedDescription.contains("couldn") }
        }
    }
    @Test func whatYouWroteCounts() {
        var i = MediaItem(kind: .movie, title: "A", status: .planned, years: [2026])
        i.opinion = " \n"; #expect(!i.hasMyInput)
        i.opinion = "bun"; #expect(i.hasMyInput)
        i.opinion = ""; i.enjoyment = 7; #expect(i.hasMyInput)
    }

    // MARK: buguri găsite la testare
    @Test func absurdNumbersAreTamed() throws {
        #expect(!formatNumber(1e19).isEmpty && !hoursText(1e19).isEmpty && !hoursText(-.infinity).isEmpty)
        #expect([1, 2, 12, 20, 25, 101, 2.5].map(hoursText) == ["1 oră", "2 ore", "12 ore", "20 de ore", "25 de ore", "101 ore", "2,5 ore"])
        let d = Data(#"{"kind":"game","title":"A","status":"Ongoing","hours":1e19,"episode":-4}"#.utf8)
        let i = try LibraryStore.decoder.decode(MediaItem.self, from: d)
        #expect(i.hours == 1_000_000 && i.episode == 0)
    }
    @Test func historySurvivesPlanned() {
        var i = MediaItem(kind: .movie, title: "A", status: .finished, years: [2024, 2025])
        let day = Date(timeIntervalSince1970: 1_780_000_000)
        i.setStatus(.planned, year: 2026, now: day)
        i.setStatus(.finished, year: 2026, now: day + 90_000)
        #expect(i.years == [2024, 2025, 2026])
    }
    @Test func wrongClickGoesBack() {
        let day = Date(timeIntervalSince1970: 1_780_000_000)
        var i = MediaItem(kind: .movie, title: "A", status: .onHold, years: [2024])
        i.setStatus(.finished, year: 2026, now: day); i.setStatus(.onHold, year: 2026, now: day + 5)
        #expect(i.years == [2024] && i.finishedAt == nil && i.status == .onHold)
    }
    @Test func remakesAreDifferent() {
        var old = MediaItem(kind: .movie, title: "Dune", status: .finished); old.releaseYear = 1984
        var book = MediaItem(kind: .book, title: "Dune", status: .finished); book.releaseYear = 1965
        let l = Library(items: [old, book])
        #expect(l.find(title: "Dune", kind: .movie, year: 2021) == nil)
        #expect(l.find(title: "dune", kind: .movie, year: 1985) != nil && l.find(title: "Dune", kind: .movie) != nil)
        #expect(l.find(title: "Dune", kind: .book, year: 2010) != nil)
        #expect(Library(items: [MediaItem(kind: .movie, title: "🎬")]).find(title: "🍿", kind: .movie) == nil)
    }
    @Test func rematchReplacesPublicDataOnly() {
        var i = MediaItem(kind: .movie, title: "Dune", status: .finished, rating: 9, years: [2026])
        i.opinion = "bun"; i.releaseYear = 1984; i.creator = "Vechi"; i.imdbID = "tt1"; i.publicScore = 6.2; i.publicScoreSource = "IMDb"
        let before = i
        let r = MetaResult(title: "Dune", year: 2021, sourceURL: "https://en.wikipedia.org/wiki/Dune_(2021_film)", source: "Wikipedia")
        #expect(r.differs(from: i))
        r.replace(&i)
        #expect(i.releaseYear == 2021 && i.creator.isEmpty && i.imdbID == nil && i.publicScore == nil && i.rating == 9 && i.opinion == "bun")
        #expect(!r.differs(from: i))
        before.copyPublicData(to: &i)
        #expect(i == before)
    }
    @Test func searchKeepsEveryWord() {
        #expect(searchKey("The Last of Us").contains(searchKey("the")) && searchKey("’🎬").isEmpty && searchKey("Pokémon & Ș") == "pokemon and s")
    }
    @Test func brokenChatsAreKeptAndBackedUp() throws {
        let s = tempStore(); defer { try? FileManager.default.removeItem(at: s.root) }
        try s.save(Library()); try Data("[]".utf8).write(to: s.chats)
        try s.backup()
        let daily = try FileManager.default.contentsOfDirectory(atPath: s.daily.path)
        #expect(daily.contains { $0.hasPrefix("conversatii-") } && s.backups().allSatisfy { !$0.lastPathComponent.hasPrefix("conversatii") })
        try Data("stricat".utf8).write(to: s.chats)
        try s.setAsideChats()
        let kept = try FileManager.default.contentsOfDirectory(at: s.root.appending(path: "Backups"), includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix("conversatii-necitite") }
        #expect(try String(contentsOf: #require(kept), encoding: .utf8) == "stricat" && !FileManager.default.fileExists(atPath: s.chats.path))
    }
    @Test func restoreCanBeReversed() throws {
        let s = tempStore(); defer { try? FileManager.default.removeItem(at: s.root) }
        try s.save(Library(items: [MediaItem(kind: .movie, title: "Vechi")])); try s.backup()
        try s.save(Library(items: [MediaItem(kind: .movie, title: "Nou")]))
        _ = try s.restore(try #require(s.backups().first))
        #expect(try s.restore(try #require(s.backups().first)).items.map(\.title) == ["Nou"])
    }
    @Test func duplicateIDsAreSeparated() throws {
        let s = tempStore(); defer { try? FileManager.default.removeItem(at: s.root) }
        let a = MediaItem(kind: .movie, title: "A")
        try s.save(Library(items: [a, a]))
        #expect(Set(try s.load().items.map(\.id)).count == 2)
    }
}
