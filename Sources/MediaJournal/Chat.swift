import SwiftUI
import MediaJournalCore

@MainActor final class ChatModel: ObservableObject {
    @Published private(set) var conversations: [Conversation] = []
    @Published var current = Conversation()
    @Published private(set) var streaming: String?
    @Published private(set) var searching = false
    /// Textul e gata și urmează cardurile.
    @Published private(set) var preparing = false
    @Published private(set) var modelName: String?
    @Published private(set) var meta: [String: MetaResult] = [:]
    private var looked = Set<String>()
    private var task: Task<Void, Never>?
    private var run: UUID?
    private var raw = ""
    private unowned let app: AppModel
    private var file: URL { app.store.chats }
    /// Fișierul vechi nu s-a putut nici citi, nici muta: nu scriu peste el.
    private var locked = false

    init(app: AppModel) {
        self.app = app
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        if let d = try? Data(contentsOf: file), let c = try? LibraryStore.decoder.decode([Conversation].self, from: d) { conversations = c; return }
        locked = (try? app.store.setAsideChats()) == nil
        Task { app.show("Conversațiile vechi nu s-au putut citi. Le-am pus deoparte, în Backups.") }
    }

    func send(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, task == nil else { return }
        current.messages.append(ChatMessage(role: .user, text: t))
        raw = ""; streaming = ""; searching = false; preparing = false
        save()
        let prompt = ChatPrompt.build(library: app.library, messages: current.messages)
        let runner = ClaudeRunner(workdir: app.store.root.appending(path: "Chat"))
        let id = UUID()
        run = id
        task = Task {
            var failure: String?
            do {
                for try await e in runner.run(system: ChatPrompt.system, prompt: prompt) {
                    guard run == id else { return }
                    switch e {
                    case .model(let m): modelName = m
                    case .text(let s): raw += s; searching = false; streaming = ChatPrompt.visible(raw); preparing = raw.contains("```reco")
                    case .searching: searching = true
                    case .finished(let s): if raw.isEmpty { raw = s }
                    }
                }
            } catch { failure = error.localizedDescription }
            // Un răspuns oprit a fost deja încheiat în stop().
            if run == id { finish(failure) }
        }
    }

    private func finish(_ failure: String?) {
        task = nil; run = nil; streaming = nil; searching = false
        let recs = ChatPrompt.filtered(ChatPrompt.recommendations(raw), library: app.library)
        let text = ChatPrompt.visible(raw)
        raw = ""
        if !text.isEmpty || !recs.isEmpty { current.messages.append(ChatMessage(role: .assistant, text: text, recommendations: recs)) }
        if let failure { current.messages.append(ChatMessage(role: .assistant, text: failure, isError: true)) }
        else if text.isEmpty && recs.isEmpty { current.messages.append(ChatMessage(role: .assistant, text: "Nu a venit niciun răspuns.", isError: true)) }
        save()
    }

    /// Oprește pe loc și păstrează ce s-a scris până acum în conversația căreia îi aparține.
    func stop() {
        guard let t = task else { return }
        t.cancel()
        finish(ChatPrompt.visible(raw).isEmpty ? "Răspuns oprit." : nil)
    }

    func retry() {
        guard task == nil, let i = current.messages.lastIndex(where: { $0.role == .user }) else { return }
        let q = current.messages[i].text
        current.messages.removeSubrange(i...)
        send(q)
    }

    func new() { stop(); current = Conversation() }
    func open(_ c: Conversation) {
        stop()
        if let saved = conversations.first(where: { $0.id == c.id }) { current = saved }
    }
    func delete(_ c: Conversation) {
        if current.id == c.id { stop() }
        conversations.removeAll { $0.id == c.id }
        if current.id == c.id { current = Conversation() }
        write()
    }
    func save() {
        guard !current.messages.isEmpty else { return }
        current.updatedAt = Date()
        conversations.removeAll { $0.id == current.id }
        conversations.insert(current, at: 0)
        write()
    }
    private func write() {
        guard !locked else { return }
        try? FileManager.default.createDirectory(at: app.store.root, withIntermediateDirectories: true)
        try? LibraryStore.encoder.encode(conversations).write(to: file, options: .atomic)
    }

    func lookup(_ r: Recommendation) async {
        guard looked.insert(r.id).inserted else { return }
        let q = r.kind == .book ? "\(r.title) \(r.creator ?? "")" : r.title
        if let m = try? await app.metadata.best(q, title: r.title, kind: r.kind, year: r.year) { meta[r.id] = m }
    }

    /// Titlul din jurnal care corespunde cardului.
    func owned(_ r: Recommendation) -> MediaItem? {
        app.item(r.itemID) ?? app.library.find(title: r.title, kind: r.kind, year: r.year) ?? meta[r.id].flatMap { app.library.find(title: $0.title, kind: r.kind, year: $0.year) }
    }

    /// Bucket list: intră direct în listă, cu datele și posterul găsite.
    func add(_ r: Recommendation) {
        guard owned(r) == nil else { return }
        var i = MediaItem(kind: r.kind, title: r.title, status: .planned, years: [AppModel.thisYear])
        i.releaseYear = r.year; i.genres = r.genres ?? []; i.creator = r.creator ?? ""; i.platform = r.kind == .game ? (r.platform ?? "") : ""
        i.noteRecommendation(r.why)
        let m = meta[r.id]
        m?.fill(&i)
        app.add(i, posters: m?.posters ?? [])
        link(r.id, to: i.id)
        guard m == nil else { return }
        // Căutarea nu se terminase: completează după ce apar datele.
        Task {
            looked.remove(r.id)
            await lookup(r)
            guard let m = meta[r.id] else { return }
            app.update(i.id) { m.fill(&$0) }
            await app.setPoster(i.id, m.posters)
        }
    }

    // „L-am văzut deja” deschide formularul; la închidere, cardul se leagă de ce ai adăugat.
    private var pending: (rec: Recommendation, before: Set<UUID>)?
    func addSeen(_ r: Recommendation) {
        guard owned(r) == nil else { return }
        pending = (r, Set(app.library.items.map(\.id)))
        app.addDraft = r
        app.adding = true
    }
    func formClosed() {
        guard let p = pending else { return }
        pending = nil
        if let i = app.library.items.first(where: { !p.before.contains($0.id) && $0.kind == p.rec.kind }) { link(p.rec.id, to: i.id) }
    }
    private func link(_ rec: String, to item: UUID) {
        for m in current.messages.indices {
            for k in current.messages[m].recommendations.indices where current.messages[m].recommendations[k].id == rec {
                current.messages[m].recommendations[k].itemID = item
            }
        }
        save()
    }
}

extension MediaKind {
    var seenLabel: String {
        switch self { case .game: "L-am jucat deja"; case .book, .manga: "Am citit-o deja"; default: "L-am văzut deja" }
    }
}

struct ChatView: View {
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var chat: ChatModel
    @State private var text = ""
    @FocusState private var focus: Bool
    private var ideas: [(MediaKind?, String)] {
        let book = app.library.items.filter { $0.kind == .book }.max { ($0.rating ?? 0, $0.updatedAt) < ($1.rating ?? 0, $1.updatedAt) }
        let series = book.map { b in b.volume.contains("#") ? b.volume.components(separatedBy: " #")[0] : b.title }
        return [(.game, "Ce joc în seara asta?"), (.movie, "Un film horror pe gustul meu"), (.book, series.map { "Ce citesc după \($0)?" } ?? "Ce carte mi s-ar potrivi?"),
                (.anime, "Un anime scurt, de weekend"), (nil, "Alege ceva din bucket list"), (nil, "Ce merită reluat din ce am pe pauză?"), (nil, "Ce spun notele despre gusturile mele?")]
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ce urmează?").font(.display(19))
                    Text(prettyModel).font(.system(size: 11.5)).foregroundStyle(Color.ink3)
                }
                Spacer()
                Menu {
                    if chat.conversations.isEmpty { Text("Nicio conversație salvată") }
                    ForEach(chat.conversations.prefix(20)) { c in Button(c.title) { chat.open(c) } }
                    if chat.conversations.count > 20 { Menu("Mai vechi") { ForEach(chat.conversations.dropFirst(20)) { c in Button(c.title) { chat.open(c) } } } }
                    if chat.conversations.contains(where: { $0.id == chat.current.id }) { Divider(); Button("Șterge conversația de acum", role: .destructive) { chat.delete(chat.current) } }
                } label: { Image(systemName: "clock.arrow.circlepath").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink2).frame(width: 30, height: 30).contentShape(Rectangle()) }
                    .menuStyle(.button).buttonStyle(.plain).fixedSize().help("Conversații").accessibilityLabel("Conversații")
                Button { chat.new() } label: { Image(systemName: "square.and.pencil") }.buttonStyle(IconButton()).help("Conversație nouă").accessibilityLabel("Conversație nouă")
                Button { withAnimation(.smooth(duration: 0.25)) { app.chatOpen = false } } label: { Image(systemName: "xmark") }.buttonStyle(IconButton()).help("Închide (⌘J)").accessibilityLabel("Închide chatul")
            }.padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 12)
            Divider().overlay(Color.line)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if chat.current.messages.isEmpty { welcome }
                        ForEach(chat.current.messages) { MessageView(m: $0, last: $0.id == chat.current.messages.last?.id) }
                        if let s = chat.streaming {
                            if !s.isEmpty { MarkdownText(s) }
                            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(chat.searching ? "Caut pe web…" : chat.preparing ? "Pregătesc recomandările…" : s.isEmpty ? "Mă uit prin jurnalul tău…" : "Scriu…").font(.system(size: 12.5)).foregroundStyle(Color.ink2) }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                }
                .onChange(of: chat.streaming) { proxy.scrollTo("end", anchor: .bottom) }
                .onChange(of: chat.current.messages.count) {
                    // La răspuns gata, întrebarea urcă sus, ca să citești de la început.
                    let m = chat.current.messages
                    let q = m.last?.role == .assistant ? m.last { $0.role == .user }?.id : nil
                    Task { withAnimation(.smooth) { if let q { proxy.scrollTo(q, anchor: UnitPoint(x: 0.5, y: 0.02)) } else { proxy.scrollTo("end", anchor: .bottom) } } }
                }
                .onChange(of: chat.current.id) { proxy.scrollTo("end", anchor: .bottom) }
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Întreabă orice…", text: $text, axis: .vertical).textFieldStyle(.plain).font(.system(size: 13.5)).lineLimit(1...6).focused($focus).onSubmit(submit).padding(.vertical, 6)
                if chat.streaming != nil {
                    Button { chat.stop() } label: { Image(systemName: "stop.fill").font(.system(size: 11)).foregroundStyle(Color.bg).frame(width: 29, height: 29).background(Circle().fill(Color.ink)) }.buttonStyle(.plain).help("Oprește").accessibilityLabel("Oprește răspunsul")
                } else {
                    Button(action: submit) { Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.bg).frame(width: 29, height: 29).background(Circle().fill(text.isEmpty ? Color.ink3 : Color.gold)) }.buttonStyle(.plain).disabled(text.isEmpty).accessibilityLabel("Trimite")
                }
            }.padding(.leading, 14).padding(.trailing, 7).padding(.vertical, 6).cardStyle(20).padding(14)
        }
        .background(Color.side).overlay(alignment: .leading) { Rectangle().fill(Color.line.opacity(0.6)).frame(width: 1) }
        .onAppear { focus = true }
        .onChange(of: app.adding) { if !app.adding { chat.formClosed() } }
    }

    private var prettyModel: String {
        guard let m = chat.modelName else { return "Claude Sonnet, prin Claude Code" }
        let p = m.replacingOccurrences(of: "claude-", with: "").split(separator: "-")
        return "Claude \(p.first.map { $0.capitalized } ?? "") \(p.dropFirst().joined(separator: "."))"
    }
    private func submit() { let t = text; text = ""; chat.send(t) }

    private var welcome: some View {
        let top = app.library.top(3, in: nil)
        return VStack(alignment: .leading, spacing: 18) {
            if top.count == 3 {
                ZStack {
                    PosterView(item: top[1], width: 86, radius: 9, pixels: 240).rotationEffect(.degrees(-9)).offset(x: -56, y: 7)
                    PosterView(item: top[2], width: 86, radius: 9, pixels: 240).rotationEffect(.degrees(9)).offset(x: 56, y: 7)
                    PosterView(item: top[0], width: 98, radius: 10, pixels: 260).shadow(color: .black.opacity(0.4), radius: 14, y: 6)
                }.frame(maxWidth: .infinity).padding(.top, 14).padding(.bottom, 8)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("De ce ai chef?").font(.display(25))
                Text(app.library.items.isEmpty ? "Jurnalul e gol, dar poți cere orice. Cu cât adaugi mai multe, cu atât recomandările ți se potrivesc mai bine." : "Îți știu notele, ce ai abandonat și ce ai lăsat pe pauză.").font(.system(size: 13.5)).lineSpacing(3).foregroundStyle(Color.ink2)
            }
            VStack(spacing: 7) { ForEach(ideas, id: \.1) { k, t in IdeaRow(kind: k, text: t) { chat.send(t) } } }
            Text("Jurnalul și mesajele merg la Claude prin contul tău și consumă din limitele lui.").font(.system(size: 11.5)).foregroundStyle(Color.ink3)
        }
    }
}

struct IdeaRow: View {
    let kind: MediaKind?
    let text: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: kind?.icon ?? "sparkles").font(.system(size: 12)).foregroundStyle(kind?.color ?? Color.gold).frame(width: 20)
                Text(text).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold)).foregroundStyle(hover ? Color.gold : Color.ink3)
            }
            .padding(.horizontal, 13).padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover ? Color.cardHover : Color.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.line.opacity(0.7))).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
    }
}

struct MessageView: View {
    let m: ChatMessage
    let last: Bool
    @EnvironmentObject var chat: ChatModel
    var body: some View {
        if m.role == .user {
            Text(m.text).font(.system(size: 13.5)).textSelection(.enabled).padding(.horizontal, 14).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.gold.opacity(0.2))).frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 40)
        } else if m.isError {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.gold)
                    Text(m.text).textSelection(.enabled)
                }.font(.system(size: 13))
                if last { Button("Încearcă din nou") { chat.retry() }.buttonStyle(PillButton()) }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading).cardStyle(14)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if !m.text.isEmpty { MarkdownText(m.text) }
                ForEach(m.recommendations) { RecCard(r: $0) }
            }
        }
    }
}

struct RecCard: View {
    let r: Recommendation
    @EnvironmentObject var app: AppModel
    @EnvironmentObject var chat: ChatModel
    var body: some View {
        let mine = chat.owned(r)
        let m = chat.meta[r.id]
        HStack(alignment: .top, spacing: 13) {
            if let mine { PosterView(item: mine, width: 88, radius: 9, pixels: 260) }
            else { RemotePoster(urls: m?.posters ?? [], title: r.title, kind: r.kind, width: 88).id(m?.id) }
            VStack(alignment: .leading, spacing: 5) {
                Text(r.title).font(.display(16)).lineLimit(2)
                HStack(spacing: 5) {
                    Image(systemName: r.kind.icon).foregroundStyle(r.kind.color)
                    Text([r.kind.singular, r.year.map(String.init), r.platform.flatMap { $0.isEmpty ? nil : $0 }].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(Color.ink3).lineLimit(1)
                }.font(.system(size: 11.5))
                Text(r.why).font(.system(size: 12.5)).lineSpacing(2).foregroundStyle(Color.ink2).fixedSize(horizontal: false, vertical: true)
                if let mine {
                    Button { app.open(mine) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: mine.inBucketList ? "bookmark.fill" : mine.status.icon).font(.system(size: 10, weight: .bold)).foregroundStyle(mine.inBucketList ? Color.gold : mine.status.color)
                            Text(mine.inBucketList ? "În bucket list" : "În jurnal: \(mine.status.rawValue)")
                            if let n = mine.rating { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Color.gold); Text(formatNumber(n)).monospacedDigit() }
                        }
                    }.buttonStyle(PillButton()).padding(.top, 3)
                    if !mine.inBucketList { secondary("Adaugă în bucket list", "bookmark") { app.toggleBucket(mine.id) } }
                    if mine.rating == nil { secondary("Dă-i notă", "star") { app.open(mine) } }
                } else {
                    Button { chat.add(r) } label: { HStack(spacing: 7) { Image(systemName: "bookmark.fill").font(.system(size: 11)).foregroundStyle(Color.gold); Text("Adaugă în bucket list") } }.buttonStyle(PillButton()).padding(.top, 3)
                    secondary(r.kind.seenLabel, "checkmark") { chat.addSeen(r) }
                }
            }
            Spacer(minLength: 0)
        }.padding(12).cardStyle(14).animation(.snappy, value: mine?.id).task { if mine == nil { await chat.lookup(r) } }
    }
    private func secondary(_ t: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(t, systemImage: icon).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.ink2).padding(.horizontal, 14).padding(.vertical, 4).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}

/// Markdown simplu: paragrafe, liste, titluri, bold și linkuri.
struct MarkdownText: View {
    let lines: [String]
    init(_ s: String) { lines = s.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                let t = l.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("#") { Text(inline(t.drop { $0 == "#" || $0 == " " })).font(.system(size: 14.5, weight: .bold)) }
                else if t.hasPrefix("- ") || t.hasPrefix("* ") { HStack(alignment: .firstTextBaseline, spacing: 8) { Text("•").foregroundStyle(Color.gold); Text(inline(t.dropFirst(2))) } }
                else { Text(inline(t[...])) }
            }
        }.font(.system(size: 13.5)).lineSpacing(3.5).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func inline(_ s: Substring) -> AttributedString {
        (try? AttributedString(markdown: String(s), options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(String(s))
    }
}
