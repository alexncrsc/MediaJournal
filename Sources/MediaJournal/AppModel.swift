import SwiftUI
import MediaJournalCore

enum Section: Hashable {
    case home, recap, all, bucket, review, kind(MediaKind)
}

struct Toast: Identifiable {
    let id = UUID()
    var text: String
    var undo: (() -> Void)?
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var library = Library()
    @Published var loadError: String?
    @Published var saveError: String?
    @Published var section: Section = .home { didSet { if oldValue != section { openID = nil } } }
    @Published var openID: UUID?
    @Published var year: Int?
    @Published var search = ""
    @Published var chatOpen = false
    @Published var adding = false
    @Published var addKind: MediaKind = .movie
    /// Recomandarea din chat cu care se deschide formularul de adăugare.
    @Published var addDraft: Recommendation?
    @Published var restoring = false
    @Published var toast: Toast?
    @Published var focusSearch = 0
    @Published var proposals: [Proposal] = []
    @Published var reviewState: ReviewState = .idle
    @Published var theme: AppTheme { didSet { UserDefaults.standard.set(theme.rawValue, forKey: "theme"); applyTheme() } }

    enum ReviewState: Equatable { case idle, asking, posters(Int, Int), failed(String) }

    let store: LibraryStore
    let metadata: MetadataService
    lazy var chat = ChatModel(app: self)
    private var saveTask: Task<Void, Never>?
    private var dirty = false
    private var reviewTask: Task<Void, Never>?
    /// Ultima cerere de poster pentru fiecare titlu; o descărcare mai veche nu o mai poate înlocui.
    private var posterRequest: [UUID: UUID] = [:]
    private var loadingPosters: [UUID: Int] = [:]
    private var loadingBackdrops = Set<UUID>()

    static var thisYear: Int { Calendar(identifier: .gregorian).component(.year, from: Date()) }
    var proposalsFile: URL { store.root.appending(path: "propuneri.json") }

    init(store: LibraryStore = LibraryStore(root: LibraryStore.defaultRoot())) {
        self.store = store
        metadata = MetadataService(cache: store.root.appending(path: "Cache"))
        theme = AppTheme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .dark
        year = Self.thisYear
        load()
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.rollover() }
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            await self?.repairImages()
            await self?.refreshScores()
        }
    }

    func applyTheme() { NSApp?.appearance = theme.appearance }

    // MARK: date

    func load() {
        do {
            library = try store.load()
            loadError = nil
            try? store.backup()
            rollover()
            if let d = try? Data(contentsOf: proposalsFile), let p = try? LibraryStore.decoder.decode([Proposal].self, from: d) {
                proposals = p.filter { p in library.items.contains { $0.id == p.id } }
            }
        } catch { loadError = error.localizedDescription }
    }

    private func rollover() {
        let now = Self.thisYear
        if library.rollover(to: now) > 0 {
            scheduleSave()
            if year == now - 1 { year = now }
        }
    }

    func restore(_ url: URL) {
        do {
            flush()
            let restored = try store.restore(url)
            saveTask?.cancel(); dirty = false
            library = restored
            loadError = nil; openID = nil
            rollover()
            show("Backup restaurat")
        } catch { saveError = error.localizedDescription }
    }

    private func scheduleSave() {
        dirty = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.flush() }
        }
    }

    /// Nu scrie niciodată peste un fișier care nu s-a putut citi.
    func flush() {
        guard dirty, loadError == nil else { return }
        do { try store.save(library); dirty = false; saveError = nil }
        catch { saveError = "Nu am putut salva: \(error.localizedDescription)" }
    }

    func item(_ id: UUID?) -> MediaItem? { id.flatMap { i in library.items.first { $0.id == i } } }

    /// `touch: false` pentru date venite de pe net, ca titlul să nu pară modificat de tine.
    func update(_ id: UUID, touch: Bool = true, _ change: (inout MediaItem) -> Void) {
        guard let i = library.items.firstIndex(where: { $0.id == id }) else { return }
        var copy = library.items[i]
        change(&copy)
        guard copy != library.items[i] else { return }
        copy.updatedAt = touch ? Date() : library.items[i].updatedAt
        library.items[i] = copy
        scheduleSave()
    }

    func add(_ item: MediaItem, posters: [String] = []) {
        guard loadError == nil else { saveError = "Jurnalul nu este deschis, așa că nu pot adăuga. Restaurează întâi un backup."; return }
        library.items.append(item)
        scheduleSave()
        show("„\(item.title)” este în jurnal")
        Task {
            if !posters.isEmpty { await setPoster(item.id, posters) } else { await loadBackdrop(item.id) }
            // Adăugat din chat sau manual: aduce singur posterul, scorul și detaliile lipsă.
            if let now = self.item(item.id), now.publicScore == nil || now.sourceURL == nil || now.posterFile == nil { await refresh(item.id) }
        }
    }

    func delete(_ id: UUID) {
        guard let i = library.items.firstIndex(where: { $0.id == id }) else { return }
        let old = library.items.remove(at: i)
        let waiting = proposals.filter { $0.id == id }
        proposals.removeAll { $0.id == id }
        if openID == id { openID = nil }
        scheduleSave(); saveProposals()
        show("Am șters „\(old.title)”") { [weak self] in
            guard let self, item(id) == nil else { return }
            library.items.insert(old, at: min(i, library.items.count))
            proposals += waiting; sortProposals(); saveProposals()
            scheduleSave()
        }
    }

    /// Planned iese din jurnal (cu Anulează), dar cu notă, plăcere sau părere trece pe On Hold.
    /// Restul titlurilor își păstrează statusul și nota.
    func toggleBucket(_ id: UUID) {
        guard let i = item(id) else { return }
        if i.status == .planned {
            guard i.hasMyInput else { delete(id); return }
            update(id) { $0.setStatus(.onHold, year: Calendar.current.component(.year, from: Date())); $0.wantsAgain = false }
            show("„\(i.title)” a trecut pe On Hold, ca să nu pierzi ce ai scris") { [weak self] in
                self?.update(id) { $0.status = i.status; $0.wantsAgain = i.wantsAgain }
            }
            return
        }
        update(id) { $0.wantsAgain.toggle() }
        show(i.wantsAgain ? "Scos din bucket list" : "„\(i.title)” este în bucket list")
    }

    func show(_ text: String, undo: (() -> Void)? = nil) {
        let t = Toast(text: text, undo: undo)
        withAnimation(.snappy) { toast = t }
        Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 2.5 : 7))
            if toast?.id == t.id { withAnimation(.snappy) { toast = nil } }
        }
    }

    func open(_ item: MediaItem) { withAnimation(.smooth(duration: 0.25)) { openID = item.id } }

    // MARK: postere

    func posterURL(_ i: MediaItem) -> URL? { i.posterFile.map { store.posters.appending(path: $0) } }

    func backdropURL(_ i: MediaItem) -> URL? { i.backdropFile.map { store.posters.appending(path: $0) } }

    @discardableResult
    func setPoster(_ id: UUID, _ candidates: [String]) async -> Bool {
        let request = UUID()
        posterRequest[id] = request
        loadingPosters[id, default: 0] += 1
        defer { loadingPosters[id, default: 1] -= 1 }
        async let backdrop: Void = loadBackdrop(id)
        let r = await PosterFiles.download(candidates, into: store.posters)
        await backdrop
        guard let r else { return false }
        guard posterRequest[id] == request, item(id) != nil else {
            try? FileManager.default.removeItem(at: store.posters.appending(path: r.file))
            return false
        }
        // Posterul vechi rămâne pe disc: backupurile pot trimite încă la el.
        update(id, touch: false) { $0.posterFile = r.file; $0.posterURL = r.url }
        return true
    }
    func setPoster(_ id: UUID, file: URL) {
        guard let d = try? Data(contentsOf: file), let f = PosterFiles.store(d, into: store.posters) else { show("Fișierul nu este o imagine validă"); return }
        posterRequest[id] = UUID()
        update(id) { $0.posterFile = f; $0.posterURL = nil }
    }

    private func loadBackdrop(_ id: UUID, _ more: [String] = []) async {
        guard let i = item(id), i.backdropFile.map({ !exists($0) }) ?? true else { return }
        let urls = [i.backdropURL].compactMap { $0 } + more
        guard !urls.isEmpty, loadingBackdrops.insert(id).inserted else { return }
        defer { loadingBackdrops.remove(id) }
        guard let r = await PosterFiles.download(urls, into: store.posters, pixels: 1920) else { return }
        guard let now = item(id), now.backdropFile.map({ !exists($0) }) ?? true else {
            try? FileManager.default.removeItem(at: store.posters.appending(path: r.file)); return
        }
        update(id, touch: false) { $0.backdropFile = r.file; $0.backdropURL = r.url }
    }
    private func exists(_ f: String) -> Bool { FileManager.default.fileExists(atPath: store.posters.appending(path: f).path) }

    /// Reia de pe net scorul, imaginile și detaliile lipsă. Notele, părerea și statusul rămân ale tale.
    func refresh(_ id: UUID) async {
        guard let i = item(id) else { return }
        let base: MetaResult?
        if let m = MetaResult(item: i) { base = m } else {
            let p = Proposal(id: id, title: i.title, year: i.releaseYear, genres: [])
            base = try? await metadata.best(p.query(kind: i.kind, creator: i.creator), title: p.query(kind: i.kind, creator: ""), kind: i.kind, year: i.releaseYear)
        }
        guard let base else { return }
        let m = await metadata.details(for: base, kind: i.kind)
        update(id, touch: false) { m.fill(&$0) }
        if item(id)?.posterFile == nil, loadingPosters[id, default: 0] == 0, !m.posters.isEmpty { await setPoster(id, m.posters) }
        await loadBackdrop(id, m.backdrops)
    }

    /// Reia imaginile rămase nedescărcate, de exemplu dacă aplicația s-a închis în timpul lor.
    private func repairImages() async {
        for id in library.items.map(\.id) {
            guard let i = item(id) else { continue }
            if i.posterFile.map({ !exists($0) }) ?? true, let u = i.posterURL, loadingPosters[id, default: 0] == 0,
               !(await setPoster(id, [u])), item(id)?.posterFile == nil, loadingPosters[id, default: 0] == 0 { await refresh(id) }
            await loadBackdrop(id)
        }
    }

    /// Scorurile IMDb urmează copia locală, reîmprospătată cel mult săptămânal.
    private func refreshScores() async {
        for i in library.items {
            guard let t = i.imdbID, let s = await metadata.imdbRating(t) else { continue }
            update(i.id, touch: false) { $0.publicScore = s.score; $0.publicScoreSource = "IMDb"; $0.publicVotes = s.votes }
        }
    }

    // MARK: verificare titluri

    var missingPosters: [MediaItem] { library.items.filter { $0.posterFile == nil } }

    func startReview() {
        guard reviewTask == nil else { return }
        let known = Set(proposals.map(\.id))
        let items = missingPosters.filter { !known.contains($0.id) }
        guard !items.isEmpty else { return }
        reviewState = .asking
        reviewTask = Task {
            defer { reviewTask = nil }
            do {
                var text = ""
                let runner = ClaudeRunner(workdir: store.root.appending(path: "Chat"))
                for try await e in runner.run(system: Proposal.system, prompt: try Proposal.prompt(items), effort: "low") {
                    if case .text(let t) = e { text += t }
                }
                var list = Proposal.parse(text, items: items)
                // Ce nu a primit răspuns rămâne cu titlul lui.
                for i in items where !list.contains(where: { $0.id == i.id }) {
                    list.append(Proposal(id: i.id, title: i.title, year: nil, genres: i.genres))
                }
                await findPosters(list)
            } catch is CancellationError { reviewState = .idle } catch { reviewState = .failed(error.localizedDescription) }
        }
    }

    private func findPosters(_ list: [Proposal]) async {
        var done = 0
        reviewState = .posters(0, list.count)
        await withTaskGroup(of: Proposal.self) { g in
            var it = list.makeIterator()
            @MainActor func next() {
                guard let p = it.next(), let item = item(p.id) else { return }
                g.addTask { [metadata] in await p.resolved(for: item, with: metadata) }
            }
            for _ in 0..<4 { next() }
            for await p in g {
                done += 1
                if item(p.id) != nil { proposals.append(p) }
                reviewState = .posters(done, list.count)
                next()
            }
        }
        sortProposals()
        saveProposals()
        reviewState = .idle
    }

    private func sortProposals() {
        let order = Dictionary(uniqueKeysWithValues: library.items.enumerated().map { ($1.id, $0) })
        proposals.sort { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }
    }

    func saveProposals() {
        if proposals.isEmpty { try? FileManager.default.removeItem(at: proposalsFile) }
        else { try? LibraryStore.encoder.encode(proposals).write(to: proposalsFile, options: .atomic) }
    }

    func accept(_ list: [Proposal]) {
        for p in list {
            update(p.id) { p.apply(to: &$0) }
            proposals.removeAll { $0.id == p.id }
        }
        saveProposals()
        Task {
            await withTaskGroup(of: Void.self) { g in
                var it = list.filter { $0.meta != nil }.makeIterator()
                func next() { if let p = it.next() { g.addTask { await self.setPoster(p.id, p.meta!.posters) } } }
                for _ in 0..<4 { next() }
                for await _ in g { next() }
            }
        }
    }
    func reject(_ p: Proposal) { proposals.removeAll { $0.id == p.id }; saveProposals() }

    // MARK: export

    func export(csv: Bool) {
        let p = NSSavePanel()
        p.nameFieldStringValue = csv ? "Media Journal.csv" : "Media Journal.json"
        guard p.runModal() == .OK, let u = p.url else { return }
        do {
            try (csv ? Data(LibraryStore.csv(library).utf8) : LibraryStore.encoder.encode(library)).write(to: u, options: .atomic)
            show("Export salvat")
        } catch { saveError = error.localizedDescription }
    }
}
