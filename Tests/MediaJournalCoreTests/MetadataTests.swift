import Foundation
import Testing
@testable import MediaJournalCore

private actor Log { var n = 0; func next() -> Int { n += 1; return n } }

@Suite struct MetadataTests {
    @Test func tvmaze() throws {
        let r = try MetadataService.parseTVmaze(Data(#"[{"score":1,"show":{"name":"House of the Dragon","premiered":"2022-08-21","genres":["Drama"],"summary":"<p>Un &amp; doi</p>","image":{"medium":"m","original":"o"},"url":"u"}},{"show":{"name":"Fără","premiered":null,"genres":[],"summary":null,"image":null,"url":"v"}}]"#.utf8))
        #expect(r[0].year == 2022 && r[0].summary == "Un & doi" && r[0].posters == ["o", "m"] && r[1].posters.isEmpty)
    }
    @Test func anilist() throws {
        let r = try MetadataService.parseAniList(Data(#"{"data":{"Page":{"media":[{"title":{"romaji":"Vagabond","english":null},"startDate":{"year":2021},"genres":["Action"],"episodes":null,"chapters":12,"description":"a<br>b","coverImage":{"extraLarge":"x"},"siteUrl":"s","staff":{"edges":[{"role":"Story & Art","node":{"name":{"full":"Takehiko Inoue"}}}]}}]}}}"#.utf8), manga: true)
        #expect(r[0].title == "Vagabond" && r[0].creator == "Takehiko Inoue" && r[0].total == 12 && r[0].summary == "a\nb")
    }
    @Test func wikipedia() throws {
        #expect(try MetadataService.parseWikipedia(Data(#"{"error":{"code":"cirrussearch-too-busy-error"}}"#.utf8), kind: .movie) == nil)
        #expect(try MetadataService.parseWikipedia(Data(#"{"batchcomplete":""}"#.utf8), kind: .movie)?.isEmpty == true)
        let r = try #require(try MetadataService.parseWikipedia(Data(#"{"query":{"pages":{"2":{"title":"Hokum","index":2,"description":"Type of song"},"3":{"title":"Hokum game","index":3,"description":"2020 video game"},"1":{"title":"Hokum (film)","index":1,"description":"2026 film by X","thumbnail":{"source":"t"}}}}}"#.utf8), kind: .movie))
        #expect(r[0].title == "Hokum" && r[0].year == 2026 && r[0].posters == ["t"] && r.count == 1)
    }
    @Test func otherParsers() throws {
        #expect(try MetadataService.parseSteam(Data(#"{"total":1,"items":[{"type":"app","name":"Ori","id":5,"tiny_image":"t"}]}"#.utf8))[0].posters.count == 4)
        #expect(try MetadataService.parseOpenLibrary(Data(#"{"docs":[{"title":"T","author_name":["A"],"cover_i":7,"first_publish_year":2024}]}"#.utf8))[0].posters == ["https://covers.openlibrary.org/b/id/7-L.jpg"])
    }
    @Test func rankingPrefersExactTitleAndYear() {
        func m(_ t: String, _ y: Int?) -> MetaResult { MetaResult(title: t, year: y, posters: ["p"], source: "s") }
        let r = MetadataService.rank([m("2001: A Space Odyssey", 1968), m("The Odyssey", 1997), m("The Odyssey", 2026)], query: "The Odyssey", year: 2026)
        #expect(r.map(\.year) == [2026, 1997, 1968])
        #expect(MetadataService.score(m("Grand Theft Auto: Vice City", nil), query: "Grand Theft Auto VI", year: nil) < 0.6)
        #expect(MetadataService.score(m("Ori and the Will of the Wisps Soundtrack", nil), query: "Ori and the Will of the Wisps", year: nil) < 0.6)
    }
    @Test func retriesWhenBusy() async throws {
        let log = Log()
        let s = MetadataService(fetch: { _ in
            switch await log.next() {
            case 1: (Data(), 429)
            case 2: (Data(#"{"error":{"code":"busy"}}"#.utf8), 200)
            default: (Data(#"{"query":{"pages":{"1":{"title":"Dune","description":"2021 film","thumbnail":{"source":"t"}}}}}"#.utf8), 200)
            }
        }, wikiGap: 0, retryDelay: 0.001)
        #expect(try await s.search("Dune", kind: .movie).first?.title == "Dune")
    }
    @Test func gameSearchSurvivesOneSourceDown() async throws {
        let s = MetadataService(fetch: { r in
            r.url!.host()!.contains("steam") ? (Data(), 500) : (Data(#"{"query":{"pages":{"1":{"title":"Orbitals","description":"2026 video game","thumbnail":{"source":"t"}}}}}"#.utf8), 200)
        }, wikiGap: 0, retryDelay: 0.001)
        #expect(try await s.search("Orbitals", kind: .game).map(\.title) == ["Orbitals"])
        await #expect(throws: MetadataError.self) {
            try await MetadataService(fetch: { _ in (Data(), 404) }, wikiGap: 0, retryDelay: 0.001).search("x", kind: .series)
        }
    }
}

@Suite struct DetailTests {
    private static let ratings = "tconst\taverageRating\tnumVotes\ntt0000001\t5.7\t2250\ntt0816692\t8.7\t2649994\n"

    @Test func kindFilter() {
        #expect(MetadataService.isKind(.movie, title: "Until Dawn (film)", description: "2025 film by X", extract: "based on the video game"))
        #expect(!MetadataService.isKind(.game, title: "Until Dawn (film)", description: "2025 film by X", extract: "based on the video game"))
        #expect(MetadataService.isKind(.game, title: "Until Dawn", description: "2015 video game", extract: nil))
        #expect(!MetadataService.isKind(.game, title: "Forza Horizon", description: "Racing video game series", extract: nil))
        #expect(MetadataService.isKind(.movie, title: "Dune: Part Three", description: "American epic science fiction film", extract: nil))
    }
    @Test func moviesOnly() {
        for (t, d) in [("Interstellar (soundtrack)", "2014 soundtrack album by Hans Zimmer"), ("List of accolades received by Interstellar (film)", nil), ("List of Barbie films", nil),
                       ("The Odyssey (soundtrack)", "2026 film score by Ludwig Göransson"), ("Oppenheimer", "2023 film score by X"), ("What Was I Made For?", "Song from the 2023 film Barbie"),
                       ("Christopher Nolan", "British and American film director"), ("The Science of Interstellar", "2014 book by Kip Thorne"), ("Barbie (media franchise)", "Multimedia franchise featuring Barbie"), ("Cannes", "Annual film festival")] as [(String, String?)] {
            #expect(!MetadataService.isKind(.movie, title: t, description: d, extract: "is about the film"), "\(t)")
        }
        for (t, d) in [("Interstellar (film)", "2014 film by Christopher Nolan"), ("2001: A Space Odyssey", "1968 film by Stanley Kubrick"), ("The Odyssey (2026 film)", "Film by Christopher Nolan"),
                       ("Barbie: Mariposa", "2008 Barbie fantasy film"), ("Kick-Ass", "2010 comic book film"), ("Schindler's List", "1993 film by Steven Spielberg")] {
            #expect(MetadataService.isKind(.movie, title: t, description: d, extract: nil), "\(t)")
        }
    }
    @Test func brotherhoodIsNotTheFirstSeries() async throws {
        // Seria din 2003 vine prima în răspuns și tot nu este aleasă.
        let body = #"{"data":{"Page":{"media":[{"title":{"romaji":"FULLMETAL ALCHEMIST","english":"Fullmetal Alchemist"},"startDate":{"year":2003},"episodes":51,"coverImage":{"extraLarge":"vechi"}},{"title":{"romaji":"FULLMETAL ALCHEMIST Mihousou","english":"Fullmetal Alchemist: Brotherhood OVA Collection"},"startDate":{"year":2009},"episodes":4,"coverImage":{"extraLarge":"ova"}},{"title":{"romaji":"FULLMETAL ALCHEMIST","english":"Fullmetal Alchemist: Brotherhood"},"startDate":{"year":2009},"episodes":64,"coverImage":{"extraLarge":"nou"}}]}}}"#
        let s = MetadataService(fetch: { _ in (Data(body.utf8), 200) }, wikiGap: 0, retryDelay: 0.001)
        for q in ["Fullmetal Alchemist: Brotherhood", "fullmetal alchemist brotherhood"] {
            let r = try #require(try await s.best(q, title: q, kind: .anime, year: 2009))
            #expect(r.year == 2009 && r.total == 64 && r.posters.first == "nou")
        }
    }
    @Test func imdbLookupIsExact() {
        let d = Data(Self.ratings.utf8)
        #expect(IMDbRatings.lookup("tt0816692", in: d) == .init(score: 8.7, votes: 2_649_994))
        #expect(IMDbRatings.lookup("tt0000001", in: d) == .init(score: 5.7, votes: 2250))
        #expect(IMDbRatings.lookup("tt081669", in: d) == nil && IMDbRatings.lookup("tt9", in: d) == nil)
        #expect(!IMDbRatings.valid(Data("<html>".utf8)) && IMDbRatings.gunzip(Data("nu e gzip, dar e destul de lung".utf8)) == nil)
    }
    @Test func imdbDownloadsOnceAndCaches() async throws {
        let dir = URL.temporaryDirectory.appending(path: "imdb-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dir) }
        let tsv = dir.appending(path: "t.tsv")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(Self.ratings.utf8).write(to: tsv)
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/gzip"); p.arguments = [tsv.path]; try p.run(); p.waitUntilExit()
        let gz = try Data(contentsOf: dir.appending(path: "t.tsv.gz"))
        let log = Log()
        let r = IMDbRatings(dir: dir) { _ in _ = await log.next(); return (gz, 200) }
        async let a = r.rating("tt0816692"); async let b = r.rating("tt0000001")
        #expect(await (a?.score, b?.score) == (8.7, 5.7))
        #expect(await log.n == 1)
        // O sesiune nouă, fără internet, folosește copia locală.
        let off = IMDbRatings(dir: dir) { _ in throw URLError(.notConnectedToInternet) }
        #expect(await off.rating("tt0816692")?.votes == 2_649_994)
        #expect(await off.rating("gresit") == nil)
    }
    @Test func noScoreWithoutRealSource() async {
        let s = MetadataService(fetch: { _ in (Data(), 404) }, wikiGap: 0, retryDelay: 0.001)
        let r = await s.details(for: MetaResult(title: "X", sourceURL: "https://en.wikipedia.org/wiki/X", source: "Wikipedia"), kind: .movie)
        #expect(r.publicScore == nil && r.publicScoreSource == nil && r.title == "X")
    }
    @Test func tvmazeDetails() throws {
        var r = MetaResult(title: "BB", source: "TVmaze")
        try MetadataService.addTVmaze(Data(#"{"averageRuntime":60,"externals":{"imdb":"tt0903747"},"rating":{"average":9.2},"_embedded":{"cast":[{"person":{"name":"A"}},{"person":{"name":"A"}}],"crew":[{"type":"Creator","person":{"name":"V"}}],"images":[{"type":"poster","resolutions":{"original":{"url":"p"}}},{"type":"background","resolutions":{"original":{"url":"b"}}}]}}"#.utf8), to: &r)
        #expect(r.imdbID == "tt0903747" && r.cast == ["A"] && r.creator == "V" && r.backdrops == ["b"] && r.runtime == 60 && r.publicScoreSource == "TVmaze")
    }
    @Test func wikidataEntity() {
        let w = MetadataService.parseEntity(Data(#"{"entities":{"Q1":{"claims":{"P345":[{"rank":"deprecated","mainsnak":{"datavalue":{"value":"tt9"}}},{"rank":"normal","mainsnak":{"datavalue":{"value":"tt1"}}},{"mainsnak":{"snaktype":"novalue"}}],"P57":[{"mainsnak":{"datavalue":{"value":{"id":"Q5"}}}}],"P2047":[{"mainsnak":{"datavalue":{"value":{"amount":"+169","unit":"http://www.wikidata.org/entity/Q7727"}}}}],"P1733":[{"mainsnak":{"datavalue":{"value":"42"}}}],"P444":[{"mainsnak":{"datavalue":{"value":"76/100"}},"qualifiers":{"P447":[{"datavalue":{"value":{"id":"Q150248"}}}]}},{"mainsnak":{"datavalue":{"value":"99/100"}},"qualifiers":{"P447":[{"datavalue":{"value":{"id":"Q1"}}}]}}]}}}}"#.utf8), "Q1")
        #expect(w?.imdb == ["tt1"] && w?.directors == ["Q5"] && w?.runtime == 169 && w?.steam == 42 && w?.metacritic == 76)
        #expect(MetadataService.parseLabels(Data(#"{"entities":{"Q5":{"labels":{"en":{"value":"N"}}},"Q6":{"labels":{}}}}"#.utf8)) == ["Q5": "N"])
    }
    @Test func steamScores() {
        var r = MetaResult(title: "G", source: "Steam")
        #expect(MetadataService.addSteamDetails(Data(#"{"5":{"success":true,"data":{"metacritic":{"score":93},"developers":["R"],"genres":[{"description":"Action"}],"release_date":{"date":"5 Dec, 2019"},"short_description":"d","screenshots":[{"path_full":"s"}]}}}"#.utf8), 5, to: &r))
        #expect(r.publicScore == 9.3 && r.publicScoreSource == "Metacritic" && r.year == 2019 && r.backdrops == ["s"])
        func assets(_ n: Int) -> Data { Data(#"{"response":{"store_items":[{"assets":{"asset_url_format":"steam/apps/5/${FILENAME}?t=1","library_capsule_2x":"h/c.jpg","library_hero":"h/l.jpg"},"reviews":{"summary_filtered":{"review_count":\#(n),"percent_positive":94}}}]}}"#.utf8) }
        MetadataService.addSteamAssets(assets(100), to: &r)
        #expect(r.publicScoreSource == "Metacritic" && r.backdrops.count == 2)
        #expect(r.posters.first == "https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/5/h/c.jpg?t=1")
        var q = MetaResult(title: "G", source: "Steam"), few = q
        MetadataService.addSteamAssets(assets(100), to: &q); MetadataService.addSteamAssets(assets(3), to: &few)
        #expect(q.publicScore == 9.4 && q.publicScoreSource == "Steam" && q.publicVotes == 100 && few.publicScore == nil)
    }
    @Test func otherScores() throws {
        let b = try MetadataService.parseOpenLibrary(Data(#"{"docs":[{"title":"T","ratings_average":4.73,"ratings_count":26}]}"#.utf8))[0]
        #expect(b.publicScore == 9.5 && b.publicScoreSource == "Open Library" && b.publicVotes == 26)
        let a = try MetadataService.parseAniList(Data(#"{"data":{"Page":{"media":[{"title":{"romaji":"A"},"averageScore":88,"bannerImage":"b","duration":24,"stats":{"scoreDistribution":[{"amount":2},{"amount":3}]},"studios":{"nodes":[{"name":"M"}]}}]}}}"#.utf8), manga: false)[0]
        #expect(a.publicScore == 8.8 && a.publicVotes == 5 && a.backdrops == ["b"] && a.creator == "M" && a.runtime == 24)
    }
    @Test func fillKeepsWhatIsYours() {
        var i = MediaItem(kind: .movie, title: "Al meu", status: .dropped, rating: 4, years: [2026]); i.opinion = "meh"; i.creator = "Eu"; i.publicScore = 5; i.publicScoreSource = "TVmaze"
        var m = MetaResult(title: "Altul", year: 2020, creator: "El", source: "s"); m.publicScore = 8.1; m.publicScoreSource = "IMDb"; m.backdrops = ["b"]
        m.publicVotes = 900; m.runtime = 120; m.cast = ["A"]; m.imdbID = "tt1"
        m.fill(&i)
        #expect(i.title == "Al meu" && i.status == .dropped && i.rating == 4 && i.opinion == "meh" && i.creator == "Eu")
        #expect(i.publicScore == 8.1 && i.publicScoreSource == "IMDb" && i.backdropURL == "b" && i.releaseYear == 2020)
        #expect(i.publicVotes == 900 && i.runtime == 120 && i.cast == ["A"] && i.imdbID == "tt1")
        MetaResult(title: "x", source: "s").fill(&i)
        #expect(i.publicScore == 8.1)
    }
    @Test func oldProposalFilesStillOpen() throws {
        let m = try JSONDecoder().decode(MetaResult.self, from: Data(#"{"title":"T","source":"s","genres":[],"summary":"","posters":["p"],"creator":""}"#.utf8))
        #expect(m.cast.isEmpty && m.backdrops.isEmpty && m.posters == ["p"])
    }
}

/// Verificare cu surse reale, doar la cerere: MJ_LIVE=<dosar cu library.json și propuneri.json> ./scripts/test.sh --filter Live
@Suite struct LiveTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MJ_LIVE"] != nil), .timeLimit(.minutes(8)))
    func resolveAll() async throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["MJ_LIVE"]!)
        let lib = try LibraryStore.read(dir.appending(path: "library.json")), file = dir.appending(path: "propuneri.json")
        let list = try LibraryStore.decoder.decode([Proposal].self, from: Data(contentsOf: file))
        let s = MetadataService(cache: dir.appending(path: "Cache"))
        var out: [UUID: Proposal] = [:]
        await withTaskGroup(of: Proposal.self) { g in
            var it = list.makeIterator()
            func next() { if let p = it.next(), let i = lib.items.first(where: { $0.id == p.id }) { g.addTask { await p.resolved(for: i, with: s) } } }
            for _ in 0..<4 { next() }
            for await p in g { out[p.id] = p; next() }
        }
        try LibraryStore.encoder.encode(list.map { out[$0.id] ?? $0 }).write(to: file, options: .atomic)
        #expect(out.count == list.count)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["MJ_SEARCH"] != nil), .timeLimit(.minutes(3)))
    func searchEveryKind() async throws {
        let s = MetadataService(cache: URL(fileURLWithPath: ProcessInfo.processInfo.environment["MJ_SEARCH"]!))
        for (k, q, want) in [(MediaKind.series, "severance", "Severance"), (.movie, "parasite", "Parasite"), (.movie, "the matrix", "The Matrix"), (.game, "until dawn", "Until Dawn"),
                             (.game, "metroid prime 4", "Metroid Prime 4: Beyond"), (.anime, "attack on titan", "Attack on Titan"), (.manga, "berserk", "Berserk"), (.book, "project hail mary", "Project Hail Mary")] {
            let r = try await s.search(q, kind: k)
            let first = try #require(r.first, "\(q)")
            let d = await s.details(for: first, kind: k)
            print("CAUTARE", k.rawValue, q, "->", d.title, d.year ?? 0, d.source, "scor", d.publicScore ?? 0, d.publicScoreSource ?? "-", "imagini", d.posters.count, d.backdrops.count, "| urmatoarele:", r.dropFirst().prefix(3).map { "\($0.title) \($0.year ?? 0)" })
            #expect(normalizedTitle(first.title).hasPrefix(normalizedTitle(want).split(separator: " ").first!))
        }
    }
}
