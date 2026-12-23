import SwiftUI
import Charts
import MediaJournalCore

struct RecapView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let items = model.library.items(in: model.year)
        let s = Stats(items)
        let prev = model.year.map { Stats(model.library.items(in: $0 - 1)) }.flatMap { $0.total > 0 ? $0 : nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Retrospectivă").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.ink2)
                    Text(model.year.map(String.init) ?? "Toți anii").font(.system(size: 76, weight: .black, design: .serif))
                }
                if items.isEmpty { EmptyState() } else {
                    HStack(spacing: 14) {
                        StatTile(value: "\(s.total)", label: "Titluri", delta: delta(s.total, prev?.total))
                        StatTile(value: "\(s.finished)", label: "Terminate", delta: delta(s.finished, prev?.finished))
                        StatTile(value: dec(s.average), label: "Nota medie", delta: prev?.average.map { "\(dec($0)) în \(String(model.year! - 1))" })
                        StatTile(value: "\(s.tens)", label: "Note de 10", delta: delta(s.tens, prev?.tens))
                        StatTile(value: "\(s.dropped)", label: "Abandonate", delta: delta(s.dropped, prev?.dropped))
                    }
                    if let best = model.library.top(1, in: model.year).first { bestCard(best, tied: items.filter { $0.rating == best.rating && $0.enjoyment == best.enjoyment }.count) }
                    HStack(alignment: .top, spacing: 14) {
                        panel("Cum ai dat notele", "\(plural(s.rated, "titlu evaluat", "titluri evaluate"))") { RatingChart(stats: s) }
                        panel("Pe categorii", "câte titluri") {
                            BarList(rows: MediaKind.allCases.map { k in (k.label, model.library.items(in: model.year, kind: k).count) }.filter { $0.1 > 0 })
                        }
                    }
                    HStack(alignment: .top, spacing: 14) {
                        panel("Unde au ajuns", "după status") { BarList(rows: Status.allCases.map { st in (st.rawValue, items.filter { $0.status == st }.count) }.filter { $0.1 > 0 }) }
                        if model.year == nil && model.library.years(including: AppModel.thisYear).count > 1 {
                            panel("Pe ani", "câte titluri") { BarList(rows: model.library.years(including: AppModel.thisYear).prefix(12).map { y in (String(y), model.library.items(in: y).count) }) }
                        } else {
                            let g = Dictionary(grouping: items.flatMap(\.genres), by: { $0 }).map { ($0.key, $0.value.count) }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }
                            panel("Genurile tale", "cele mai dese") {
                                if g.isEmpty { Text("Apar după ce completezi genurile.").font(.system(size: 13)).foregroundStyle(Color.ink3) } else { BarList(rows: Array(g.prefix(6))) }
                            }
                        }
                    }
                    let apart = items.filter { $0.rating != nil && $0.trustedScore != nil && $0.publicScoreSource != nil }
                    if apart.count >= 5 {
                        panel("Tu și restul lumii", "unde nota ta diferă cel mai mult de scorul public") {
                            Dumbbells(items: Array(apart.sorted { gap($0) > gap($1) }.prefix(6)))
                        }
                    }
                    ForEach(MediaKind.allCases) { k in
                        let top = model.library.top(6, in: model.year, kind: k)
                        if !top.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                let ks = Stats(model.library.items(in: model.year, kind: k))
                                SectionTitle("Top \(k.label)", sub: "\(plural(ks.total, "titlu", "titluri")), \(ks.finished) terminate, nota medie \(dec(ks.average))")
                                ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 18) { ForEach(top) { PosterCard(item: $0, width: 126) } }.padding(.vertical, 6) }.scrollClipDisabled()
                            }.padding(.top, 8)
                        }
                    }
                }
            }.padding(.horizontal, 36).padding(.top, 48).padding(.bottom, 50)
        }.debugAnchor()
    }

    private func gap(_ i: MediaItem) -> Double { abs((i.rating ?? 0) - (i.publicScore ?? 0)) }
    private func dec(_ d: Double?) -> String { d.map { String(format: "%.1f", $0).replacingOccurrences(of: ".", with: ",") } ?? "–" }
    private func delta(_ n: Int, _ p: Int?) -> String? {
        guard let p, let y = model.year else { return nil }
        return n == p ? "la fel ca în \(String(y - 1))" : "\(n > p ? "+" : "−")\(abs(n - p)) față de \(String(y - 1))"
    }
    private func panel<C: View>(_ t: String, _ sub: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) { Text(t).font(.display(18)); Text(sub).font(.system(size: 12)).foregroundStyle(Color.ink3) }
            c()
            Spacer(minLength: 0)
        }.padding(20).frame(maxWidth: .infinity, minHeight: 250, alignment: .topLeading).cardStyle()
    }
    private func bestCard(_ i: MediaItem, tied: Int) -> some View {
        Button { model.open(i) } label: {
            HStack(spacing: 22) {
                PosterView(item: i, width: 96, radius: 10)
                VStack(alignment: .leading, spacing: 6) {
                    Text(tied > 1 ? "Unul dintre cele \(plural(tied, "titlu", "titluri")) de pe primul loc" : model.year == nil ? "Preferatul din toți anii" : "Titlul anului").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.gold)
                    Text(i.title).font(.display(30)).lineLimit(2)
                    Text(i.opinion.isEmpty ? "\(i.kind.singular), nota \(i.rating.map(formatNumber) ?? "–")" : "„\(i.opinion)”").font(.system(size: 13.5)).foregroundStyle(Color.ink2).lineLimit(2)
                    if tied > 1 { Text("Dă inimi la Plăcere ca să rămână unul singur.").font(.system(size: 12)).foregroundStyle(Color.ink3) }
                }
                Spacer()
            }.padding(20).cardStyle().contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct RatingChart: View {
    let stats: Stats
    @State private var sel: String?
    var body: some View {
        Chart(1...10, id: \.self) { n in
            let c = stats.distribution[n - 1]
            BarMark(x: .value("Notă", "\(n)"), y: .value("Titluri", c), width: .ratio(0.62))
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                .foregroundStyle(Color.bar.opacity(sel == nil || sel == "\(n)" ? 1 : 0.45))
                .annotation(position: .top, spacing: 4) { if c > 0 { Text("\(c)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.ink2) } }
        }
        .chartXScale(domain: (1...10).map(String.init)).chartXSelection(value: $sel).chartYAxis(.hidden)
        .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.system(size: 11.5)).foregroundStyle(Color.ink3) } }
        .frame(height: 170)
        .overlay(alignment: .topLeading) {
            if let sel, let n = Int(sel) { Text("Nota \(n): \(plural(stats.distribution[n - 1], "titlu", "titluri"))").font(.system(size: 12, weight: .medium)).padding(.horizontal, 9).padding(.vertical, 5).background(Capsule().fill(Color.cardHover)) }
        }
        .accessibilityLabel("Distribuția notelor")
    }
}

struct BarList: View {
    let rows: [(String, Int)]
    var body: some View {
        let top = max(rows.map(\.1).max() ?? 1, 1)
        VStack(spacing: 11) {
            ForEach(rows, id: \.0) { r in
                HStack(spacing: 12) {
                    Text(r.0).font(.system(size: 12.5)).foregroundStyle(Color.ink2).lineLimit(1).frame(width: 124, alignment: .leading)
                    GeometryReader { g in
                        UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4).fill(Color.bar).frame(width: max(3, g.size.width * CGFloat(r.1) / CGFloat(top)))
                    }.frame(height: 14)
                    Text("\(r.1)").font(.system(size: 12.5, weight: .semibold)).monospacedDigit().frame(width: 28, alignment: .trailing)
                }.help("\(r.0): \(plural(r.1, "titlu", "titluri"))").accessibilityElement(children: .combine)
            }
        }
    }
}

/// Două puncte pe aceeași scară 0–10: nota ta și scorul public.
struct Dumbbells: View {
    let items: [MediaItem]
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 16) { key(.gold, "Nota mea"); key(.ink3, "Scor public") }.padding(.bottom, 6)
            ForEach(items) { i in
                let a = i.rating ?? 0, b = i.publicScore ?? 0
                Button { model.open(i) } label: {
                    HStack(spacing: 16) {
                        Text(i.title).font(.system(size: 13, weight: .medium)).lineLimit(1).frame(width: 190, alignment: .leading)
                        GeometryReader { g in
                            let w = g.size.width - 12, y = g.size.height / 2
                            ZStack(alignment: .topLeading) {
                                Capsule().fill(Color.line).frame(width: g.size.width, height: 2).offset(y: y - 1)
                                Capsule().fill(Color.ink3).frame(width: w * abs(a - b) / 10, height: 2).offset(x: 6 + w * min(a, b) / 10, y: y - 1)
                                dot(.ink3).offset(x: w * b / 10 - 2, y: y - 8)
                                dot(.gold).offset(x: w * a / 10 - 2, y: y - 8)
                            }
                        }.frame(height: 26)
                        Text("\(formatNumber(a)) față de \(scoreText(b)) \(i.publicScoreSource ?? "")").font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.ink2).lineLimit(1).frame(width: 170, alignment: .leading)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help("\(i.title): \(formatNumber(a)) la tine, \(scoreText(b)) \(i.publicScoreSource ?? "")")
            }
        }
    }
    private func dot(_ c: Color) -> some View { Circle().fill(c).frame(width: 12, height: 12).padding(2).background(Circle().fill(Color.card)) }
    private func key(_ c: Color, _ t: String) -> some View { HStack(spacing: 6) { Circle().fill(c).frame(width: 9, height: 9); Text(t).font(.system(size: 12)).foregroundStyle(Color.ink2) } }
}
