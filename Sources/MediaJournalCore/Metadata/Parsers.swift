import Foundation

extension MetadataService {
    static func year(_ s: String?) -> Int? { s.flatMap { Int($0.prefix(4)) } }

    static func plain(_ html: String?) -> String {
        guard let html else { return "" }
        var s = html.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&#039;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " ")] {
            s = s.replacingOccurrences(of: a, with: b)
        }
        s = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "**", with: "")
        return s.replacingOccurrences(of: #"\n{2,}"#, with: "\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseTVmaze(_ d: Data) throws -> [MetaResult] {
        struct Hit: Decodable { var show: Show }
        struct Show: Decodable { var name: String; var premiered: String?; var genres: [String]?; var summary: String?; var image: Img?; var url: String? }
        struct Img: Decodable { var medium: String?; var original: String? }
        return try JSONDecoder().decode([Hit].self, from: d).map { h in
            MetaResult(title: h.show.name, year: year(h.show.premiered), genres: h.show.genres ?? [], summary: plain(h.show.summary),
                       posters: [h.show.image?.original, h.show.image?.medium].compactMap { $0 }, sourceURL: h.show.url, source: "TVmaze")
        }
    }

    static func parseAniList(_ d: Data, manga: Bool) throws -> [MetaResult] {
        struct R: Decodable { var data: D }; struct D: Decodable { var Page: P }; struct P: Decodable { var media: [M] }
        struct M: Decodable {
            var title: T; var averageScore: Int?; var bannerImage: String?; var duration: Int?; var stats: Sts?; var studios: Sd?
            var startDate: S?; var genres: [String]?; var episodes: Int?; var chapters: Int?
            var description: String?; var coverImage: C?; var siteUrl: String?; var staff: St?
        }
        struct T: Decodable { var romaji: String?; var english: String? }
        struct Sts: Decodable { var scoreDistribution: [Am]? }; struct Am: Decodable { var amount: Int? }
        struct Sd: Decodable { var nodes: [Sn]? }; struct Sn: Decodable { var name: String? }
        struct S: Decodable { var year: Int? }
        struct C: Decodable { var extraLarge: String?; var large: String? }
        struct St: Decodable { var edges: [E]? }
        struct E: Decodable { var role: String?; var node: N? }
        struct N: Decodable { var name: Nm? }; struct Nm: Decodable { var full: String? }
        return try JSONDecoder().decode(R.self, from: d).data.Page.media.map { m in
            let authors = (m.staff?.edges ?? []).filter { ($0.role ?? "").contains("Story") || ($0.role ?? "").contains("Art") }.compactMap { $0.node?.name?.full }
            var r = MetaResult(title: m.title.english ?? m.title.romaji ?? "?", year: m.startDate?.year, genres: m.genres ?? [],
                              summary: plain(m.description), posters: [m.coverImage?.extraLarge, m.coverImage?.large].compactMap { $0 },
                              creator: manga ? NSOrderedSet(array: authors).array.compactMap { $0 as? String }.prefix(2).joined(separator: ", ") : (m.studios?.nodes ?? []).compactMap(\.name).prefix(2).joined(separator: ", "),
                              total: manga ? m.chapters : m.episodes, sourceURL: m.siteUrl, source: "AniList")
            let votes = (m.stats?.scoreDistribution ?? []).compactMap(\.amount).reduce(0, +)
            r.setScore(m.averageScore.map { Double($0) / 10 }, "AniList", votes: votes > 0 ? votes : nil)
            r.backdrops = [m.bannerImage].compactMap { $0 }
            r.runtime = manga ? nil : m.duration
            return r
        }
    }

    static func steamPosters(_ id: Int) -> [String] {
        ["library_600x900_2x.jpg", "library_600x900.jpg", "header.jpg"].map { "https://cdn.cloudflare.steamstatic.com/steam/apps/\(id)/\($0)" }
    }

    static func parseSteam(_ d: Data) throws -> [MetaResult] {
        struct R: Decodable { var items: [I]? }
        struct I: Decodable { var id: Int; var name: String; var type: String?; var tiny_image: String? }
        return (try JSONDecoder().decode(R.self, from: d).items ?? []).filter { ($0.type ?? "app") == "app" }.map { i in
            return MetaResult(title: i.name.replacingOccurrences(of: "[™®©]", with: "", options: .regularExpression), posters: steamPosters(i.id) + [i.tiny_image].compactMap { $0 },
                              sourceURL: "https://store.steampowered.com/app/\(i.id)/", source: "Steam")
        }
    }

    static func parseOpenLibrary(_ d: Data) throws -> [MetaResult] {
        struct R: Decodable { var docs: [B] }
        struct B: Decodable { var key: String?; var title: String; var author_name: [String]?; var first_publish_year: Int?; var cover_i: Int?; var number_of_pages_median: Int?; var ratings_average: Double?; var ratings_count: Int? }
        return try JSONDecoder().decode(R.self, from: d).docs.map { b in
            var r = MetaResult(title: b.title, year: b.first_publish_year, posters: b.cover_i.map { ["https://covers.openlibrary.org/b/id/\($0)-L.jpg"] } ?? [],
                       creator: (b.author_name ?? []).prefix(2).joined(separator: ", "), total: b.number_of_pages_median,
                       sourceURL: b.key.map { "https://openlibrary.org\($0)" }, source: "Open Library")
            // Open Library notează din 5; sub 5 voturi scorul nu spune nimic.
            if (b.ratings_count ?? 0) >= 5 { r.setScore(b.ratings_average.map { $0 * 2 }, "Open Library", votes: b.ratings_count) }
            return r
        }
    }

    /// Păstrează doar filmele la filme și doar jocurile la jocuri: „Until Dawn” este și film, și joc.
    static func isKind(_ kind: MediaKind, title: String, description: String?, extract: String?) -> Bool {
        let d = (description ?? "").lowercased(), t = title.lowercased()
        // Liste, premii și muzică despre un film, nu filmul.
        if t.hasPrefix("list of") || t.hasPrefix("lists of") || t.contains("accolades") || t.range(of: #"\((soundtrack|score|film score|album|song|franchise|film series|book|novel|character)\)"#, options: .regularExpression) != nil { return false }
        if t.contains("film)") { return kind == .movie }
        if t.contains("video game)") { return kind == .game }
        var s = d.isEmpty ? String((extract ?? "").lowercased().prefix(200)) : d
        if s.contains("series") && !s.contains("in the") || s.contains("franchise") || s.contains("soundtrack") || s.contains("disambiguation") { return false }
        // „film director”, „film score”, „game developer”: oameni, muzică și firme.
        s = s.replacingOccurrences(of: #"\b(film|game)s? (scores?|soundtracks?|directors?|producers?|composers?|critics?|actors?|actress(es)?|studios?|compan(y|ies)|festivals?|awards?|characters?|developers?|publishers?|designers?|consoles?|engines?)\b"#, with: "", options: .regularExpression)
        guard kind == .movie else { return s.contains("game") }
        guard let film = s.range(of: #"\bfilm\b"#, options: .regularExpression) else { return false }
        // „Song from the 2023 film…”, „Characters in the film…”
        return s[..<film.lowerBound].range(of: #"\b(albums?|songs?|singles?|characters?|books?|novels?|props?|accolades|awards?)\b.*\b(from|for|in|of|to|by|about)\b"#, options: .regularExpression) == nil
    }

    /// `nil` când Wikipedia spune că e ocupată (răspunde cu 200 și un obiect `error`).
    static func parseWikipedia(_ d: Data, kind: MediaKind) throws -> [MetaResult]? {
        struct R: Decodable { var error: E?; var query: Q? }
        struct E: Decodable { var code: String }
        struct Q: Decodable { var pages: [String: P]? }
        struct P: Decodable { var title: String; var index: Int?; var description: String?; var extract: String?; var thumbnail: Th?; var fullurl: String? }
        struct Th: Decodable { var source: String }
        let r = try JSONDecoder().decode(R.self, from: d)
        if r.error != nil { return nil }
        return (r.query?.pages ?? [:]).values.sorted { ($0.index ?? 99) < ($1.index ?? 99) }
            .filter { isKind(kind, title: $0.title, description: $0.description, extract: $0.extract) }.map { p in
            let hint = "\(p.title) \(p.description ?? "") \((p.extract ?? "").prefix(200))"
            let y = hint.range(of: #"\b(19|20)\d\d\b"#, options: .regularExpression).flatMap { Int(hint[$0]) }
            return MetaResult(title: p.title.replacingOccurrences(of: #"\s*\([^)]*\)$"#, with: "", options: .regularExpression),
                              year: y, summary: (p.extract ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                              posters: [p.thumbnail?.source].compactMap { $0 }, sourceURL: p.fullurl, source: "Wikipedia")
        }
    }
}
