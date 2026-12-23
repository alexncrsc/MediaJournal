import Foundation

public struct MetaResult: Codable, Hashable, Sendable, Identifiable {
    public var id: String { source + "|" + (sourceURL ?? title) }
    public var title: String
    public var year: Int?
    public var genres: [String] = []
    public var summary = ""
    /// Variante de poster, de la cea mai bună la cea de rezervă.
    public var posters: [String] = []
    public var creator = ""
    public var total: Int?
    public var sourceURL: String?
    public var source: String
    public var imdbID: String?
    public var publicScore: Double?
    public var publicScoreSource: String?
    public var publicVotes: Int?
    public var runtime: Int?
    public var cast: [String] = []
    public var backdrops: [String] = []

    public init(title: String, year: Int? = nil, genres: [String] = [], summary: String = "", posters: [String] = [], creator: String = "",
                total: Int? = nil, sourceURL: String? = nil, source: String) {
        self.title = title; self.year = year; self.genres = genres; self.summary = summary; self.posters = posters
        self.creator = creator; self.total = total; self.sourceURL = sourceURL; self.source = source
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(title: try c.decode(String.self, forKey: .title), year: try c.decodeIfPresent(Int.self, forKey: .year),
                  genres: try c.decodeIfPresent([String].self, forKey: .genres) ?? [], summary: try c.decodeIfPresent(String.self, forKey: .summary) ?? "",
                  posters: try c.decodeIfPresent([String].self, forKey: .posters) ?? [], creator: try c.decodeIfPresent(String.self, forKey: .creator) ?? "",
                  total: try c.decodeIfPresent(Int.self, forKey: .total), sourceURL: try c.decodeIfPresent(String.self, forKey: .sourceURL),
                  source: try c.decodeIfPresent(String.self, forKey: .source) ?? "")
        imdbID = try c.decodeIfPresent(String.self, forKey: .imdbID)
        publicScore = try c.decodeIfPresent(Double.self, forKey: .publicScore)
        publicScoreSource = try c.decodeIfPresent(String.self, forKey: .publicScoreSource)
        publicVotes = try c.decodeIfPresent(Int.self, forKey: .publicVotes)
        runtime = try c.decodeIfPresent(Int.self, forKey: .runtime)
        cast = try c.decodeIfPresent([String].self, forKey: .cast) ?? []
        backdrops = try c.decodeIfPresent([String].self, forKey: .backdrops) ?? []
    }

    mutating func setScore(_ s: Double?, _ source: String, votes: Int? = nil) {
        guard let s, s > 0 else { return }
        publicScore = (s * 10).rounded() / 10; publicScoreSource = source; publicVotes = votes
    }
}

public typealias Fetch = @Sendable (URLRequest) async throws -> (Data, Int)

public enum MetadataError: LocalizedError {
    case http(Int), busy
    public var errorDescription: String? {
        switch self {
        case .http(let c): "Sursa a răspuns cu eroarea \(c)."
        case .busy: "Wikipedia este ocupată acum. Încearcă din nou peste un minut."
        }
    }
}

/// Spațiază cererile către Wikipedia.
actor Pacer {
    private var next = Date.distantPast
    let gap: TimeInterval
    init(gap: TimeInterval) { self.gap = gap }
    func wait() async throws {
        let slot = max(next, Date())
        next = slot.addingTimeInterval(gap)
        let d = slot.timeIntervalSinceNow
        if d > 0 { try await Task.sleep(for: .seconds(d)) }
    }
}

public struct MetadataService: Sendable {
    let fetch: Fetch
    let wiki: Pacer
    let retryDelay: Double
    let imdb: IMDbRatings?

    /// `cache` este dosarul unde se păstrează local setul oficial de scoruri IMDb.
    public init(fetch: Fetch? = nil, cache: URL? = nil, wikiGap: TimeInterval = 0.5, retryDelay: Double = 2) {
        self.fetch = fetch ?? { req in
            let (d, r) = try await URLSession.shared.data(for: req)
            return (d, (r as? HTTPURLResponse)?.statusCode ?? 0)
        }
        wiki = Pacer(gap: wikiGap)
        imdb = cache.map { [fetch = self.fetch] in IMDbRatings(dir: $0, fetch: fetch) }
        self.retryDelay = retryDelay
    }

    public func search(_ query: String, kind: MediaKind, year: Int? = nil) async throws -> [MetaResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let found: [MetaResult]
        switch kind {
        case .series:
            found = try await tvmaze(q)
        case .anime, .manga:
            found = try await anilist(q, manga: kind == .manga)
        case .game:
            found = try await merge({ try await steam(q) }, { try await wikipedia(q, suffix: "video game", kind: .game) })
        case .movie:
            found = try await wikipedia(q, suffix: year.map { "\($0) film" } ?? "film", kind: .movie)
        case .book:
            found = try await openLibrary(q)
        }
        return Self.rank(found, query: q, year: year)
    }

    /// Cel mai bun rezultat, doar dacă titlul chiar seamănă.
    public func best(_ query: String, title: String, kind: MediaKind, year: Int?) async throws -> MetaResult? {
        let list = Self.rank(try await search(query, kind: kind, year: year), query: title, year: year)
        guard let r = list.first(where: { !$0.posters.isEmpty }) else { return nil }
        return Self.score(r, query: title, year: year) >= 0.6 ? r : nil
    }

    private func merge(_ a: @Sendable () async throws -> [MetaResult],
                       _ b: @Sendable () async throws -> [MetaResult]) async throws -> [MetaResult] {
        // Dacă una dintre surse cade, rămâne cealaltă.
        async let x = Self.attempt(a)
        async let y = Self.attempt(b)
        let (rx, ry) = await (x, y)
        if case .failure(let e) = rx, (try? ry.get())?.isEmpty ?? true { throw e }
        return ((try? rx.get()) ?? []) + ((try? ry.get()) ?? [])
    }
    private static func attempt(_ f: @Sendable () async throws -> [MetaResult]) async -> Result<[MetaResult], Error> {
        do { return .success(try await f()) } catch { return .failure(error) }
    }

    // MARK: potrivire

    static func score(_ r: MetaResult, query: String, year: Int?) -> Double {
        let a = normalizedTitle(r.title), b = normalizedTitle(query)
        let wa = Set(a.split(separator: " ")), wb = Set(b.split(separator: " "))
        var s: Double
        if a == b { s = 1 } else {
            let common = Double(wa.intersection(wb).count)
            let jaccard = common / Double(max(wa.union(wb).count, 1))
            let cover = common / Double(max(wb.count, 1))
            s = jaccard * 0.6 + cover * 0.35
        }
        if let y = year, let ry = r.year { s += abs(y - ry) <= 1 ? 0.15 : -0.25 }
        if r.posters.isEmpty { s -= 0.2 }
        if a.contains("soundtrack") && !b.contains("soundtrack") { s -= 0.5 }
        return s
    }
    static func rank(_ list: [MetaResult], query: String, year: Int?) -> [MetaResult] {
        list.enumerated().map { ($0.offset, $0.element, score($0.element, query: query, year: year)) }
            .sorted { ($0.2, -$0.0) > ($1.2, -$1.0) }.map(\.1)
    }

    // MARK: cereri

    static func url(_ base: String, _ q: [(String, String)]) -> URL {
        var c = URLComponents(string: base)!
        c.queryItems = q.map { URLQueryItem(name: $0.0, value: $0.1) }
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }
    func get(_ req: URLRequest) async throws -> Data {
        var req = req
        req.timeoutInterval = 20
        req.setValue("MediaJournal/1.0 (personal macOS app)", forHTTPHeaderField: "User-Agent")
        for attempt in 0..<3 {
            let (d, code) = try await fetch(req)
            if (200..<300).contains(code) { return d }
            guard code == 429 || code >= 500, attempt < 2 else { throw MetadataError.http(code) }
            try await Task.sleep(for: .seconds(retryDelay * Double(attempt + 1)))
        }
        throw MetadataError.busy
    }

    func tvmaze(_ q: String) async throws -> [MetaResult] {
        try Self.parseTVmaze(await get(URLRequest(url: Self.url("https://api.tvmaze.com/search/shows", [("q", q)]))))
    }
    func anilist(_ q: String, manga: Bool) async throws -> [MetaResult] {
        let gql = """
        query($s:String,$t:MediaType){Page(perPage:8){media(search:$s,type:$t,isAdult:false){\
        \(Self.anilistFields)}}}
        """
        return try await anilist(gql, ["s": q, "t": manga ? "MANGA" : "ANIME"], manga: manga)
    }
    static let anilistFields = """
    title{romaji english}startDate{year}genres episodes chapters duration averageScore bannerImage description(asHtml:false)\
    coverImage{extraLarge large}siteUrl stats{scoreDistribution{amount}}studios(isMain:true){nodes{name}}staff(perPage:4){edges{role node{name{full}}}}
    """
    func anilist(_ gql: String, _ vars: [String: Any], manga: Bool) async throws -> [MetaResult] {
        var r = URLRequest(url: URL(string: "https://graphql.anilist.co")!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["query": gql, "variables": vars])
        return try Self.parseAniList(await get(r), manga: manga)
    }
    func steam(_ q: String) async throws -> [MetaResult] {
        try Self.parseSteam(await get(URLRequest(url: Self.url("https://store.steampowered.com/api/storesearch/", [("term", q), ("cc", "ro"), ("l", "english")]))))
    }
    func openLibrary(_ q: String) async throws -> [MetaResult] {
        try Self.parseOpenLibrary(await get(URLRequest(url: Self.url("https://openlibrary.org/search.json", [
            ("q", q), ("limit", "10"), ("fields", "key,title,author_name,first_publish_year,cover_i,number_of_pages_median,ratings_average,ratings_count")]))))
    }
    func wikipedia(_ q: String, suffix: String, kind: MediaKind) async throws -> [MetaResult] {
        let common = [("action", "query"), ("prop", "pageimages|description|extracts|info"), ("inprop", "url"), ("piprop", "thumbnail"),
                      ("pithumbsize", "600"), ("pilicense", "any"), ("pilimit", "8"), ("exintro", "1"), ("explaintext", "1"),
                      ("exchars", "500"), ("exlimit", "8"), ("format", "json")]
        let full = [("generator", "search"), ("gsrlimit", "8"), ("gsrsearch", "\(q) \(suffix)")]
        for attempt in 0..<4 {
            // La ultima încercare folosește căutarea după prefix, care rămâne disponibilă când cealaltă e ocupată.
            let gen = attempt < 3 ? full : [("generator", "prefixsearch"), ("gpslimit", "8"), ("gpssearch", q)]
            try await wiki.wait()
            let d = try await get(URLRequest(url: Self.url("https://en.wikipedia.org/w/api.php", common + gen)))
            if let r = try Self.parseWikipedia(d, kind: kind) { return r }
            try await Task.sleep(for: .seconds(retryDelay * Double(attempt + 1)))
        }
        throw MetadataError.busy
    }
}
