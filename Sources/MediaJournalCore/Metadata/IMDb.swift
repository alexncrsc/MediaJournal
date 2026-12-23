import Foundation

/// Scoruri din setul oficial IMDb pentru uz personal, necomercial (https://developer.imdb.com/non-commercial-datasets/).
/// Fișierul se descarcă o dată, se păstrează local și se reîmprospătează cel mult săptămânal.
public actor IMDbRatings {
    public struct Rating: Sendable, Equatable { public var score: Double; public var votes: Int }
    static let source = URL(string: "https://datasets.imdbws.com/title.ratings.tsv.gz")!
    static let maxAge: TimeInterval = 7 * 86_400

    private let file: URL
    private let fetch: Fetch
    private var data: Data?
    private var loading: Task<Data?, Never>?
    private var lastTry = Date.distantPast

    init(dir: URL, fetch: @escaping Fetch) { file = dir.appending(path: "imdb-ratings.tsv"); self.fetch = fetch }

    public func rating(_ id: String) async -> Rating? {
        guard id.range(of: #"^tt\d+$"#, options: .regularExpression) != nil, let d = await table() else { return nil }
        return Self.lookup(id, in: d)
    }

    private var age: TimeInterval {
        let m = try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
        return m.map { -$0.timeIntervalSinceNow } ?? .infinity
    }

    private func table() async -> Data? {
        if let data, age < Self.maxAge || -lastTry.timeIntervalSinceNow < 3600 { return data }
        if let loading { return await loading.value }
        let t = Task { await load() }
        loading = t
        let d = await t.value
        loading = nil
        return d
    }

    private func load() async -> Data? {
        if age >= Self.maxAge, -lastTry.timeIntervalSinceNow >= 600 {
            lastTry = Date()
            var r = URLRequest(url: Self.source, timeoutInterval: 120)
            r.setValue("MediaJournal/1.0 (personal macOS app)", forHTTPHeaderField: "User-Agent")
            if let (gz, code) = try? await fetch(r), code == 200, let tsv = Self.gunzip(gz), Self.valid(tsv) {
                try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? tsv.write(to: file, options: .atomic)
                data = tsv
                return tsv
            }
        }
        // Fără internet rămâne valabilă ultima copie.
        if data == nil, let d = try? Data(contentsOf: file, options: .mappedIfSafe), Self.valid(d) { data = d }
        return data
    }

    static func valid(_ d: Data) -> Bool { d.starts(with: Data("tconst\taverageRating\tnumVotes".utf8)) }

    static func lookup(_ id: String, in d: Data) -> Rating? {
        guard let r = d.range(of: Data("\n\(id)\t".utf8)) else { return nil }
        let line = d[r.upperBound...].prefix(40).prefix { $0 != 10 }
        let f = String(decoding: line, as: UTF8.self).split(separator: "\t")
        guard f.count == 2, let s = Double(f[0]), let v = Int(f[1].trimmingCharacters(in: .whitespaces)) else { return nil }
        return Rating(score: s, votes: v)
    }

    /// Scoate antetul gzip și decomprimă conținutul.
    static func gunzip(_ d: Data) -> Data? {
        let b = [UInt8](d.prefix(1024))
        guard b.count > 18, b[0] == 0x1F, b[1] == 0x8B, b[2] == 8 else { return nil }
        let flags = b[3]
        var i = 10
        if flags & 4 != 0 { i += 2 + Int(b[10]) + Int(b[11]) << 8 }
        for bit: UInt8 in [8, 16] where flags & bit != 0 {
            while i < b.count, b[i] != 0 { i += 1 }
            i += 1
        }
        if flags & 2 != 0 { i += 2 }
        guard d.count > i + 8 else { return nil }
        let body = d.subdata(in: d.startIndex + i ..< d.endIndex - 8)
        return try? (body as NSData).decompressed(using: .zlib) as Data
    }
}
