import Foundation

public struct Library: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public var version = currentVersion
    public var items: [MediaItem] = []
    public init(items: [MediaItem] = []) { self.items = items }

    /// Ce este Ongoing se mută și în anii care au început între timp.
    @discardableResult
    public mutating func rollover(to year: Int) -> Int {
        var n = 0
        for i in items.indices where items[i].status == .ongoing {
            let last = items[i].years.max() ?? year - 1
            guard last < year else { continue }
            items[i].years = (items[i].years + Array((last + 1)...year)).sorted()
            n += 1
        }
        return n
    }

    /// Ce vrei să vezi, să joci sau să citești, din toți anii, cele mai noi primele.
    public var bucketList: [MediaItem] {
        func when(_ i: MediaItem) -> Date { i.wantsAgain ? i.updatedAt : i.addedAt }
        return items.filter(\.inBucketList).sorted { (when($0), $1.title) > (when($1), $0.title) }
    }

    /// Același titlu, aceeași categorie. Un remake, adică alt an de lansare, este altă operă;
    /// la cărți și manga anul ține de ediție, deci nu contează.
    public func find(title: String, kind: MediaKind, year: Int? = nil) -> MediaItem? {
        let t = normalizedTitle(title), raw = title.trimmingCharacters(in: .whitespaces)
        let same = items.filter { $0.kind == kind && (t.isEmpty ? $0.title == raw : normalizedTitle($0.title) == t) }
        guard let year, kind != .book, kind != .manga else { return same.first }
        return same.first { $0.releaseYear == year } ?? same.first { $0.releaseYear.map { abs($0 - year) <= 1 } ?? true }
    }
}

public enum StoreError: LocalizedError, Equatable {
    case unreadable(String), newerVersion(Int)
    public var errorDescription: String? {
        switch self {
        case .unreadable(let why): "Biblioteca nu poate fi citită. Fișierul a rămas neatins.\n\(why)"
        case .newerVersion(let v): "Biblioteca a fost salvată de o versiune mai nouă a aplicației (format \(v))."
        }
    }
    /// Explicația pe înțeles; textul sistemului ar fi în engleză.
    static func reason(_ e: Error) -> String {
        func field(_ c: DecodingError.Context) -> String {
            let p = c.codingPath.map { $0.intValue.map { "titlul nr. \($0 + 1)" } ?? $0.stringValue }.joined(separator: " › ")
            return p.isEmpty ? "" : " (\(p))"
        }
        switch e {
        case DecodingError.dataCorrupted(let c): return c.codingPath.isEmpty ? "Conținutul este stricat: nu este un fișier JSON valid." : "O valoare nu este validă\(field(c))."
        case DecodingError.keyNotFound(let k, let c): return "Lipsește câmpul „\(k.stringValue)”\(field(c))."
        case DecodingError.typeMismatch(_, let c), DecodingError.valueNotFound(_, let c): return "Un câmp are o valoare neașteptată\(field(c))."
        case CocoaError.fileReadNoPermission: return "Aplicația nu are permisiunea să deschidă fișierul."
        default: return "Fișierul nu a putut fi deschis de pe disc."
        }
    }
}

public struct LibraryStore: Sendable {
    public let root: URL
    public var file: URL { root.appending(path: "library.json") }
    public var daily: URL { root.appending(path: "Backups/zilnic") }
    public var monthly: URL { root.appending(path: "Backups/lunar") }
    public var posters: URL { root.appending(path: "Postere") }
    public static let keepDaily = 30

    public init(root: URL) { self.root = root }

    public static func defaultRoot() -> URL {
        if let p = ProcessInfo.processInfo.environment["MEDIAJOURNAL_DIR"] { return URL(fileURLWithPath: p) }
        return URL.applicationSupportDirectory.appending(path: "MediaJournal")
    }

    public static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; return e
    }()
    public static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }()

    public func load() throws -> Library {
        guard FileManager.default.fileExists(atPath: file.path) else { return Library() }
        return try Self.read(file)
    }

    public static func read(_ url: URL) throws -> Library {
        var lib: Library
        do {
            let data = try Data(contentsOf: url)
            struct V: Decodable { var version: Int }
            if let v = try? decoder.decode(V.self, from: data), v.version > Library.currentVersion {
                throw StoreError.newerVersion(v.version)
            }
            lib = try decoder.decode(Library.self, from: data)
        } catch let e as StoreError { throw e } catch { throw StoreError.unreadable(StoreError.reason(error)) }
        var seen = Set<UUID>()
        for i in lib.items.indices where !seen.insert(lib.items[i].id).inserted { lib.items[i].id = UUID() }
        return lib
    }

    public func save(_ lib: Library, now: Date = Date()) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Un backup nereușit nu are voie să blocheze salvarea; un fișier necitibil este pus întâi deoparte.
        try? backup(now: now)
        if FileManager.default.fileExists(atPath: file.path), (try? Self.read(file)) == nil { try setAside("necitit", now: now) }
        try Self.encoder.encode(lib).write(to: file, options: .atomic)
    }

    /// O copie pe zi (ultimele 30) și una pe lună, păstrată permanent. Doar fișiere care se pot citi.
    public func backup(now: Date = Date()) throws {
        let fm = FileManager.default
        try? backupChats(now: now)
        guard fm.fileExists(atPath: file.path) else { return }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"; let day = daily.appending(path: "library-\(f.string(from: now)).json")
        f.dateFormat = "yyyy-MM"; let month = monthly.appending(path: "library-\(f.string(from: now)).json")
        let needed = [day, month].filter { !fm.fileExists(atPath: $0.path) }
        guard !needed.isEmpty, (try? Self.read(file)) != nil else { return }
        for dst in needed {
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: file, to: dst)
        }
        for old in Self.json(in: daily).dropFirst(Self.keepDaily) { try? fm.removeItem(at: old) }
    }

    public var chats: URL { root.appending(path: "conversatii.json") }
    /// Conversațiile: o copie pe zi, ultimele 30.
    private func backupChats(now: Date) throws {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        let fm = FileManager.default, dst = daily.appending(path: "conversatii-\(f.string(from: now)).json")
        guard fm.fileExists(atPath: chats.path), !fm.fileExists(atPath: dst.path) else { return }
        try fm.createDirectory(at: daily, withIntermediateDirectories: true)
        try fm.copyItem(at: chats, to: dst)
        for old in Self.json(in: daily, prefix: "conversatii-").dropFirst(Self.keepDaily) { try? fm.removeItem(at: old) }
    }
    /// Mută deoparte un fișier de conversații care nu se poate citi, ca următorul mesaj să nu-l suprascrie.
    public func setAsideChats(now: Date = Date()) throws {
        let dst = root.appending(path: "Backups/conversatii-necitite-\(Int(now.timeIntervalSince1970))-\(UUID().uuidString.prefix(4)).json")
        try FileManager.default.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: chats, to: dst)
    }

    static func json(in dir: URL, prefix: String = "library-") -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
    public func backups() -> [URL] { Self.json(in: root.appending(path: "Backups"), prefix: "inainte-de-restaurare-") + Self.json(in: daily) + Self.json(in: monthly) }

    /// Pune deoparte fișierul curent, apoi scrie copia aleasă.
    public func restore(_ url: URL, now: Date = Date()) throws -> Library {
        let lib = try Self.read(url)
        let fm = FileManager.default
        if fm.fileExists(atPath: file.path) { try setAside("inainte-de-restaurare", now: now) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try Self.encoder.encode(lib).write(to: file, options: .atomic)
        return lib
    }

    private func setAside(_ name: String, now: Date) throws {
        let dst = root.appending(path: "Backups/\(name)-\(Int(now.timeIntervalSince1970))-\(UUID().uuidString.prefix(4)).json")
        try FileManager.default.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: file, to: dst)
    }

    public static func csv(_ lib: Library) -> String {
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var rows = [["Categorie", "Titlu", "Status", "Notă /10", "Plăcere /5", "Părerea mea", "Observații", "Gen", "Platformă", "Autor", "Serie / Volum", "Sezon", "Episod", "Capitol", "Pagină", "Ore", "Ani", "An lansare", "Scor public /10", "Sursa scorului", "Bucket list"]]
        for i in lib.items {
            rows.append([i.kind.label, i.title, i.status.rawValue, i.rating.map(formatNumber) ?? "", i.enjoyment.map(formatNumber) ?? "",
                         i.opinion, i.notes, i.genres.joined(separator: ", "), i.platform, i.creator, i.volume,
                         i.season.map(String.init) ?? "", i.episode.map(String.init) ?? "", i.chapter.map(String.init) ?? "",
                         i.page.map(String.init) ?? "", i.hours.map(formatNumber) ?? "", i.years.map(String.init).joined(separator: ", "),
                         i.releaseYear.map(String.init) ?? "",
                         i.publicScore.map(formatNumber) ?? "", i.publicScoreSource ?? "", i.inBucketList ? "Da" : ""])
        }
        return "\u{FEFF}" + rows.map { $0.map(q).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }
}
