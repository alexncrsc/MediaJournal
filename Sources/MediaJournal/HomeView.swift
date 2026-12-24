import SwiftUI
import MediaJournalCore

struct HomeView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let items = model.library.items(in: model.year)
        let going = items.filter { $0.status == .ongoing }.sorted { $0.updatedAt > $1.updatedAt }
        let recent = Array(items.sorted { $0.addedAt > $1.addedAt }.prefix(14))
        let top = model.library.top(10, in: model.year)
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(greeting).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink2)
                        Text(model.year.map { "Anul tău \(String($0))" } ?? "Toți anii tăi").font(.display(38))
                    }
                    Spacer()
                }
                if !model.proposals.isEmpty || (model.missingPosters.count > 4 && model.reviewState == .idle) { reviewBanner }
                if items.isEmpty { EmptyState() } else {
                    if let first = going.first { ContinueHero(items: [first] + going.dropFirst()) }
                    StatStrip(stats: Stats(items))
                    bucketRow
                    if !top.isEmpty {
                        VStack(alignment: .leading, spacing: 14) { SectionTitle("Top 10", sub: "după notele tale"); TopRow(items: top) }
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        SectionTitle("Adăugate recent")
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 18) { ForEach(recent) { PosterCard(item: $0, width: 140, showKind: true) } }.padding(.vertical, 8)
                        }.scrollClipDisabled()
                    }
                }
            }.padding(.horizontal, 36).padding(.top, 48).padding(.bottom, 50)
        }.debugAnchor()
    }

    @ViewBuilder private var bucketRow: some View {
        let list = model.library.bucketList.sorted { $0.updatedAt > $1.updatedAt }
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                HStack { SectionTitle("Din bucket list", sub: plural(list.count, "titlu", "titluri")); Spacer(); Button("Vezi lista") { model.section = .bucket }.buttonStyle(PillButton()) }
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 18) { ForEach(list.prefix(14)) { BucketCard(item: $0, width: 140) } }.padding(.vertical, 8)
                }.scrollClipDisabled()
            }
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) { case 5..<12: "Bună dimineața"; case 12..<18: "Bună ziua"; default: "Bună seara" }
    }

    private var reviewBanner: some View {
        HStack(spacing: 14) {
            Image(systemName: "wand.and.stars").font(.system(size: 20)).foregroundStyle(Color.gold)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.proposals.isEmpty ? "\(plural(model.missingPosters.count, "titlu", "titluri")) fără poster" : "\(plural(model.proposals.count, "propunere", "propuneri")) de verificat")
                    .font(.system(size: 14, weight: .semibold))
                Text("Titluri corectate, genuri și postere. Tu decizi ce rămâne.").font(.system(size: 12.5)).foregroundStyle(Color.ink2)
            }
            Spacer()
            Button(model.proposals.isEmpty ? "Completează" : "Verifică") { model.section = .review; if model.proposals.isEmpty { model.startReview() } }
                .buttonStyle(PillButton(prominent: true, tint: .gold))
        }.padding(16).cardStyle()
    }
}

struct EmptyState: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "sparkles").font(.system(size: 36)).foregroundStyle(Color.gold)
            Text("Încă nimic aici").font(.display(24))
            Text("Adaugă primul titlu și jurnalul prinde viață.").foregroundStyle(Color.ink2)
            Button("Adaugă un titlu") { model.adding = true }.buttonStyle(PillButton(prominent: true))
        }.frame(maxWidth: .infinity).padding(.vertical, 70)
    }
}

struct ContinueHero: View {
    let items: [MediaItem]
    @EnvironmentObject var model: AppModel
    @State private var index = 0
    @State private var tint: Color?
    @State private var backdrop: NSImage?
    @State private var wide: NSImage?

    var body: some View {
        let item = items[min(index, items.count - 1)]
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle("Continuă", sub: plural(items.count, "titlu în curs", "titluri în curs"))
            ViewThatFits(in: .horizontal) { row(item, 4); row(item, 2); row(item, 0) }
                .background { HeroBackground(wide: wide, poster: backdrop, color: tint ?? item.kind.color) }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .task(id: [item.id.uuidString, item.posterFile ?? "", item.backdropFile ?? ""]) {
                    wide = nil; tint = nil; backdrop = nil
                    if let u = model.posterURL(item) { tint = await PosterCache.shared.tint(u); backdrop = await PosterCache.shared.load(u, 520) }
                    if let u = model.backdropURL(item) { wide = await PosterCache.shared.load(u, 1600) }
                }
        }
        .onChange(of: items.count) { index = 0 }
    }

    private func row(_ item: MediaItem, _ others: Int) -> some View {
            HStack(spacing: 26) {
                Button { model.open(item) } label: { PosterView(item: item, width: 158).shadow(color: .black.opacity(0.5), radius: 18, y: 8) }.buttonStyle(.plain)
                    .accessibilityLabel("Deschide \(item.title)")
                VStack(alignment: .leading, spacing: 10) {
                    Label(item.kind.singular.uppercased(), systemImage: item.kind.icon).font(.system(size: 11, weight: .bold)).foregroundStyle(.white.opacity(0.85))
                    Text(item.title).font(.display(32)).lineLimit(2).minimumScaleFactor(0.7).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                    Text([item.progressText ?? item.total.flatMap { n in item.kind == .anime ? plural(n, "episod", "episoade") : item.kind == .manga ? plural(n, "capitol", "capitole") : item.kind == .book ? plural(n, "pagină", "pagini") : nil }, item.platform.isEmpty ? nil : item.platformText, item.creator.isEmpty ? nil : item.creator].compactMap { $0 }.joined(separator: "  ·  "))
                        .font(.system(size: 13.5)).foregroundStyle(.white.opacity(0.82)).lineLimit(1)
                    HStack(spacing: 9) {
                        if let l = item.advanceLabel { Button(l) { model.update(item.id) { $0.advance() } }.buttonStyle(HeroButton(solid: true)) }
                        Button("Am terminat") { model.finish(item) }.buttonStyle(HeroButton(solid: item.advanceLabel == nil))
                    }.fixedSize().padding(.top, 6)
                }.frame(minWidth: 250, idealWidth: 330, maxWidth: 520, alignment: .leading)
                Spacer(minLength: 10)
                if items.count > 1 && others > 0 {
                    HStack(spacing: 10) {
                        ForEach(Array(items.enumerated()).filter { $0.offset != index }.prefix(others), id: \.element.id) { n, i in
                            Button { withAnimation(.smooth(duration: 0.3)) { index = n } } label: { PosterView(item: i, width: 74, radius: 8, pixels: 240).opacity(0.92) }
                                .buttonStyle(.plain).help(i.title).accessibilityLabel(i.title)
                        }
                    }
                }
            }
            .padding(24).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HeroButton: ButtonStyle {
    var solid = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 16).padding(.vertical, 9)
            .foregroundStyle(solid ? .black : .white).background(Capsule().fill(.white.opacity(solid ? 0.95 : 0.18)))
            .opacity(configuration.isPressed ? 0.7 : 1).contentShape(Capsule())
    }
}

struct StatStrip: View {
    let stats: Stats
    var body: some View {
        HStack(spacing: 14) {
            StatTile(value: "\(stats.total)", label: "Titluri")
            StatTile(value: "\(stats.finished)", label: "Terminate")
            StatTile(value: "\(stats.ongoing)", label: "În curs")
            StatTile(value: stats.average.map { String(format: "%.1f", $0).replacingOccurrences(of: ".", with: ",") } ?? "–", label: "Nota medie")
            StatTile(value: "\(stats.tens)", label: "Note de 10")
        }
    }
}

struct StatTile: View {
    let value: String, label: String
    var delta: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.display(32)).contentTransition(.numericText())
            Text(label).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.75)
            if let delta { Text(delta).font(.system(size: 11.5)).foregroundStyle(Color.ink3) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(18).cardStyle().accessibilityElement(children: .combine)
    }
}

struct TopRow: View {
    let items: [MediaItem]
    @EnvironmentObject var model: AppModel
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .bottom, spacing: 12) {
                ForEach(Array(items.enumerated()), id: \.element.id) { n, i in
                    HStack(alignment: .bottom, spacing: n > 8 ? -6 : -9) {
                        Text("\(n + 1)").font(.system(size: 112, weight: .black, design: .serif)).tracking(n > 8 ? -7 : 0).foregroundStyle(Color.ink.opacity(0.38)).fixedSize().frame(height: 92).padding(.bottom, 42).accessibilityHidden(true)
                        PosterCard(item: i, width: 132, showKind: true)
                    }
                }
            }.padding(.vertical, 8)
        }.scrollClipDisabled()
    }
}
