import SwiftUI
import MediaJournalCore

@MainActor final class Searcher: ObservableObject {
    @Published var results: [MetaResult] = []
    @Published var busy = false
    @Published var error: String?
    private var task: Task<Void, Never>?
    func search(_ q: String, _ kind: MediaKind, _ service: MetadataService, delay: Int = 450) {
        task?.cancel(); error = nil
        guard q.trimmingCharacters(in: .whitespaces).count > 1 else { results = []; busy = false; return }
        busy = true
        task = Task {
            try? await Task.sleep(for: .milliseconds(delay))
            if Task.isCancelled { return }
            do {
                let r = try await service.search(q, kind: kind)
                if !Task.isCancelled { results = r; busy = false }
            } catch {
                if !Task.isCancelled {
                    results = []; busy = false
                    self.error = (error as? URLError) != nil ? "Nu am internet acum. Poți adăuga manual." : "Sursa nu răspunde acum. Încearcă din nou sau adaugă manual."
                }
            }
        }
    }
}

struct RemotePoster: View {
    let urls: [String]
    let title: String
    let kind: MediaKind
    var width: CGFloat = 54
    @State private var n = 0
    var body: some View {
        Group {
            if n < urls.count, let u = URL(string: urls[n]) {
                AsyncImage(url: u) { p in
                    switch p {
                    case .success(let i): i.resizable().scaledToFill()
                    case .failure: Color.cardHover.onAppear { n += 1 }
                    default: Color.cardHover
                    }
                }.id(n)
            } else { GeneratedCover(title: title, kind: kind, width: width) }
        }.frame(width: width, height: width * 1.5).clipShape(RoundedRectangle(cornerRadius: max(5, width * 0.08)))
    }
}

/// Adăugare în doi pași: cauți titlul, apoi completezi ce vrei. Doar titlul e obligatoriu.
struct AddView: View {
    @State var kind: MediaKind
    /// Recomandarea din chat din care pornește formularul, dacă există.
    var rec: Recommendation?
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @StateObject private var s = Searcher()
    @State private var query = ""
    @State private var marked = 0
    @State private var inForm = false
    @State private var pick: MetaResult?
    @State private var pickID: String?
    @State private var loading = false
    @State private var lookingUp = false
    @State private var draft = MediaItem(kind: .movie, title: "", status: .finished, years: [AppModel.thisYear])
    @State private var when: Date?
    @State private var saving = false
    @FocusState private var focus: Bool

    private var existing: MediaItem? { model.library.find(title: draft.title, kind: kind, year: pick?.year ?? draft.releaseYear) }
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Group { if inForm { form } else { searchStep } }
            .frame(width: 760, height: 740).background(Color.bg).foregroundStyle(Color.ink).tint(.gold)
            .onAppear { if let rec, draft.title.isEmpty { start(rec) } }
            #if DEBUG
            .onAppear { debug() }
            #endif
    }

    // MARK: pasul 1

    private var searchStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Ce adaugi în jurnal?").font(.display(27)); Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(IconButton()).keyboardShortcut(.cancelAction).accessibilityLabel("Închide")
            }
            Flow(spacing: 7) { ForEach(MediaKind.allCases) { k in Chip(text: k.singular, icon: k.icon, color: k.color, on: kind == k) { kind = k } } }
                .modifier(KeyFocus { k in
                    let all = MediaKind.allCases, i = all.firstIndex(of: kind) ?? 0
                    if case .step(let d) = k { kind = all[(i + d + all.count) % all.count] }
                })
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.system(size: 16)).foregroundStyle(Color.ink3)
                TextField(hint, text: $query).textFieldStyle(.plain).font(.system(size: 19)).focused($focus)
                    .onKeyPress(.downArrow) { marked = min(marked + 1, s.results.count); return .handled }
                    .onKeyPress(.upArrow) { marked = max(marked - 1, 0); return .handled }
                    .onSubmit { if s.busy { return }; if marked < s.results.count { choose(s.results[marked]) } else { manual() } }
                if s.busy { ProgressView().controlSize(.small) }
            }.padding(.horizontal, 16).padding(.vertical, 14).cardStyle(14)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 5) {
                        if let e = s.error {
                            Label(e, systemImage: "wifi.exclamationmark").font(.system(size: 13)).foregroundStyle(Color.ink2).frame(maxWidth: .infinity, alignment: .leading).padding(14).cardStyle(12)
                        }
                        ForEach(Array(s.results.enumerated()), id: \.offset) { n, r in
                            ResultRow(r: r, kind: kind, on: n == marked, bucket: { bucket(r) }) { choose(r) }.id(n)
                        }
                        if trimmed.isEmpty { prompt }
                        else if !s.busy || !s.results.isEmpty { manualRow.id(s.results.count) }
                    }
                }.onChange(of: marked) { proxy.scrollTo(marked) }
            }
            if !s.results.isEmpty { Text("↑ ↓ alege   ·   Enter notează   ·   ⌘Enter pune în bucket list").font(.system(size: 12)).foregroundStyle(Color.ink3) }
        }
        .padding(26)
        .background { Button("") { bucket(marked < s.results.count ? s.results[marked] : nil) }.keyboardShortcut(.return, modifiers: .command).opacity(0).disabled(trimmed.isEmpty || s.busy).accessibilityHidden(true) }
        .onAppear { focus = true; if s.results.isEmpty, !trimmed.isEmpty { s.search(query, kind, model.metadata, delay: 0) } }
        .onChange(of: query) { marked = 0; s.search(query, kind, model.metadata) }
        .onChange(of: kind) { marked = 0; s.results = []; s.search(query, kind, model.metadata, delay: 0) }
    }

    private var hint: String {
        switch kind { case .game: "Ce ai jucat?"; case .book, .manga: "Ce ai citit?"; default: "Ce ai văzut?" }
    }
    private var prompt: some View {
        VStack(spacing: 10) {
            Image(systemName: kind.icon).font(.system(size: 40)).foregroundStyle(kind.color.opacity(0.8))
            Text("Scrie titlul, restul se completează singur").font(.display(19))
            Text("Tu adaugi doar nota și părerea.").font(.system(size: 13)).foregroundStyle(Color.ink2)
        }.frame(maxWidth: .infinity).padding(.top, 110)
    }
    private var manualRow: some View {
        HStack(spacing: 15) {
            Image(systemName: "square.and.pencil").font(.system(size: 17)).foregroundStyle(Color.ink2).frame(width: 58, height: 40)
            VStack(alignment: .leading, spacing: 3) {
                Text("„\(trimmed)”, scris de mână").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Text(s.results.isEmpty && s.error == nil ? "Nu am găsit nimic cu numele ăsta. Merge și așa." : s.error != nil ? "Completezi tu ce vrei." : "Dacă nu e niciunul dintre ele").font(.system(size: 12)).foregroundStyle(Color.ink3)
            }
            Spacer()
            RowActions(bucket: { bucket(nil) }, rate: manual)
        }.padding(9).background(RoundedRectangle(cornerRadius: 13).fill(marked == s.results.count ? Color.selected : .clear)).contentShape(Rectangle()).onTapGesture(perform: manual)
    }

    /// Direct pe listă, fără formular.
    private func bucket(_ r: MetaResult?) {
        let title = r?.title ?? trimmed
        guard !title.isEmpty else { return }
        if let e = model.library.find(title: title, kind: kind, year: r?.year) {
            if e.inBucketList { model.show("„\(e.title)” e deja în bucket list") } else { model.toggleBucket(e.id); model.show("„\(e.title)” e în bucket list") }
        } else {
            var i = MediaItem(kind: kind, title: title, status: .planned, years: [AppModel.thisYear])
            r?.fill(&i)
            model.addKind = kind
            model.add(i, posters: r?.posters ?? [], lookup: r != nil || s.results.isEmpty)
            if r != nil { let id = i.id; Task { await model.refresh(id) } }
        }
        dismiss()
    }

    private func start(_ r: Recommendation) {
        query = r.title
        reset(r.title)
        draft.releaseYear = r.year; draft.genres = r.genres ?? []; draft.creator = r.creator ?? ""
        if kind == .game { draft.platform = r.platform ?? "" }
        inForm = true; loading = true; lookingUp = true
        Task {
            let q = kind == .book ? "\(r.title) \(r.creator ?? "")" : r.title
            let found = try? await model.metadata.best(q, title: r.title, kind: kind, year: r.year)
            guard lookingUp else { return }
            if let found { let t = draft; choose(found); draft = t } else { loading = false }
            lookingUp = false
        }
    }

    private func choose(_ r: MetaResult) {
        if pickID != r.id || draft.kind != kind { reset(r.title) }
        pick = r; pickID = r.id
        go(true)
        loading = true
        Task {
            let full = await model.metadata.details(for: r, kind: kind)
            if pickID == r.id { withAnimation(still ? nil : .smooth(duration: 0.3)) { pick = full; loading = false } }
        }
    }
    private func manual() {
        guard !trimmed.isEmpty else { return }
        lookingUp = false
        if pick != nil || draft.title != trimmed { reset(trimmed) }
        pick = nil; pickID = nil; loading = false
        go(true)
    }
    /// Un titlu nou pornește curat; dacă te întorci la același, rămâne tot ce ai scris.
    private func reset(_ title: String) {
        draft = MediaItem(kind: kind, title: title, status: .finished, years: [AppModel.thisYear])
        when = Date()
    }
    private func go(_ v: Bool) { withAnimation(still ? nil : .smooth(duration: 0.25)) { inForm = v } }

    // MARK: pasul 2

    private var form: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    preview
                    VStack(alignment: .leading, spacing: 22) {
                        if pick == nil && !lookingUp { manualFields }
                        Field("Status") { StatusPicker(kind: kind, value: draft.status) { st in
                            draft.status = st
                            if st == .planned { when = nil } else if when == nil, draft.years.first == AppModel.thisYear { when = Date() }
                        } }
                        HStack(alignment: .top, spacing: 30) {
                            Field("Nota mea / 10") { RatingPicker(value: $draft.rating) }
                            Field("Plăcere / 5") { RatingPicker(value: $draft.enjoyment, max: 5, symbol: "heart").frame(height: 32) }
                        }
                        Field("Părerea mea") { TextArea(text: $draft.opinion, hint: "Ce ți-a plăcut, ce nu, pentru cine e…", height: 88) }
                        HStack(alignment: .top, spacing: 30) { progress; period }
                        if kind == .game { platforms }
                        Field("Observații") { TextArea(text: $draft.notes, hint: notesHint(kind), height: 58) }
                    }.padding(.horizontal, 28).padding(.bottom, 26)
                }
            }.debugAnchor()
            footer
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack(alignment: .bottomLeading) {
                Backdrop(image: nil, blurred: nil, tint: kind.color, height: 292)
                    .overlay { if let p = pick { RemoteBackdrop(wide: p.backdrops, posters: p.posters, height: 292) } }
                HStack(alignment: .bottom, spacing: 22) {
                    Group {
                        if let p = pick { RemotePoster(urls: p.posters, title: p.title, kind: kind, width: 138) }
                        else { GeneratedCover(title: draft.title.isEmpty ? kind.singular : draft.title, kind: kind, width: 138).clipShape(RoundedRectangle(cornerRadius: 11)) }
                    }.shadow(color: .black.opacity(0.4), radius: 18, y: 8)
                    VStack(alignment: .leading, spacing: 7) {
                        Label(kind.singular.uppercased(), systemImage: kind.icon).font(.system(size: 11, weight: .bold))
                        Text(draft.title.isEmpty ? "Titlu nou" : draft.title).font(.display(29)).lineLimit(2).minimumScaleFactor(0.7)
                        if let p = pick { facts(p) } else if lookingUp {
                            Text([draft.releaseYear.map(String.init), draft.creator.isEmpty ? nil : draft.creator].compactMap { $0 }.joined(separator: "  ·  ")).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink2)
                            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Caut datele și posterul…").font(.system(size: 12.5)).foregroundStyle(Color.ink2) }.padding(.top, 3)
                        }
                    }
                    Spacer(minLength: 0)
                }.padding(.horizontal, 28)
            }
            if let t = pick?.summary, !t.isEmpty { Text(t).font(.system(size: 13)).lineSpacing(3.5).foregroundStyle(Color.ink2).lineLimit(3).padding(.horizontal, 28) }
        }
        .overlay(alignment: .topLeading) {
            Button { lookingUp = false; go(false) } label: { Label("Înapoi", systemImage: "chevron.left") }.buttonStyle(PillButton()).keyboardShortcut(.cancelAction).padding(20)
        }
    }

    @ViewBuilder private func facts(_ p: MetaResult) -> some View {
        let line = [p.year.map(String.init), p.runtime.map(runtimeText), p.genres.isEmpty ? nil : p.genres.prefix(3).joined(separator: ", "), p.creator.isEmpty ? nil : p.creator].compactMap { $0 }.joined(separator: "  ·  ")
        if !line.isEmpty { Text(line).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink2).lineLimit(2) }
        if !p.cast.isEmpty { Text("Cu \(p.cast.prefix(4).joined(separator: ", "))").font(.system(size: 12.5)).foregroundStyle(Color.ink2).lineLimit(1) }
        if loading {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Completez restul datelor…").font(.system(size: 12.5)).foregroundStyle(Color.ink2) }.padding(.top, 3)
        } else if p.publicScore != nil {
            ScorePair(showMine: false, score: p.publicScore, source: p.publicScoreSource, votes: p.publicVotes).padding(.top, 3)
        }
    }

    private var manualFields: some View {
        VStack(alignment: .leading, spacing: 14) {
            Field("Titlu") { TextField("Titlu", text: $draft.title).fieldStyle() }
            HStack(alignment: .top, spacing: 14) {
                Field("Gen") { CommaField(values: $draft.genres) }
                Field(creatorLabel(kind)) { TextField("–", text: $draft.creator).fieldStyle() }
                Field("An lansare") { TextField("–", value: $draft.releaseYear, format: .number.grouping(.never)).fieldStyle() }.frame(width: 100)
            }
        }
    }

    @ViewBuilder private var progress: some View {
        switch kind {
        case .series: Field("Progres") { HStack(spacing: 12) { NumberField(label: "Sezon", value: $draft.season); NumberField(label: "Episod", value: $draft.episode) } }
        case .anime: Field("Progres") { NumberField(label: "Episod", value: $draft.episode) }
        case .manga: HStack(alignment: .top, spacing: 14) { Field("Progres") { NumberField(label: "Capitol", value: $draft.chapter) }; volume }
        case .book: HStack(alignment: .top, spacing: 14) { Field("Progres") { NumberField(label: "Pagina", value: $draft.page) }; volume }
        case .game: Field("Progres") { HoursField(value: $draft.hours) }
        case .movie: EmptyView()
        }
    }

    private var volume: some View { Field("Serie / Volum") { TextField("ex. Dune #1", text: $draft.volume).fieldStyle() } }

    private var period: some View {
        Field(draft.status == .ongoing ? "Când ai început" : draft.status == .planned ? "Pentru anul" : "Când") {
            HStack(spacing: 10) {
                Picker("An", selection: Binding(get: { draft.years.first ?? AppModel.thisYear }, set: { y in
                    draft.years = [y]
                    if let w = when, Calendar.current.component(.year, from: w) != y { when = nil }
                })) { ForEach((1980...AppModel.thisYear).reversed(), id: \.self) { Text(String($0)).tag($0) } }.labelsHidden().frame(width: 84)
                if draft.status != .planned {
                    OptionalDate(label: "Data", date: Binding(get: { when }, set: { d in
                        when = d
                        if let d { draft.years = [Calendar.current.component(.year, from: d)] }
                    }))
                }
            }.frame(height: 34)
        }
    }

    private var platforms: some View {
        let used = Dictionary(grouping: model.library.items.flatMap(\.platforms), by: { $0 }).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map(\.key).prefix(4)
        return Field("Platformă") {
            HStack(spacing: 7) {
                ForEach(Array(used), id: \.self) { p in
                    Chip(text: p, color: .gold, on: draft.platforms.contains(p)) {
                        var l = draft.platforms
                        if let i = l.firstIndex(of: p) { l.remove(at: i) } else { l.append(p) }
                        draft.platform = l.joined(separator: ", ")
                    }.fixedSize()
                }
                TextField("Alta…", text: $draft.platform).fieldStyle().frame(minWidth: 100)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let e = existing {
                Label("Ai deja „\(e.title)” (\(e.status.rawValue))", systemImage: "exclamationmark.circle.fill").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.gold).lineLimit(1)
                Button("Deschide") { dismiss(); model.open(e) }.buttonStyle(PillButton())
            }
            Spacer()
            Text("⌘↩").font(.system(size: 12)).foregroundStyle(Color.ink3)
            Button(existing == nil ? "Adaugă în jurnal" : "Adaugă oricum", action: save)
                .buttonStyle(PillButton(prominent: true, tint: .gold)).keyboardShortcut(.return, modifiers: .command)
                .disabled(draft.title.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 28).padding(.vertical, 15).background(Color.side).overlay(alignment: .top) { Rectangle().fill(Color.line).frame(height: 1) }
    }

    private func save() {
        // ⌘Enter apăsat de mai multe ori adaugă o singură dată.
        guard !saving else { return }
        saving = true
        // Câmpurile cu numere și genuri se salvează la pierderea focusului.
        NSApp.keyWindow?.makeFirstResponder(nil)
        DispatchQueue.main.async {
            var i = draft
            i.kind = kind
            i.title = i.title.trimmingCharacters(in: .whitespacesAndNewlines)
            i.addedAt = Date(); i.updatedAt = Date()
            switch i.status {
            case .ongoing: i.startedAt = when
            case .planned: break
            default: i.finishedAt = when
            }
            pick?.fill(&i)
            model.addKind = kind
            model.add(i, posters: pick?.posters ?? [], lookup: pick != nil || s.results.isEmpty)
            // Imaginea lată și ce nu a apucat să se încarce vin după salvare.
            if pick != nil { let id = i.id; Task { await model.refresh(id) } }
            dismiss()
        }
    }

    #if DEBUG
    /// Etape pentru capturi: addq:titlu, addpick:titlu, addmanual:titlu, adderror:titlu.
    private func debug() {
        guard let d = DebugOpen.add else { return }
        DebugOpen.add = nil
        query = d.text
        if d.stage == "addmanual" { manual(); if DebugOpen.save { save() } }
        if d.stage == "adderror" { Task { try? await Task.sleep(for: .seconds(4)); s.results = []; s.busy = false; s.error = "Nu am internet acum. Poți adăuga manual." } }
        if d.stage == "addpick" {
            Task {
                for _ in 0..<60 where s.results.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
                if let r = s.results.first { choose(r); draft.rating = 9; draft.enjoyment = 4; draft.opinion = "M-a ținut lipit de scaun până la final." }
                if DebugOpen.save { save() }
            }
        }
    }
    #endif
}

/// Imaginea lată de la distanță; fără ea, posterul estompat.
struct RemoteBackdrop: View {
    let wide: [String]
    let posters: [String]
    let height: CGFloat
    var body: some View {
        AsyncImage(url: (wide.first ?? posters.last).flatMap(URL.init(string:)), transaction: Transaction(animation: .easeIn(duration: 0.3))) { p in
            if let i = p.image { Backdrop(image: wide.isEmpty ? nil : i, blurred: wide.isEmpty ? i : nil, tint: .clear, height: height) } else { Color.clear }
        }.id(wide.first).allowsHitTesting(false)
    }
}

struct RowActions: View {
    let bucket: () -> Void
    let rate: () -> Void
    var body: some View {
        HStack(spacing: 7) {
            Button(action: bucket) { Label("Bucket list", systemImage: "bookmark") }.buttonStyle(PillButton()).help("Pune direct pe listă (⌘Enter)")
            Button("Notează", action: rate).buttonStyle(PillButton(prominent: true)).help("Pune nota și părerea (Enter)")
        }.fixedSize()
    }
}

struct ResultRow: View {
    let r: MetaResult
    let kind: MediaKind
    let on: Bool
    let bucket: () -> Void
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        HStack(spacing: 15) {
            RemotePoster(urls: r.posters, title: r.title, kind: kind, width: 58)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(r.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    if let y = r.year { Text(String(y)).foregroundStyle(Color.ink2).font(.system(size: 13)).fixedSize() }
                }
                let score = r.publicScore.flatMap { s in r.publicScoreSource.map { "\($0) \(scoreText(s))" } } ?? ""
                let line = [score, r.creator, r.genres.joined(separator: ", ")].filter { !$0.isEmpty }.joined(separator: "  ·  ")
                if !line.isEmpty { Text(line).font(.system(size: 12)).foregroundStyle(Color.ink2).lineLimit(1) }
                if !r.summary.isEmpty { Text(r.summary).font(.system(size: 12)).foregroundStyle(Color.ink3).lineLimit(2) }
            }
            Spacer(minLength: 8)
            if on || hover { RowActions(bucket: bucket, rate: action) }
        }
        .padding(9).background(RoundedRectangle(cornerRadius: 13).fill(on ? Color.selected : hover ? Color.selected.opacity(0.45) : .clear))
        .contentShape(Rectangle()).onTapGesture(perform: action).onHover { hover = $0 }
        .accessibilityElement(children: .contain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct PosterPicker: View {
    let item: MediaItem
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var s = Searcher()
    @State private var query = ""
    @State private var saving = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("Alege posterul").font(.display(22)); Spacer(); if s.busy || saving { ProgressView().controlSize(.small) } }
            TextField("Titlu", text: $query).fieldStyle()
            if let e = s.error { Text(e).font(.system(size: 12.5)).foregroundStyle(Color.ink2) }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 14)], spacing: 16) {
                    ForEach(s.results.filter { !$0.posters.isEmpty }) { r in
                        Button {
                            saving = true
                            Task {
                                let ok = await model.rematch(item.id, r)
                                saving = false
                                if ok { dismiss() } else { s.error = "Nu am putut descărca imaginea." }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                RemotePoster(urls: r.posters, title: r.title, kind: item.kind, width: 130)
                                Text(r.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                Text(r.year.map(String.init) ?? r.source).font(.system(size: 11)).foregroundStyle(Color.ink3)
                            }.frame(width: 130)
                        }.buttonStyle(.plain)
                    }
                }
            }
            HStack { Spacer(); Button("Închide") { dismiss() }.buttonStyle(PillButton()).keyboardShortcut(.cancelAction) }
        }.padding(22).frame(width: 650, height: 560).background(Color.bg).foregroundStyle(Color.ink)
            .onAppear { query = item.title }.onChange(of: query) { s.search(query, item.kind, model.metadata) }
    }
}
