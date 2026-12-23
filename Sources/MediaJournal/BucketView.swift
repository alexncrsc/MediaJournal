import SwiftUI
import MediaJournalCore

/// Tot ce vrei să vezi, să joci sau să citești, indiferent de an.
struct BucketView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var kind: MediaKind?
    @State private var chosen: UUID?

    var body: some View {
        let all = model.library.bucketList
        let shown = all.filter { kind == nil || $0.kind == kind }.sorted { $0.updatedAt > $1.updatedAt }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Bucket list").font(.display(38))
                        Text(all.isEmpty ? "Ce vrei să vezi, să joci și să citești" : "\(plural(all.count, "titlu te așteaptă", "titluri te așteaptă"))").font(.system(size: 13.5)).foregroundStyle(Color.ink2)
                    }
                    Spacer()
                    if !shown.isEmpty {
                        Button { roll(shown) } label: { Label(chosen == nil ? "Alege tu pentru mine" : "Alege altceva", systemImage: "dice.fill") }
                            .buttonStyle(PillButton(prominent: true, tint: .gold)).disabled(shown.count == 1 && chosen != nil)
                    }
                }
                if !all.isEmpty {
                    Flow {
                        Chip(text: "Toate \(all.count)", on: kind == nil) { set(nil) }
                        ForEach(MediaKind.allCases) { k in
                            let n = all.filter { $0.kind == k }.count
                            Chip(text: n > 0 ? "\(k.label) \(n)" : k.label, icon: k.icon, color: k.color, on: kind == k) { set(kind == k ? nil : k) }.opacity(n > 0 || kind == k ? 1 : 0.55)
                        }
                    }
                }
                if let i = shown.first(where: { $0.id == chosen }) {
                    ChosenCard(item: i).id(i.id).transition(still ? .opacity : .scale(scale: 0.97).combined(with: .opacity))
                }
                if shown.isEmpty { empty(all.isEmpty) } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 22, alignment: .leading)], alignment: .leading, spacing: 30) {
                        ForEach(shown) { BucketCard(item: $0) }
                    }
                }
            }.padding(.horizontal, 36).padding(.top, 48).padding(.bottom, 50)
        }
        #if DEBUG
        .onAppear { if DebugOpen.dice { roll(shown) } }
        #endif
    }

    private func set(_ k: MediaKind?) { kind = k; chosen = nil }
    private func roll(_ list: [MediaItem]) {
        let pool = list.filter { $0.id != chosen }
        withAnimation(still ? nil : .snappy(duration: 0.3)) { chosen = (pool.isEmpty ? list : pool).randomElement()?.id }
    }

    private func empty(_ nothing: Bool) -> some View {
        VStack(spacing: 13) {
            Image(systemName: kind?.icon ?? "bookmark.fill").font(.system(size: 42)).foregroundStyle(kind?.color ?? Color.gold)
            Text(nothing ? "Lista ta e goală, deocamdată" : "Nimic la \(kind?.label.lowercased() ?? "") încă").font(.display(24))
            Text("Pune aici orice vrei să prinzi cândva. Semnul de carte de pe orice titlu face același lucru.").font(.system(size: 13.5)).foregroundStyle(Color.ink2).multilineTextAlignment(.center).frame(maxWidth: 380)
            HStack(spacing: 10) {
                Button("Adaugă un titlu") { if let kind { model.addKind = kind }; model.adding = true }.buttonStyle(PillButton(prominent: true))
                Button("Cere o recomandare") { withAnimation(.smooth(duration: 0.25)) { model.chatOpen = true } }.buttonStyle(PillButton())
            }.padding(.top, 6)
        }.frame(maxWidth: .infinity).padding(.vertical, 90)
    }
}

/// Card de poster cu „Am terminat” dedesubt.
struct BucketCard: View {
    let item: MediaItem
    var width: CGFloat = 150
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            PosterCard(item: item, width: width, showKind: true)
            Button { model.finish(item) } label: { Label("Am terminat", systemImage: "checkmark").frame(maxWidth: .infinity) }.buttonStyle(PillButton())
                .help("Trece la Finished și pune nota").accessibilityLabel("Am terminat \(item.title)")
        }.frame(width: width)
    }
}

struct ChosenCard: View {
    let item: MediaItem
    @EnvironmentObject var model: AppModel
    @State private var wide: NSImage?
    @State private var poster: NSImage?
    @State private var tint: Color?
    var body: some View {
        HStack(spacing: 26) {
            Button { model.open(item) } label: { PosterView(item: item, width: 150).shadow(color: .black.opacity(0.5), radius: 18, y: 8) }.buttonStyle(.plain).accessibilityLabel("Deschide \(item.title)")
            VStack(alignment: .leading, spacing: 9) {
                Text(item.kind == .book || item.kind == .manga ? "Citește" : item.kind == .game ? "Joacă" : "Vezi").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                Text(item.title).font(.display(32)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                let line = [item.releaseYear.map(String.init), item.runtime.map(runtimeText), item.genres.isEmpty ? nil : item.genres.prefix(3).joined(separator: ", "), item.publicScore.flatMap { s in item.publicScoreSource.map { "\($0) \(scoreText(s))" } }].compactMap { $0 }.joined(separator: "  ·  ")
                if !line.isEmpty { Text(line).font(.system(size: 13.5, weight: .medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1) }
                if !item.summary.isEmpty { Text(item.summary).font(.system(size: 13)).lineSpacing(3).foregroundStyle(.white.opacity(0.82)).lineLimit(3).frame(maxWidth: 560, alignment: .leading) }
                HStack(spacing: 9) {
                    Button("Încep acum") { model.update(item.id) { $0.setStatus(.ongoing, year: AppModel.thisYear) }; model.open(item) }.buttonStyle(HeroButton(solid: true))
                    Button("Am terminat") { model.finish(item) }.buttonStyle(HeroButton())
                }.fixedSize().padding(.top, 5)
            }
            Spacer(minLength: 0)
        }
        .padding(24).frame(maxWidth: .infinity, alignment: .leading)
        .background { HeroBackground(wide: wide, poster: poster, color: tint ?? item.kind.color) }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .task(id: [item.posterFile, item.backdropFile]) {
            if let u = model.posterURL(item) { tint = await PosterCache.shared.tint(u); poster = await PosterCache.shared.load(u, 520) }
            if let u = model.backdropURL(item) { wide = await PosterCache.shared.load(u, 1600) }
        }
    }
}

/// Fundalul cardurilor mari: imaginea lată sau posterul estompat, mereu destul de închis pentru text alb.
struct HeroBackground: View {
    let wide: NSImage?
    let poster: NSImage?
    let color: Color
    var body: some View {
        LinearGradient(colors: [color.mix(.black, 0.35), color.mix(.black, 0.78)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                if let wide { Image(nsImage: wide).resizable().scaledToFill().opacity(0.6) }
                else if let poster { Image(nsImage: poster).resizable().scaledToFill().blur(radius: 50).opacity(0.35) }
            }
            .overlay(LinearGradient(colors: [.black.opacity(wide == nil ? 0.2 : 0.72), .black.opacity(wide == nil ? 0.1 : 0.3)], startPoint: .leading, endPoint: .trailing))
    }
}

extension AppModel {
    /// Terminat acum: trece pe Finished și deschide fișa, pentru notă și părere.
    func finish(_ item: MediaItem) {
        update(item.id) { $0.setStatus(.finished, year: Self.thisYear) }
        open(item)
    }
}

extension MediaItem {
    var bucketLabel: String {
        status == .planned && !hasMyInput ? "Șterge din jurnal" : inBucketList ? "Scoate din bucket list" : status == .finished || status == .dropped ? "Vreau din nou" : "Adaugă în bucket list"
    }
}

struct BucketButton: View {
    let item: MediaItem
    @EnvironmentObject var model: AppModel
    var body: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { model.toggleBucket(item.id) } } label: {
            Image(systemName: item.inBucketList ? "bookmark.fill" : "bookmark").font(.system(size: 12, weight: .bold))
                .foregroundStyle(item.inBucketList ? Color(hex: 0xF6BD4A) : .white).frame(width: 27, height: 27).background(Circle().fill(.black.opacity(0.72))).contentShape(Circle())
        }.buttonStyle(.plain).help(item.bucketLabel).accessibilityLabel("\(item.bucketLabel): \(item.title)")
    }
}
