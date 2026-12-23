import SwiftUI
import MediaJournalCore

enum SortKey: String, CaseIterable, Identifiable {
    case recent = "Adăugate recent", rating = "Notă", title = "Titlu", publicScore = "Scor public", release = "An lansare", updated = "Modificate recent"
    var id: String { rawValue }
}

struct LibraryView: View {
    let kind: MediaKind?
    @EnvironmentObject var model: AppModel
    @AppStorage("sort") private var sort: SortKey = .rating
    @AppStorage("asList") private var asList = false
    @State private var status: Status?
    @State private var minRating: Int?
    @State private var genre: String?
    @State private var platform: String?
    @FocusState private var searching: Bool

    private var base: [MediaItem] { model.library.items(in: model.year, kind: kind) }

    private var shown: [MediaItem] {
        let typed = model.search.trimmingCharacters(in: .whitespaces), q = searchKey(typed)
        let list = base.filter { i in
            (status == nil || i.status == status) && (minRating == nil || (i.rating ?? 0) >= Double(minRating!))
                && (genre == nil || i.genres.contains(genre!)) && (platform == nil || i.platforms.contains(platform!))
                && (typed.isEmpty || (q.isEmpty ? i.title.contains(typed) || i.opinion.contains(typed) : searchKey([i.title, i.creator, i.volume, i.platform, i.genres.joined(separator: " "), i.opinion].joined(separator: " ")).contains(q)))
        }
        switch sort {
        case .recent: return list.sorted { $0.addedAt > $1.addedAt }
        case .updated: return list.sorted { $0.updatedAt > $1.updatedAt }
        case .rating: return list.sorted { ($0.rating ?? -1, $1.title.lowercased()) > ($1.rating ?? -1, $0.title.lowercased()) }
        case .publicScore: return list.sorted { ($0.trustedScore ?? -1, $1.title.lowercased()) > ($1.trustedScore ?? -1, $0.title.lowercased()) }
        case .title: return list.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .release: return list.sorted { ($0.releaseYear ?? 0) > ($1.releaseYear ?? 0) }
        }
    }

    var body: some View {
        let list = shown
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if let kind { Image(systemName: kind.icon).font(.system(size: 24)).foregroundStyle(kind.color) }
                    Text(kind?.label ?? "Biblioteca").font(.display(36)).lineLimit(1).fixedSize()
                    Text(list.count == base.count ? plural(base.count, "titlu", "titluri") : "\(list.count) din \(base.count)").font(.system(size: 13)).foregroundStyle(Color.ink3).lineLimit(1)
                    Spacer(minLength: 8)
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.ink3)
                        TextField("Caută titlu, autor, gen…", text: $model.search).textFieldStyle(.plain).focused($searching).frame(minWidth: 90, idealWidth: 190, maxWidth: 190)
                        if !model.search.isEmpty { Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Color.ink3).accessibilityLabel("Golește căutarea") }
                    }.font(.system(size: 13)).padding(.horizontal, 12).padding(.vertical, 8).cardStyle(10)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top) { chips(wrap: false); Spacer(minLength: 12); filters }
                    VStack(alignment: .leading, spacing: 10) { chips(wrap: true); filters.padding(.leading, -10) }
                }
                if base.isEmpty { EmptyState() }
                else if list.isEmpty {
                    VStack(spacing: 12) {
                        Text("Niciun titlu nu se potrivește").font(.display(22))
                        Button("Șterge filtrele") { status = nil; minRating = nil; genre = nil; platform = nil; model.search = "" }.buttonStyle(PillButton())
                    }.frame(maxWidth: .infinity).padding(.vertical, 70)
                } else if asList {
                    LazyVStack(spacing: 6) { ForEach(list) { ListRow(item: $0) } }
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 158, maximum: 200), spacing: 22, alignment: .leading)], alignment: .leading, spacing: 28) {
                        ForEach(list) { PosterCard(item: $0, showKind: kind == nil) }
                    }
                }
            }.padding(.horizontal, 36).padding(.top, 48).padding(.bottom, 50)
        }
        .onChange(of: model.focusSearch) { searching = true }
        .onAppear { if model.focusSearch > 0 { searching = true } }
    }

    @ViewBuilder private func chips(wrap: Bool) -> some View {
        let all = Group {
            Chip(text: "Toate", on: status == nil) { status = nil }
            ForEach((kind?.statuses ?? Status.allCases).filter { s in base.contains { $0.status == s } }) { s in
                Chip(text: "\(s.rawValue) \(base.filter { $0.status == s }.count)", icon: s.icon, color: s.color, on: status == s) { status = status == s ? nil : s }
            }
        }
        if wrap { Flow { all } } else { HStack(spacing: 7) { all }.fixedSize() }
    }

    private var filters: some View {
        HStack(spacing: 2) {
            filter("Notă", minRating.map { $0 == 10 ? "Nota 10" : "Nota \($0)+" }) {
                Button("Orice notă") { minRating = nil }
                ForEach([10, 9, 8, 7, 6, 5], id: \.self) { n in Button(n == 10 ? "10" : "\(n) sau mai mult") { minRating = n } }
            }
            let genres = Set(base.flatMap(\.genres)).sorted()
            if !genres.isEmpty { filter("Gen", genre) { Button("Orice gen") { genre = nil }; ForEach(genres, id: \.self) { g in Button(g) { genre = g } } } }
            let plats = Set(base.flatMap(\.platforms)).sorted()
            if !plats.isEmpty { filter("Platformă", platform) { Button("Orice platformă") { platform = nil }; ForEach(plats, id: \.self) { p in Button(p) { platform = p } } } }
            filter("Sortare", "Sortare: " + sort.rawValue.lowercased(), active: false) { ForEach(SortKey.allCases) { k in Button(k.rawValue) { sort = k } } }
            Button { asList.toggle() } label: { Image(systemName: asList ? "square.grid.2x2" : "list.bullet") }.buttonStyle(IconButton())
                .help(asList ? "Vezi postere" : "Vezi listă").accessibilityLabel(asList ? "Vezi postere" : "Vezi listă")
        }.fixedSize()
    }

    private func filter<C: View>(_ name: String, _ value: String?, active: Bool = true, @ViewBuilder _ content: () -> C) -> some View {
        Menu { content() } label: {
            HStack(spacing: 5) {
                Text(value ?? name).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(value != nil && active ? Color.gold : Color.ink2).padding(.horizontal, 10).padding(.vertical, 7).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).fixedSize().accessibilityLabel("\(name): \(value ?? "toate")")
    }
}

struct ListRow: View {
    let item: MediaItem
    @EnvironmentObject var model: AppModel
    @State private var hover = false
    var body: some View {
        Button { model.open(item) } label: {
            HStack(spacing: 14) {
                PosterView(item: item, width: 34, radius: 5, pixels: 160)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    let sub = [item.releaseYear.map(String.init), item.creator.isEmpty ? nil : item.creator, item.volume.isEmpty ? nil : item.volume, item.platform.isEmpty ? nil : item.platformText, item.genres.isEmpty ? nil : item.genres.joined(separator: ", ")].compactMap { $0 }.joined(separator: "  ·  ")
                    if !sub.isEmpty { Text(sub).font(.system(size: 12)).foregroundStyle(Color.ink3).lineLimit(1) }
                }
                Spacer()
                PublicScoreLabel(item: item)
                if let p = item.progressText { Text(p).font(.system(size: 12)).foregroundStyle(Color.ink2) }
                StatusTag(status: item.status).frame(width: 88, alignment: .leading)
                HStack(spacing: 4) {
                    if let r = item.rating { Image(systemName: "star.fill").font(.system(size: 10)).foregroundStyle(Color.gold); Text(formatNumber(r)).font(.system(size: 14, weight: .bold)).monospacedDigit() }
                }.frame(width: 46, alignment: .trailing)
                Color.clear.frame(width: 28, height: 1)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12).fill(hover ? Color.cardHover : Color.card)).contentShape(Rectangle())
        }.buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            if hover || item.inBucketList {
                Button { model.toggleBucket(item.id) } label: { Image(systemName: item.inBucketList ? "bookmark.fill" : "bookmark").foregroundStyle(item.inBucketList ? Color.gold : Color.ink2) }
                    .buttonStyle(IconButton()).padding(.trailing, 8).help(item.bucketLabel).accessibilityLabel(item.bucketLabel)
            }
        }
        .onHover { hover = $0 }.contextMenu { ItemMenu(item: item) }
    }
}
