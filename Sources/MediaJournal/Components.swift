import SwiftUI
import MediaJournalCore

struct StatusTag: View {
    let status: Status
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.icon).font(.system(size: 8.5, weight: .heavy)).foregroundStyle(status.color)
            Text(status.rawValue).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.ink2)
        }
    }
}

struct RatingBadge: View {
    let rating: Double
    var size: CGFloat = 12
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "star.fill").font(.system(size: size * 0.75)).foregroundStyle(Color(hex: 0xF6BD4A))
            Text(formatNumber(rating)).font(.system(size: size, weight: .bold)).foregroundStyle(.white).monospacedDigit()
        }
        .padding(.horizontal, size * 0.6).padding(.vertical, size * 0.32).background(Capsule().fill(.black.opacity(0.72)))
        .accessibilityLabel("Nota \(formatNumber(rating)) din 10")
    }
}

struct PosterCard: View {
    let item: MediaItem
    var width: CGFloat = 158
    var showKind = false
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var hover = false

    var body: some View {
        Button { model.open(item) } label: {
            VStack(alignment: .leading, spacing: 8) {
                PosterView(item: item, width: width)
                    .overlay(alignment: .topTrailing) { if let r = item.rating { RatingBadge(rating: r).padding(8) } }
                    .shadow(color: .black.opacity(hover ? 0.45 : 0.22), radius: hover ? 18 : 8, y: hover ? 10 : 4)
                    .scaleEffect(hover && !still ? 1.03 : 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).foregroundStyle(Color.ink)
                    HStack(spacing: 6) {
                        if showKind { Image(systemName: item.kind.icon).font(.system(size: 9.5)).foregroundStyle(item.kind.color) }
                        StatusTag(status: item.status).fixedSize()
                        Spacer(minLength: 4)
                        PublicScoreLabel(item: item)
                    }
                }
            }.frame(width: width, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topLeading) { if hover || item.inBucketList { BucketButton(item: item).padding(8) } }
        .onHover { h in withAnimation(.snappy(duration: 0.18)) { hover = h } }
        .help(item.title).accessibilityLabel("\(item.title), \(item.kind.singular), \(item.status.rawValue)")
        .contextMenu { ItemMenu(item: item) }
    }
}

struct ItemMenu: View {
    let item: MediaItem
    @EnvironmentObject var model: AppModel
    var body: some View {
        if let l = item.advanceLabel { Button(l) { model.update(item.id) { $0.advance() } } }
        Menu("Status") {
            ForEach(item.kind.statuses) { s in Button(s.rawValue) { model.update(item.id) { $0.setStatus(s, year: AppModel.thisYear) } } }
        }
        Menu("Notă") {
            ForEach((1...10).reversed(), id: \.self) { n in Button("\(n)") { model.update(item.id) { $0.rating = Double(n) } } }
            Button("Fără notă") { model.update(item.id) { $0.rating = nil } }
        }
        Button(item.bucketLabel) { model.toggleBucket(item.id) }
        Divider()
        Button("Șterge", role: .destructive) { model.delete(item.id) }
    }
}

struct RatingPicker: View {
    @Binding var value: Double?
    var max = 10
    var symbol: String?
    @State private var hover: Int?
    var body: some View {
        HStack(spacing: max == 10 ? 4 : 6) {
            ForEach(1...max, id: \.self) { n in
                let on = Double(n) <= Double(hover ?? Int((value ?? 0).rounded(.up)))
                Button { value = value == Double(n) ? nil : Double(n) } label: {
                    Group {
                        if let symbol { Image(systemName: on ? symbol + ".fill" : symbol).font(.system(size: 19)).foregroundStyle(on ? Color(hex: 0xF0567A) : Color.ink3) }
                        else {
                            Text("\(n)").font(.system(size: 13, weight: .bold)).monospacedDigit().foregroundStyle(on ? Color(hex: 0x1B1405) : Color.ink2)
                                .frame(width: 30, height: 32).background(RoundedRectangle(cornerRadius: 8).fill(on ? Color(hex: 0xF6BD4A) : Color.cardHover))
                        }
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).onHover { hover = $0 ? n : nil }.accessibilityLabel("\(n) din \(max)")
            }
            Text(value.map(formatNumber) ?? " ").font(.display(20)).foregroundStyle(Color.ink).padding(.leading, 6).monospacedDigit().frame(minWidth: 34, alignment: .leading)
        }
        .modifier(KeyFocus { k in
            switch k {
            case .step(let d): value = min(Double(max), Swift.max(1, (value ?? 0) + Double(d)))
            case .digit(let n): let v = n == 0 ? 10 : n; if v <= max { value = Double(v) }
            case .clear: value = nil
            }
        })
    }
}

struct SectionTitle: View {
    let text: String
    var sub: String?
    init(_ t: String, sub: String? = nil) { text = t; self.sub = sub }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(text).font(.display(21))
            if let sub { Text(sub).font(.system(size: 12.5)).foregroundStyle(Color.ink3) }
        }
    }
}

/// Rânduri care se rup pe lățime.
struct Flow: Layout {
    var spacing: CGFloat = 7
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = place(subviews, proposal.width ?? .infinity)
        return CGSize(width: proposal.width.map { min($0, r.width) } ?? r.width, height: r.height)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, p) in zip(subviews, place(subviews, b.width).points) { s.place(at: CGPoint(x: b.minX + p.x, y: b.minY + p.y), proposal: .unspecified) }
    }
    private func place(_ subs: Subviews, _ w: CGFloat) -> (points: [CGPoint], width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, wide: CGFloat = 0
        var pts: [CGPoint] = []
        for s in subs {
            let z = s.sizeThatFits(.unspecified)
            if x > 0, x + z.width > w { x = 0; y += line + spacing; line = 0 }
            pts.append(CGPoint(x: x, y: y)); x += z.width + spacing; line = max(line, z.height); wide = max(wide, x - spacing)
        }
        return (pts, wide, y + line)
    }
}

struct Chip: View {
    let text: String
    var icon: String?
    var color: Color = .ink2
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(color) }
                Text(text).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(on ? Color.ink : Color.ink2)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Capsule().fill(on ? color.opacity(0.2) : Color.card)).overlay(Capsule().strokeBorder(on ? color.opacity(0.8) : Color.line))
            .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}

func plural(_ n: Int, _ one: String, _ many: String) -> String {
    let r = n % 100
    return n == 1 ? "1 \(one)" : (n == 0 || (1...19).contains(r)) ? "\(n) \(many)" : "\(n) de \(many)"
}

/// Focus din tastatură pentru grupurile de butoane: săgeți, cifre și ștergere.
struct KeyFocus: ViewModifier {
    enum Key { case step(Int), digit(Int), clear }
    let act: (Key) -> Void
    @FocusState private var on: Bool
    init(_ act: @escaping (Key) -> Void) { self.act = act }
    func body(content: Content) -> some View {
        content.padding(4)
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.gold.opacity(on ? 0.9 : 0), lineWidth: 2))
            .focusable(interactions: .edit).focused($on).focusEffectDisabled()
            .onKeyPress(.leftArrow) { act(.step(-1)); return .handled }.onKeyPress(.rightArrow) { act(.step(1)); return .handled }
            .onKeyPress(.delete) { act(.clear); return .handled }
            .onKeyPress(characters: .decimalDigits) { p in if let n = Int(p.characters) { act(.digit(n)) }; return .handled }
            .padding(-4)
    }
}

struct StatusPicker: View {
    let kind: MediaKind
    let value: Status
    let set: (Status) -> Void
    var body: some View {
        Flow { ForEach(kind.statuses) { s in Chip(text: s.rawValue, icon: s.icon, color: s.color, on: value == s) { set(s) } } }
            .modifier(KeyFocus { k in
                let all = kind.statuses, i = all.firstIndex(of: value) ?? 0
                if case .step(let d) = k { set(all[(i + d + all.count) % all.count]) }
                if case .digit(let n) = k, n > 0, n <= all.count { set(all[n - 1]) }
            })
    }
}

struct NumberField: View {
    let label: String
    @Binding var value: Int?
    var body: some View {
        HStack(spacing: 7) {
            Text(label).foregroundStyle(Color.ink2)
            TextField("–", value: $value, format: .number.grouping(.never)).fieldStyle().frame(width: 66).accessibilityLabel(label)
        }.font(.system(size: 13)).fixedSize()
    }
}

struct Field<C: View>: View {
    let title: String
    let content: C
    init(_ t: String, @ViewBuilder _ c: () -> C) { title = t; content = c() }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) { Text(title).font(.system(size: 12.5, weight: .bold)).foregroundStyle(Color.ink2); content }
    }
}

struct TextArea: View {
    @Binding var text: String
    let hint: String
    var height: CGFloat = 90
    var body: some View {
        TextEditor(text: $text).font(.system(size: 13.5)).lineSpacing(3).scrollContentBackground(.hidden).padding(10).frame(height: height)
            .background(alignment: .topLeading) { if text.isEmpty { Text(hint).font(.system(size: 13.5)).foregroundStyle(Color.ink3).padding(.horizontal, 15).padding(.vertical, 10) } }
            .cardStyle(12)
            .onKeyPress(keys: [.tab]) { p in
                // Tab trece la câmpul următor, nu scrie un spațiu lung.
                if p.modifiers.contains(.shift) { NSApp.keyWindow?.selectPreviousKeyView(nil) } else { NSApp.keyWindow?.selectNextKeyView(nil) }
                return .handled
            }
    }
}

// MARK: scoruri

func votesText(_ n: Int) -> String {
    if n >= 1_000_000 { return "\(formatNumber((Double(n) / 100_000).rounded() / 10)) mil. voturi" }
    if n >= 10_000 { return plural(Int((Double(n) / 1000).rounded()), "mie", "mii") + " de voturi" }
    return plural(n, "vot", "voturi")
}
func notesHint(_ k: MediaKind) -> String {
    switch k { case .movie, .series, .anime: "Linkuri, detalii, cu cine ai văzut…"; case .game: "Linkuri, detalii, cu cine ai jucat…"; case .manga, .book: "Linkuri, detalii, ediția citită…" }
}
func runtimeText(_ i: MediaItem) -> String? { i.runtime.map { runtimeText($0) + (i.kind == .series || i.kind == .anime ? " pe episod" : "") } }
func scoreText(_ d: Double) -> String { String(format: "%.1f", d).replacingOccurrences(of: ".", with: ",") }
func runtimeText(_ m: Int) -> String { m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min" }

/// Scorul public, discret, cu numele sursei așa cum vine.
struct PublicScoreLabel: View {
    let item: MediaItem
    var body: some View {
        if let s = item.publicScore, let src = item.publicScoreSource {
            ViewThatFits(in: .horizontal) {
                // Numele apare doar la IMDb; celelalte sunt lungi și ar încăpea pe unele carduri și pe altele nu.
                if src == "IMDb" { Text("\(src) \(scoreText(s))").fixedSize() }
                Label(scoreText(s), systemImage: "person.2.fill").labelStyle(.titleAndIcon).fixedSize()
            }
            .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Color.ink3).lineLimit(1)
            .help("Scor public \(src): \(scoreText(s)) din 10").accessibilityLabel("Scor \(src) \(scoreText(s)) din 10")
        }
    }
}

/// Nota ta și scorul public, una lângă alta. A ta este aurie; cea publică, neutră.
struct ScorePair: View {
    var mine: Double?
    var showMine = true
    let score: Double?
    let source: String?
    let votes: Int?
    var body: some View {
        HStack(spacing: 12) {
            if showMine { tile("Nota mea", mine.map(formatNumber) ?? "–", nil, "star.fill", .gold, mine != nil) }
            if let score, let source { tile(source, scoreText(score), votes.map(votesText), "person.2.fill", .ink2, true) }
        }
    }
    private func tile(_ l: String, _ v: String, _ sub: String?, _ icon: String, _ c: Color, _ on: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17)).foregroundStyle(c)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(v).font(.display(25)).foregroundStyle(on ? Color.ink : Color.ink3)
                    if on { Text("/10").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink3) }
                }
                Text([l, sub].compactMap { $0 }.joined(separator: "  ·  ")).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.ink2).lineLimit(1)
            }
        }.padding(.horizontal, 15).padding(.vertical, 9).cardStyle(14).fixedSize().accessibilityElement(children: .combine)
    }
}

/// Imaginea lată de sus: fundalul real sau posterul foarte estompat, topit în pagină.
struct Backdrop: View {
    var image: Image?
    var blurred: Image?
    let tint: Color
    var height: CGFloat = 430
    var body: some View {
        Color.clear.frame(maxWidth: .infinity).frame(height: height)
            .overlay { tint.opacity(blurred == nil ? 0.38 : 0.5) }
            .overlay {
                if let image { image.resizable().scaledToFill() }
                else if let blurred { blurred.resizable().scaledToFill().blur(radius: 60, opaque: true).opacity(0.65) }
            }
            .clipped()
            // Textul stă în stânga: acolo fundalul se topește mai tare.
            .overlay { if image != nil { LinearGradient(colors: [.bg.opacity(0.88), .bg.opacity(0.6), .bg.opacity(0)], startPoint: .leading, endPoint: .trailing) } }
            .overlay(LinearGradient(stops: [.init(color: .bg.opacity(0.08), location: 0), .init(color: .bg.opacity(0.35), location: 0.4), .init(color: .bg.opacity(0.88), location: 0.76), .init(color: .bg, location: 1)], startPoint: .top, endPoint: .bottom))
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}
