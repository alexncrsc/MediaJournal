import SwiftUI
import MediaJournalCore

struct ReviewView: View {
    @EnvironmentObject var model: AppModel

    /// Întâi titlurile pe care propunerea le schimbă.
    private var ordered: [Proposal] {
        let changed = Set(model.proposals.filter { p in model.item(p.id).map { $0.title != p.title } ?? false }.map(\.id))
        return model.proposals.filter { changed.contains($0.id) } + model.proposals.filter { !changed.contains($0.id) }
    }
    private var busy: Bool { switch model.reviewState { case .asking, .posters: true; default: false } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("De verificat").font(.display(36))
                        Text("Titluri corectate, genuri și postere găsite. Notele și statusurile tale nu se schimbă.").font(.system(size: 13.5)).foregroundStyle(Color.ink2)
                    }
                    Spacer()
                    if !model.proposals.isEmpty && !busy {
                        Button("Acceptă tot (\(model.proposals.count))") { model.accept(model.proposals) }.buttonStyle(PillButton(prominent: true, tint: .gold))
                    }
                }
                switch model.reviewState {
                case .asking: status("Sonnet verifică titlurile…", nil)
                case .posters(let a, let b): status("Caut postere: \(a) din \(b)", Double(a) / Double(max(b, 1)))
                case .failed(let m):
                    HStack { Label(m, systemImage: "exclamationmark.triangle").foregroundStyle(Color.ink2); Spacer(); Button("Încearcă din nou") { model.startReview() }.buttonStyle(PillButton()) }.padding(16).cardStyle()
                case .idle: EmptyView()
                }
                LazyVStack(spacing: 8) { ForEach(ordered) { p in if let i = model.item(p.id) { ProposalRow(p: p, item: i) } } }
                let left = model.missingPosters.filter { i in !model.proposals.contains { $0.id == i.id } }
                if !left.isEmpty && !busy {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            SectionTitle("Fără poster", sub: plural(left.count, "titlu", "titluri")); Spacer()
                            Button("Caută automat") { model.startReview() }.buttonStyle(PillButton())
                        }
                        LazyVStack(spacing: 6) { ForEach(left) { ListRow(item: $0) } }
                    }.padding(.top, 10)
                }
                if model.proposals.isEmpty && left.isEmpty && !busy {
                    VStack(spacing: 10) { Image(systemName: "checkmark.seal.fill").font(.system(size: 36)).foregroundStyle(Color.gold); Text("Totul e la locul lui").font(.display(22)) }.frame(maxWidth: .infinity).padding(.vertical, 80)
                }
            }.padding(.horizontal, 36).padding(.top, 48).padding(.bottom, 50)
        }
    }
    private func status(_ t: String, _ v: Double?) -> some View {
        HStack(spacing: 14) {
            if let v { ProgressView(value: v).frame(width: 180) } else { ProgressView().controlSize(.small) }
            Text(t).font(.system(size: 13.5, weight: .medium))
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).cardStyle()
    }
}

struct ProposalRow: View {
    let p: Proposal
    let item: MediaItem
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack(spacing: 16) {
            RemotePoster(urls: p.meta?.posters ?? [], title: p.title, kind: item.kind, width: 58)
            VStack(alignment: .leading, spacing: 5) {
                if p.title != item.title { Text(item.title).font(.system(size: 12.5)).strikethrough().foregroundStyle(Color.ink3) }
                Text(p.title).font(.system(size: 15.5, weight: .semibold))
                Text([p.year.map(String.init), p.genres.isEmpty ? nil : p.genres.joined(separator: ", "), p.meta.map { m in normalizedTitle(m.title) == normalizedTitle(p.title) ? nil : "poster: \(m.title)" } ?? "poster negăsit"].compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.system(size: 12.5)).foregroundStyle(Color.ink2).lineLimit(1)
            }
            Spacer()
            if let s = p.meta?.publicScore {
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(spacing: 4) { Image(systemName: "person.2.fill").font(.system(size: 10)).foregroundStyle(Color.ink3); Text(scoreText(s)).font(.system(size: 14, weight: .bold)).monospacedDigit() }
                    Text(p.meta?.publicScoreSource ?? "").font(.system(size: 11)).foregroundStyle(Color.ink3)
                }.accessibilityElement(children: .combine)
            }
            Label(item.kind.singular, systemImage: item.kind.icon).font(.system(size: 12)).foregroundStyle(Color.ink3)
            Button("Refuză") { withAnimation(.snappy) { model.reject(p) } }.buttonStyle(PillButton())
            Button("Acceptă") { withAnimation(.snappy) { model.accept([p]) } }.buttonStyle(PillButton(prominent: true))
        }.padding(12).cardStyle(14)
    }
}
