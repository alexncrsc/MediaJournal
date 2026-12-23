import SwiftUI
import UniformTypeIdentifiers
import MediaJournalCore

struct DetailView: View {
    let item: MediaItem
    @EnvironmentObject var model: AppModel
    @State private var tint: Color?
    @State private var poster: NSImage?
    @State private var wide: NSImage?
    @State private var picking = false
    @State private var refreshing = false
    @State private var fullSummary = false
    @State private var title = ""
    @FocusState private var editingTitle: Bool

    private func bind<T>(_ k: WritableKeyPath<MediaItem, T>) -> Binding<T> {
        Binding(get: { (model.item(item.id) ?? item)[keyPath: k] }, set: { v in model.update(item.id) { $0[keyPath: k] = v } })
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.bg
            ScrollView {
                ZStack(alignment: .top) {
                    Backdrop(image: wide.map(Image.init(nsImage:)), blurred: poster.map(Image.init(nsImage:)), tint: tint ?? item.kind.color, height: 460)
                    content.padding(.horizontal, 36).padding(.top, wide == nil ? 96 : 200).padding(.bottom, 60).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.debugAnchor()
            Button { close() } label: { Label("Înapoi", systemImage: "chevron.left") }.buttonStyle(PillButton())
                .keyboardShortcut(.cancelAction).padding(.leading, 34).padding(.top, 40)
        }
        .task(id: [item.posterFile, item.backdropFile]) {
            if let u = model.posterURL(item) { tint = await PosterCache.shared.tint(u); poster = await PosterCache.shared.load(u, 520) } else { tint = nil; poster = nil }
            if let u = model.backdropURL(item) { wide = await PosterCache.shared.load(u, 2000) } else { wide = nil }
        }
        // Titlul e editabil; la deschidere nu trebuie să primească el tastele.
        .onAppear { DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) } }
        .sheet(isPresented: $picking) { PosterPicker(item: item).environmentObject(model) }
    }

    private func close() { withAnimation(.smooth(duration: 0.2)) { model.openID = nil } }

    private var content: some View {
        HStack(alignment: .top, spacing: 34) {
            VStack(spacing: 13) {
                PosterView(item: item, width: 224, radius: 15, pixels: 1000).shadow(color: .black.opacity(0.4), radius: 26, y: 14)
                Menu {
                    Button("Caută alt poster…") { picking = true }
                    Button("Alege o imagine de pe Mac…") { chooseFile() }
                    if item.posterFile != nil { Button("Scoate posterul") { model.update(item.id) { $0.posterFile = nil; $0.posterURL = nil } } }
                } label: { Label("Schimbă posterul", systemImage: "photo").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.ink2) }
                    .menuStyle(.button).buttonStyle(.plain).fixedSize()
                Button {
                    refreshing = true
                    Task { await model.refresh(item.id); refreshing = false }
                } label: {
                    HStack(spacing: 7) {
                        if refreshing { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.clockwise") }
                        Text(refreshing ? "Actualizez…" : "Actualizează datele")
                    }.font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.ink2).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(refreshing).help("Caută din nou scorul, distribuția și imaginile. Notele tale nu se schimbă.")
            }
            VStack(alignment: .leading, spacing: 23) {
                header
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { scores }
                    VStack(alignment: .leading, spacing: 12) { scores }
                }
                if !item.summary.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(item.summary).font(.system(size: 14)).lineSpacing(4.5).foregroundStyle(Color.ink2).textSelection(.enabled).lineLimit(fullSummary ? nil : 4).fixedSize(horizontal: false, vertical: true)
                        if item.summary.count > 380 || item.summary.filter({ $0 == "\n" }).count > 3 {
                            Button(fullSummary ? "Mai puțin" : "Citește tot") { fullSummary.toggle() }.buttonStyle(.plain).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.ink)
                        }
                    }
                }
                credits
                Rectangle().fill(Color.line).frame(height: 1)
                Field("Status") { StatusPicker(kind: item.kind, value: item.status) { s in model.update(item.id) { $0.setStatus(s, year: AppModel.thisYear) } } }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 30) { ratings }
                    VStack(alignment: .leading, spacing: 20) { ratings }
                }
                progress
                Field("Părerea mea") { TextArea(text: bind(\.opinion), hint: "Ce ți-a plăcut, ce nu… Chatul ține cont de asta.", height: 100) }
                Field("Observații") { TextArea(text: bind(\.notes), hint: notesHint(item.kind), height: 64) }
                details
                yearsBlock
                HStack {
                    if let s = item.sourceURL, let u = URL(string: s) { Link("Vezi sursa", destination: u).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.ink2) }
                    Spacer()
                    Button { model.delete(item.id) } label: { Label("Șterge", systemImage: "trash") }.buttonStyle(PillButton())
                }
            }.frame(maxWidth: 740, alignment: .leading)
        }
    }

    @ViewBuilder private var scores: some View {
        ScorePair(mine: item.rating, score: item.publicScore, source: item.publicScoreSource, votes: item.publicVotes)
        Button { model.toggleBucket(item.id) } label: { Label(item.bucketLabel, systemImage: item.inBucketList ? "bookmark.fill" : "bookmark").frame(height: 24) }.buttonStyle(PillButton()).fixedSize()
    }

    @ViewBuilder private var ratings: some View {
        Field("Nota mea / 10") { RatingPicker(value: bind(\.rating)) }
        Field("Plăcere / 5") { RatingPicker(value: bind(\.enjoyment), max: 5, symbol: "heart").frame(height: 32) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu { ForEach(MediaKind.allCases) { k in Button(k.singular) { model.update(item.id) { $0.kind = k; if !k.statuses.contains($0.status) { $0.status = .ongoing } } } } } label: {
                Label(item.kind.singular.uppercased(), systemImage: item.kind.icon).font(.system(size: 11.5, weight: .bold)).foregroundStyle(Color.ink)
            }.menuStyle(.button).buttonStyle(.plain).fixedSize().help("Schimbă categoria")
            // Textul ascuns dă înălțimea; câmpul editabil singur se taie la a doua linie.
            Text(title.isEmpty ? " " : title).font(.display(40)).lineLimit(3).fixedSize(horizontal: false, vertical: true).padding(.trailing, 14).hidden().accessibilityHidden(true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topLeading) { TextField("Titlu", text: $title, axis: .vertical).focused($editingTitle)
                    .onAppear { title = item.title }
                    .onChange(of: item.title) { if !editingTitle { title = item.title } }
                    // Un titlu gol nu se salvează; la ieșirea din câmp revine cel vechi.
                    .onChange(of: title) { let t = title.trimmingCharacters(in: .whitespacesAndNewlines); if editingTitle, !t.isEmpty { model.update(item.id) { $0.title = t } } }
                    .onChange(of: editingTitle) { if !editingTitle { title = model.item(item.id)?.title ?? title } }
                    .textFieldStyle(.plain).font(.display(40)).lineLimit(1...3).fixedSize(horizontal: false, vertical: true) }
            let facts = [item.releaseYear.map(String.init), runtimeText(item), item.volume.isEmpty ? nil : item.volume, item.genres.isEmpty ? nil : item.genres.joined(separator: ", "), item.platform.isEmpty ? nil : item.platformText].compactMap { $0 }.joined(separator: "  ·  ")
            if !facts.isEmpty { Text(facts).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.ink2) }
        }
    }

    @ViewBuilder private var credits: some View {
        if !item.creator.isEmpty || !item.cast.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                if !item.creator.isEmpty { credit(creatorLabel(item.kind), item.creator) }
                if !item.cast.isEmpty { credit("Distribuție", item.cast.prefix(8).joined(separator: ", ")) }
            }
        }
    }
    private func credit(_ l: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(l).foregroundStyle(Color.ink3).frame(width: 82, alignment: .leading)
            Text(v).foregroundStyle(Color.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }.font(.system(size: 13))
    }

    @ViewBuilder private var progress: some View {
        if let label = item.advanceLabel {
            Field("Progres") {
                HStack(spacing: 12) {
                    switch item.kind {
                    case .series: NumberField(label: "Sezon", value: bind(\.season)); NumberField(label: "Episod", value: bind(\.episode))
                    case .anime: NumberField(label: "Episod", value: bind(\.episode)); NumberField(label: "din", value: bind(\.total))
                    case .manga: NumberField(label: "Capitol", value: bind(\.chapter)); NumberField(label: "din", value: bind(\.total))
                    case .book: NumberField(label: "Pagina", value: bind(\.page)); NumberField(label: "din", value: bind(\.total))
                    default: HoursField(value: bind(\.hours))
                    }
                    Button(label) { model.update(item.id) { $0.advance() } }.buttonStyle(PillButton())
                }
            }
        }
    }

    private var details: some View {
        Field("Detalii") {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 9) {
                GridRow { labeled("Gen") { CommaField(values: bind(\.genres)) }; labeled("An lansare") { TextField("–", value: bind(\.releaseYear), format: .number.grouping(.never)).fieldStyle() } }
                GridRow {
                    labeled(creatorLabel(item.kind)) { TextField("–", text: bind(\.creator)).fieldStyle() }
                    if item.kind == .game { labeled("Platformă") { TextField("PC, PS5…", text: bind(\.platform)).fieldStyle() } }
                    if item.kind == .book || item.kind == .manga { labeled("Serie / Volum") { TextField("–", text: bind(\.volume)).fieldStyle() } }
                }
                GridRow { date("Început", bind(\.startedAt)); date("Terminat", bind(\.finishedAt)) }
            }
        }
    }
    private func labeled<C: View>(_ l: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(l).font(.system(size: 11.5)).foregroundStyle(Color.ink3); c() }.frame(maxWidth: 300, alignment: .leading)
    }
    private func date(_ l: String, _ b: Binding<Date?>) -> some View { labeled(l) { OptionalDate(label: l, date: b) } }

    private var yearsBlock: some View {
        Field("Ani în jurnal") {
            Flow {
                ForEach(item.years, id: \.self) { y in
                    HStack(spacing: 6) {
                        Text(String(y)).font(.system(size: 12.5, weight: .semibold))
                        if item.years.count > 1 {
                            Button { model.update(item.id) { $0.years.removeAll { $0 == y } } } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }.buttonStyle(.plain).accessibilityLabel("Scoate anul \(String(y))")
                        }
                    }.padding(.horizontal, 12).padding(.vertical, 7).background(Capsule().fill(Color.card)).overlay(Capsule().strokeBorder(Color.line))
                }
                Menu {
                    ForEach((1980...AppModel.thisYear).reversed().filter { !item.years.contains($0) }, id: \.self) { y in
                        Button(String(y)) { model.update(item.id) { $0.years = ($0.years + [y]).sorted() } }
                    }
                } label: { Label("Alt an", systemImage: "plus").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.ink2).padding(.horizontal, 8).padding(.vertical, 7) }
                    .menuStyle(.button).buttonStyle(.plain).fixedSize()
            }
        }
    }

    private func chooseFile() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]
        if p.runModal() == .OK, let u = p.url { model.setPoster(item.id, file: u) }
    }
}

func creatorLabel(_ k: MediaKind) -> String {
    switch k { case .movie: "Regizor"; case .series, .anime: "Creator"; case .game: "Studio"; case .manga, .book: "Autor" }
}

struct HoursField: View {
    @Binding var value: Double?
    var body: some View {
        HStack(spacing: 7) { Text("Ore jucate").foregroundStyle(Color.ink2); TextField("–", value: $value, format: .number).fieldStyle().frame(width: 70).accessibilityLabel("Ore jucate") }.font(.system(size: 13)).fixedSize()
    }
}

struct OptionalDate: View {
    let label: String
    @Binding var date: Date?
    var body: some View {
        if date != nil {
            HStack(spacing: 4) {
                DatePicker(label, selection: Binding(get: { date ?? Date() }, set: { date = $0 }), in: ...Date(), displayedComponents: .date).labelsHidden()
                Button { date = nil } label: { Image(systemName: "xmark") }.buttonStyle(IconButton()).accessibilityLabel("Scoate data")
            }
        } else { Button("Adaugă data") { date = Date() }.buttonStyle(PillButton()) }
    }
}

/// Listă scrisă cu virgule; se salvează la Enter sau când părăsești câmpul.
struct CommaField: View {
    @Binding var values: [String]
    @State private var text = ""
    @FocusState private var on: Bool
    var body: some View {
        TextField("Horror, Drama…", text: $text).fieldStyle().focused($on)
            .onAppear { text = values.joined(separator: ", ") }.onChange(of: values) { if !on { text = values.joined(separator: ", ") } }
            .onSubmit(commit).onChange(of: on) { if !on { commit() } }.onDisappear(perform: commit)
    }
    private func commit() {
        let v = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if v != values { values = v }
    }
}
