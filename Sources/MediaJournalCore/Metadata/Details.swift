import Foundation

extension MetadataService {
    /// Adaugă scorul public, distribuția, durata și imaginile late. Nu aruncă: ce nu se găsește rămâne gol.
    public func details(for r: MetaResult, kind: MediaKind) async -> MetaResult {
        var r = r
        switch kind {
        case .series:
            if let id = Self.number(after: "/shows/", r.sourceURL), let d = try? await get(URLRequest(url: Self.url("https://api.tvmaze.com/shows/\(id)",
                [("embed[]", "cast"), ("embed[]", "images"), ("embed[]", "crew")]))) { try? Self.addTVmaze(d, to: &r) }
        case .movie:
            if let e = await wikidata(for: r) { await add(e, to: &r, kind: kind) }
        case .game:
            var steamID = Self.number(after: "/app/", r.sourceURL)
            let entity: Wikidata?
            if let steamID { entity = await wikidata(steam: steamID) } else { entity = await wikidata(for: r) }
            if let entity { await add(entity, to: &r, kind: kind); steamID = steamID ?? entity.steam }
            if let steamID { await addSteam(steamID, to: &r) }
        case .anime, .manga:
            let manga = kind == .manga
            if let id = Self.number(after: manga ? "/manga/" : "/anime/", r.sourceURL), r.publicScore == nil || r.summary.isEmpty,
               let m = try? await anilist("query($id:Int){Page(perPage:1){media(id:$id){\(Self.anilistFields)}}}", ["id": id], manga: manga).first { r.absorb(m) }
        case .book:
            await addBook(&r)
        }
        if let id = r.imdbID {
            if let s = await imdb?.rating(id) { r.setScore(s.score, "IMDb", votes: s.votes) }
            if kind == .movie || kind == .series {
                let base = "https://images.metahub.space"
                if kind == .movie { r.posters.insert("\(base)/poster/medium/\(id)/img", at: 0) }
                r.backdrops.append("\(base)/background/medium/\(id)/img")
            }
        }
        r.posters = Self.unique(r.posters); r.backdrops = Self.unique(r.backdrops)
        return r
    }

    /// Scorul IMDb la zi, din copia locală a setului oficial.
    public func imdbRating(_ id: String) async -> IMDbRatings.Rating? { await imdb?.rating(id) }

    static func number(after key: String, _ url: String?) -> Int? {
        guard let url, let r = url.range(of: key) else { return nil }
        return Int(url[r.upperBound...].prefix { $0.isNumber })
    }
    static func unique(_ a: [String]) -> [String] { var s = Set<String>(); return a.filter { s.insert($0).inserted } }

    // MARK: TVmaze

    static func addTVmaze(_ d: Data, to r: inout MetaResult) throws {
        struct S: Decodable { var averageRuntime: Int?; var externals: X?; var rating: R?; var _embedded: E? }
        struct X: Decodable { var imdb: String? }
        struct R: Decodable { var average: Double? }
        struct E: Decodable { var cast: [C]?; var crew: [W]?; var images: [I]? }
        struct C: Decodable { var person: P }; struct P: Decodable { var name: String }
        struct W: Decodable { var type: String; var person: P }
        struct I: Decodable { var type: String?; var resolutions: Z? }
        struct Z: Decodable { var original: U? }; struct U: Decodable { var url: String }
        let s = try JSONDecoder().decode(S.self, from: d)
        r.runtime = s.averageRuntime ?? r.runtime
        r.imdbID = s.externals?.imdb ?? r.imdbID
        r.setScore(s.rating?.average, "TVmaze")
        r.cast = Array(unique((s._embedded?.cast ?? []).map(\.person.name)).prefix(8))
        if r.creator.isEmpty { r.creator = unique((s._embedded?.crew ?? []).filter { $0.type == "Creator" }.map(\.person.name)).prefix(3).joined(separator: ", ") }
        r.backdrops = (s._embedded?.images ?? []).filter { $0.type == "background" }.compactMap { $0.resolutions?.original?.url }.prefix(3) + r.backdrops
    }

    // MARK: Wikidata

    struct Wikidata: Equatable {
        var imdb: [String] = [], directors: [String] = [], developers: [String] = [], cast: [String] = []
        var runtime: Int?, steam: Int?
        /// Medii din 100 (cea mai mare dintre platforme).
        var metacritic: Double?, openCritic: Double?
    }

    private func wikidata(for r: MetaResult) async -> Wikidata? {
        guard let u = r.sourceURL, let t = u.components(separatedBy: "/wiki/").last, u.contains("wikipedia.org"), let title = t.removingPercentEncoding,
              let d = await wikiGet("https://en.wikipedia.org/w/api.php", [("action", "query"), ("redirects", "1"), ("prop", "pageprops"), ("ppprop", "wikibase_item"),
                                                                       ("titles", title.replacingOccurrences(of: "_", with: " ")), ("format", "json")]),
              let q = Self.parseItemID(d) else { return nil }
        return await entity(q)
    }
    private func wikidata(steam id: Int) async -> Wikidata? {
        guard let d = await wikiGet("https://www.wikidata.org/w/api.php", [("action", "query"), ("list", "search"), ("srsearch", "haswbstatement:P1733=\(id)"), ("format", "json")]) else { return nil }
        struct R: Decodable { var query: Q? }; struct Q: Decodable { var search: [H] }; struct H: Decodable { var title: String }
        guard let q = try? JSONDecoder().decode(R.self, from: d).query?.search.first?.title else { return nil }
        return await entity(q)
    }
    private func entity(_ q: String) async -> Wikidata? {
        await wikiGet("https://www.wikidata.org/w/api.php", [("action", "wbgetentities"), ("ids", q), ("props", "claims"), ("format", "json")]).flatMap { Self.parseEntity($0, q) }
    }
    private func wikiGet(_ base: String, _ q: [(String, String)]) async -> Data? {
        try? await wiki.wait()
        return try? await get(URLRequest(url: Self.url(base, q)))
    }

    static func parseItemID(_ d: Data) -> String? {
        struct R: Decodable { var query: Q? }; struct Q: Decodable { var pages: [String: P] }
        struct P: Decodable { var pageprops: X? }; struct X: Decodable { var wikibase_item: String? }
        return (try? JSONDecoder().decode(R.self, from: d))?.query?.pages.values.compactMap { $0.pageprops?.wikibase_item }.first
    }

    static func parseEntity(_ d: Data, _ q: String) -> Wikidata? {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let es = o["entities"] as? [String: Any],
              let claims = (es[q] as? [String: Any])?["claims"] as? [String: Any] else { return nil }
        func values(_ p: String) -> [Any] {
            (claims[p] as? [[String: Any]] ?? []).filter { $0["rank"] as? String != "deprecated" }
                .compactMap { (($0["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any])?["value"] }
        }
        func items(_ p: String) -> [String] { values(p).compactMap { ($0 as? [String: Any])?["id"] as? String } }
        var w = Wikidata()
        w.imdb = values("P345").compactMap { $0 as? String }.filter { $0.hasPrefix("tt") }
        w.directors = Array(items("P57").prefix(2))
        w.developers = Array(items("P178").prefix(2))
        w.cast = Array(items("P161").prefix(8))
        // Doar valorile date în minute.
        w.runtime = values("P2047").compactMap { $0 as? [String: Any] }.first { ($0["unit"] as? String)?.hasSuffix("/Q7727") == true }
            .flatMap { ($0["amount"] as? String).flatMap(Double.init) }.map { Int($0) }
        w.steam = values("P1733").compactMap { ($0 as? String).flatMap(Int.init) }.first
        func review(_ who: String) -> Double? { (claims["P444"] as? [[String: Any]] ?? []).compactMap { c -> Double? in
            guard c["rank"] as? String != "deprecated",
                  let by = (c["qualifiers"] as? [String: Any])?["P447"] as? [[String: Any]],
                  by.contains(where: { (($0["datavalue"] as? [String: Any])?["value"] as? [String: Any])?["id"] as? String == who }),
                  let v = ((c["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any])?["value"] as? String, v.hasSuffix("/100") else { return nil }
            return Double(v.dropLast(4))
        }.max() }
        w.metacritic = review("Q150248"); w.openCritic = review("Q21039459")
        return w
    }

    private func add(_ w: Wikidata, to r: inout MetaResult, kind: MediaKind) async {
        // Uneori sunt mai multe ID-uri; contează cel cu cele mai multe voturi.
        var best: (String, Int)?
        for id in w.imdb { let v = await imdb?.rating(id)?.votes ?? -1; if v > best?.1 ?? -2 { best = (id, v) } }
        r.imdbID = best?.0 ?? r.imdbID
        r.setScore(w.openCritic.map { $0 / 10 }, "OpenCritic")
        r.setScore(w.metacritic.map { $0 / 10 }, "Metacritic")
        if kind == .movie { r.runtime = w.runtime ?? r.runtime }
        let people = kind == .movie ? w.directors : w.developers
        let need = kind == .movie ? people + w.cast : people
        guard !need.isEmpty, let d = await wikiGet("https://www.wikidata.org/w/api.php", [("action", "wbgetentities"), ("ids", Self.unique(need).joined(separator: "|")),
                                                                                       ("props", "labels"), ("languages", "en|mul"), ("format", "json")]) else { return }
        let names = Self.parseLabels(d)
        if r.creator.isEmpty { r.creator = people.compactMap { names[$0] }.joined(separator: ", ") }
        if kind == .movie, r.cast.isEmpty { r.cast = w.cast.compactMap { names[$0] } }
    }

    static func parseLabels(_ d: Data) -> [String: String] {
        struct R: Decodable { var entities: [String: E]? }; struct E: Decodable { var labels: [String: L]? }; struct L: Decodable { var value: String }
        return ((try? JSONDecoder().decode(R.self, from: d))?.entities ?? [:]).compactMapValues { ($0.labels?["en"] ?? $0.labels?["mul"])?.value }
    }

    // MARK: Steam

    private func addSteam(_ id: Int, to r: inout MetaResult) async {
        guard let d = try? await get(URLRequest(url: Self.url("https://store.steampowered.com/api/appdetails", [("appids", "\(id)"), ("l", "english")]))),
              Self.addSteamDetails(d, id, to: &r) else { return }
        // Adresele reale ale coperților (jocurile noi nu mai au adrese previzibile) și recenziile.
        let q = #"{"ids":[{"appid":\#(id)}],"context":{"language":"english","country_code":"RO"},"data_request":{"include_assets":true,"include_reviews":true}}"#
        if let v = try? await get(URLRequest(url: Self.url("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/", [("input_json", q)]))) { Self.addSteamAssets(v, to: &r) }
    }

    static func addSteamDetails(_ d: Data, _ id: Int, to r: inout MetaResult) -> Bool {
        struct W: Decodable { var data: S? }
        struct S: Decodable { var metacritic: M?; var developers: [String]?; var genres: [G]?; var release_date: D?; var short_description: String?; var screenshots: [P]? }
        struct M: Decodable { var score: Double }; struct G: Decodable { var description: String }
        struct D: Decodable { var date: String? }; struct P: Decodable { var path_full: String }
        guard let s = try? JSONDecoder().decode([String: W].self, from: d)["\(id)"]?.data else { return false }
        r.setScore(s.metacritic.map { $0.score / 10 }, "Metacritic")
        if r.creator.isEmpty { r.creator = (s.developers ?? []).prefix(2).joined(separator: ", ") }
        if r.genres.isEmpty { r.genres = Array((s.genres ?? []).map(\.description).prefix(3)) }
        if r.summary.isEmpty { r.summary = plain(s.short_description) }
        if r.year == nil { r.year = s.release_date?.date.flatMap { t in t.range(of: #"\b(19|20)\d\d\b"#, options: .regularExpression).flatMap { Int(t[$0]) } } }
        r.backdrops += (s.screenshots ?? []).prefix(3).map(\.path_full)
        // Coperta verticală de pe Steam este mai clară decât miniatura Wikipedia.
        r.posters = steamPosters(id).filter { $0.contains("600x900") } + r.posters
        return true
    }

    /// Coperta verticală, imaginea lată și procentul de recenzii pozitive (doar când sunt destule).
    static func addSteamAssets(_ d: Data, to r: inout MetaResult) {
        struct R: Decodable { var response: S }; struct S: Decodable { var store_items: [I]? }
        struct I: Decodable { var assets: A?; var reviews: V? }
        struct A: Decodable { var asset_url_format: String?; var library_capsule_2x: String?; var library_capsule: String?; var library_hero_2x: String?; var library_hero: String? }
        struct V: Decodable { var summary_filtered: F? }; struct F: Decodable { var review_count: Int?; var percent_positive: Double? }
        guard let i = try? JSONDecoder().decode(R.self, from: d).response.store_items?.first else { return }
        if let a = i.assets, let f = a.asset_url_format {
            func urls(_ n: [String?]) -> [String] {
                n.compactMap { $0 }.map { "https://shared.akamai.steamstatic.com/store_item_assets/" + f.replacingOccurrences(of: "${FILENAME}", with: $0) }
            }
            r.posters = urls([a.library_capsule_2x, a.library_capsule]) + r.posters
            r.backdrops = urls([a.library_hero_2x, a.library_hero]) + r.backdrops
        }
        if r.publicScore == nil, let v = i.reviews?.summary_filtered, let n = v.review_count, n >= 50 { r.setScore(v.percent_positive.map { $0 / 10 }, "Steam", votes: n) }
    }

    // MARK: Open Library

    private func addBook(_ r: inout MetaResult) async {
        guard let u = r.sourceURL, let k = u.range(of: "/works/OL") else { return }
        let key = String(u[k.lowerBound...])
        if r.publicScore == nil, let m = try? await openLibrary("key:\(key)").first { r.absorb(m) }
        if r.summary.isEmpty, let d = try? await get(URLRequest(url: URL(string: "https://openlibrary.org\(key).json")!)) { r.summary = Self.parseBookSummary(d) }
    }
    static func parseBookSummary(_ d: Data) -> String {
        let o = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["description"]
        let t = plain(o as? String ?? (o as? [String: Any])?["value"] as? String)
        return (t.components(separatedBy: "\n----").first ?? t).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension MetaResult {
    /// Preia din `o` ce lipsește, plus scorul.
    mutating func absorb(_ o: MetaResult) {
        if year == nil { year = o.year }
        if genres.isEmpty { genres = o.genres }
        if summary.isEmpty { summary = o.summary }
        if creator.isEmpty { creator = o.creator }
        if total == nil { total = o.total }
        if runtime == nil { runtime = o.runtime }
        posters += o.posters; backdrops += o.backdrops
        if o.publicScore != nil { publicScore = o.publicScore; publicScoreSource = o.publicScoreSource; publicVotes = o.publicVotes }
    }

    /// Reface rezultatul unui titlu din jurnal, ca să i se poată relua detaliile.
    public init?(item i: MediaItem) {
        guard let u = i.sourceURL else { return nil }
        let names = ["tvmaze.com": "TVmaze", "wikipedia.org": "Wikipedia", "anilist.co": "AniList", "steampowered.com": "Steam", "openlibrary.org": "Open Library"]
        guard let s = names.first(where: { u.contains($0.key) })?.value else { return nil }
        self.init(title: i.title, year: i.releaseYear, sourceURL: u, source: s)
        imdbID = i.imdbID
    }
}
