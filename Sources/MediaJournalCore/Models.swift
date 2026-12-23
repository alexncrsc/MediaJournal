import Foundation

public enum MediaKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case series, movie, game, anime, manga, book
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .series: "Seriale"; case .movie: "Filme"; case .game: "Jocuri"; case .anime: "Anime"
        case .manga: "Manga"; case .book: "Cărți"
        }
    }
    public var singular: String {
        switch self {
        case .series: "Serial"; case .movie: "Film"; case .game: "Joc"; case .anime: "Anime"
        case .manga: "Manga"; case .book: "Carte"
        }
    }
    public var icon: String {
        switch self {
        case .series: "tv.fill"; case .movie: "film.fill"; case .game: "gamecontroller.fill"
        case .anime: "sparkles.tv.fill"; case .manga: "book.pages.fill"; case .book: "books.vertical.fill"
        }
    }
    /// Culorile din Excel.
    public var hex: UInt32 {
        switch self {
        case .series: 0x0891B2; case .movie: 0xE11D48; case .game: 0x16A34A; case .anime: 0x7C3AED
        case .manga: 0xEA580C; case .book: 0x2563EB
        }
    }
    public var statuses: [Status] {
        self == .game ? Status.allCases : Status.allCases.filter { $0 != .cantEnd }
    }
}

public enum Status: String, Codable, CaseIterable, Sendable, Identifiable {
    case ongoing = "Ongoing", finished = "Finished", planned = "Planned"
    case onHold = "On Hold", dropped = "Dropped", cantEnd = "Can't End"
    public var id: String { rawValue }
    public var icon: String {
        switch self {
        case .ongoing: "play.fill"; case .finished: "checkmark"; case .planned: "bookmark.fill"
        case .onHold: "pause.fill"; case .dropped: "xmark"; case .cantEnd: "infinity"
        }
    }
}

public struct MediaItem: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var kind: MediaKind
    public var title: String
    public var status: Status
    public var rating: Double?
    public var enjoyment: Double?
    public var opinion = ""
    public var notes = ""
    public var genres: [String] = []
    public var platform = ""
    public var creator = ""
    public var volume = ""
    public var season: Int?
    public var episode: Int?
    public var chapter: Int?
    public var page: Int?
    public var total: Int?
    public var hours: Double?
    public var years: [Int] = []
    /// Vrei să îl reiei, deși are deja alt status.
    public var wantsAgain = false
    public var releaseYear: Int?
    public var summary = ""
    public var posterURL: String?
    public var posterFile: String?
    public var sourceURL: String?
    public var imdbID: String?
    /// Scorul public, pe scara 0-10, împreună cu sursa lui reală.
    public var publicScore: Double?
    public var publicScoreSource: String?
    public var publicVotes: Int?
    /// Durata în minute.
    public var runtime: Int?
    public var cast: [String] = []
    public var backdropURL: String?
    public var backdropFile: String?
    public var startedAt: Date?
    public var finishedAt: Date?
    public var addedAt = Date()
    public var updatedAt = Date()

    /// A fost început vreodată; anii lui nu se mai înlocuiesc când pleacă de pe Planned.
    public var began = false
    /// Starea de dinaintea ultimei schimbări, ca o apăsare greșită să se poată întoarce în aceeași zi.
    public var before: Before?
    public struct Before: Codable, Hashable, Sendable {
        var status: Status, years: [Int], startedAt: Date?, finishedAt: Date?, wantsAgain: Bool, began: Bool, at: Date
    }

    public init(kind: MediaKind, title: String, status: Status = .planned, rating: Double? = nil, years: [Int] = []) {
        self.kind = kind; self.title = title; self.status = status; self.rating = rating; self.years = years
    }

    // Câmpurile lipsă primesc valori implicite, ca fișierele vechi să se deschidă și peste ani.
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        kind = try c.decode(MediaKind.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        status = try c.decode(Status.self, forKey: .status)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        rating = try c.decodeIfPresent(Double.self, forKey: .rating)
        enjoyment = try c.decodeIfPresent(Double.self, forKey: .enjoyment)
        opinion = try c.decodeIfPresent(String.self, forKey: .opinion) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        genres = try c.decodeIfPresent([String].self, forKey: .genres) ?? []
        platform = try c.decodeIfPresent(String.self, forKey: .platform) ?? ""
        creator = try c.decodeIfPresent(String.self, forKey: .creator) ?? ""
        volume = try c.decodeIfPresent(String.self, forKey: .volume) ?? ""
        season = try c.decodeIfPresent(Int.self, forKey: .season)
        episode = try c.decodeIfPresent(Int.self, forKey: .episode)
        chapter = try c.decodeIfPresent(Int.self, forKey: .chapter)
        page = try c.decodeIfPresent(Int.self, forKey: .page)
        total = try c.decodeIfPresent(Int.self, forKey: .total)
        hours = try c.decodeIfPresent(Double.self, forKey: .hours)
        years = try c.decodeIfPresent([Int].self, forKey: .years) ?? []
        wantsAgain = try c.decodeIfPresent(Bool.self, forKey: .wantsAgain) ?? false
        releaseYear = try c.decodeIfPresent(Int.self, forKey: .releaseYear)
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        posterURL = try c.decodeIfPresent(String.self, forKey: .posterURL)
        posterFile = try c.decodeIfPresent(String.self, forKey: .posterFile)
        sourceURL = try c.decodeIfPresent(String.self, forKey: .sourceURL)
        imdbID = try c.decodeIfPresent(String.self, forKey: .imdbID)
        publicScore = try c.decodeIfPresent(Double.self, forKey: .publicScore)
        publicScoreSource = try c.decodeIfPresent(String.self, forKey: .publicScoreSource)
        publicVotes = try c.decodeIfPresent(Int.self, forKey: .publicVotes)
        runtime = try c.decodeIfPresent(Int.self, forKey: .runtime)
        cast = try c.decodeIfPresent([String].self, forKey: .cast) ?? []
        backdropURL = try c.decodeIfPresent(String.self, forKey: .backdropURL)
        backdropFile = try c.decodeIfPresent(String.self, forKey: .backdropFile)
        startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt)
        finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? addedAt
        began = try c.decodeIfPresent(Bool.self, forKey: .began) ?? false
        before = try c.decodeIfPresent(Before.self, forKey: .before)
        sanitize()
    }

    /// Ține numerele în limite cu sens; o valoare uriașă sau negativă nu poate strica jurnalul.
    public mutating func sanitize() {
        func cap(_ n: Int?) -> Int? { n.map { min(max($0, 0), 1_000_000) } }
        season = cap(season); episode = cap(episode); chapter = cap(chapter); page = cap(page); total = cap(total)
        if let h = hours { hours = h.isFinite ? min(max(h, 0), 1_000_000) : nil }
        if let r = rating { rating = r.isFinite ? min(max(r, 0), 10) : nil }
        if let e = enjoyment { enjoyment = e.isFinite ? min(max(e, 0), 10) : nil }
        if let y = releaseYear, !(-4000...3000).contains(y) { releaseYear = nil }
    }

    static let chatNote = "Recomandat în chat: "
    /// De ce a fost recomandat, notat la adăugarea din chat.
    public mutating func noteRecommendation(_ why: String) { notes = why.isEmpty ? "" : Self.chatNote + why }

    /// Are ceva scris de tine, deci nu se șterge fără să ceri asta.
    public var hasMyInput: Bool {
        rating != nil || enjoyment != nil || season != nil || episode != nil || chapter != nil || page != nil || hours != nil
            || !opinion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || notes.hasPrefix(Self.chatNote))
    }
    public var inBucketList: Bool { status == .planned || wantsAgain }

    /// Scorul public, doar când vine din destule voturi ca să poată fi comparat.
    public var trustedScore: Double? { (publicVotes ?? .max) >= 100 ? publicScore : nil }
    public var platformText: String { platforms.joined(separator: ", ") }

    public var platforms: [String] {
        platform.split(separator: ",").map { Self.canonicalPlatform($0.trimmingCharacters(in: .whitespaces)) }.filter { !$0.isEmpty }
    }
    static func canonicalPlatform(_ s: String) -> String {
        switch s.lowercased().replacingOccurrences(of: " ", with: "") {
        case "playstation5", "ps5": "PS5"
        case "playstation4", "ps4": "PS4"
        case "steamdeck": "Steam Deck"
        default: s
        }
    }

    public var progressText: String? {
        func of(_ n: Int, _ unit: String) -> String { total.map { "\(unit) \(n) din \($0)" } ?? "\(unit) \(n)" }
        switch kind {
        case .series:
            let s = season.map { "Sezonul \($0)" }, e = episode.map { "episodul \($0)" }
            let joined = [s, e].compactMap { $0 }.joined(separator: ", ")
            return joined.isEmpty ? nil : joined.prefix(1).uppercased() + joined.dropFirst()
        case .anime: return episode.map { of($0, "Episodul") }
        case .manga: return chapter.map { of($0, "Capitolul") }
        case .book: return page.map { of($0, "Pagina") }
        case .game: return hours.map(hoursText)
        case .movie: return nil
        }
    }

    /// +1 pe unitatea principală a categoriei.
    public mutating func advance() {
        switch kind {
        case .series, .anime: episode = (episode ?? 0) + 1
        case .manga: chapter = (chapter ?? 0) + 1
        case .book: page = (page ?? 0) + 10
        case .game: hours = (hours ?? 0) + 1
        case .movie: break
        }
    }
    public var advanceLabel: String? {
        switch kind {
        case .series, .anime: "+1 episod"; case .manga: "+1 capitol"
        case .book: "+10 pagini"; case .game: "+1 oră"; case .movie: nil
        }
    }

    /// Schimbă statusul și ține anii la zi.
    public mutating func setStatus(_ new: Status, year: Int, now: Date = Date()) {
        // „Finished” din nou, pe un titlu pe care voiai să îl reiei, înseamnă încă o terminare.
        guard new != status || (new == .finished && wantsAgain) else { return }
        let old = status, cal = Calendar.current
        // Te-ai întors în aceeași zi la statusul dinainte: a fost o apăsare greșită.
        if let b = before, b.status == new, cal.isDate(b.at, inSameDayAs: now) {
            status = new; years = b.years; startedAt = b.startedAt; finishedAt = b.finishedAt; wantsAgain = b.wantsAgain; began = b.began
            before = nil; updatedAt = now
            return
        }
        before = new == old ? nil : Before(status: old, years: years, startedAt: startedAt, finishedAt: finishedAt, wantsAgain: wantsAgain, began: began, at: now)
        if old != .planned { began = true }
        status = new
        if [.ongoing, .finished, .cantEnd].contains(new) { wantsAgain = false }
        switch new {
        case .ongoing, .finished, .cantEnd:
            if old == .planned && !began { years = [year] } else if !years.contains(year) { years = (years + [year]).sorted() }
        default: break
        }
        if new == .ongoing {
            if startedAt == nil { startedAt = now }
            // Un „Finished” apăsat din greșeală azi nu lasă în urmă o dată de final.
            if let f = finishedAt, cal.isDate(f, inSameDayAs: now) { finishedAt = nil }
        }
        if new == .finished { finishedAt = now }
        updatedAt = now
    }
}

/// „1 oră”, „12 ore”, „25 de ore”, „2,5 ore”.
public func hoursText(_ h: Double) -> String {
    if h == 1 { return "1 oră" }
    let whole = abs(h) < 1e15 && h == h.rounded(), r = whole ? Int(h) % 100 : 0
    return "\(formatNumber(h)) \(whole && h != 0 && !(1...19).contains(r) ? "de ore" : "ore")"
}

public func formatNumber(_ d: Double) -> String {
    abs(d) < 1e15 && d == d.rounded() ? String(Int(d)) : String(format: "%.1f", d).replacingOccurrences(of: ".", with: ",")
}

/// Text pentru căutare: fără diacritice și punctuație, dar cu toate cuvintele.
public func searchKey(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased()
        .replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
        .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
}

/// Titlu normalizat pentru comparații: fără diacritice, punctuație, paranteze sau „the”.
public func normalizedTitle(_ s: String) -> String {
    let noParens = s.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
    let base = noParens.trimmingCharacters(in: .whitespaces).isEmpty ? s : noParens
    let folded = base.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil).lowercased()
        .replacingOccurrences(of: "&", with: " and ")
        .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
    let words = folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    let trimmed = words.filter { $0 != "the" }
    return (trimmed.isEmpty ? words : trimmed).joined(separator: " ")
}
