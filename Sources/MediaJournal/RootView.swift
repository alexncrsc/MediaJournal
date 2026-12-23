import SwiftUI
import MediaJournalCore

struct RootView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { g in
            // Pe ferestre înguste chatul stă peste conținut, ca să nu-l strivească.
            let floating = g.size.width < 1300
            ZStack(alignment: .trailing) {
                HStack(spacing: 0) {
                    Sidebar().frame(width: 218)
                    main
                    if model.chatOpen && !floating { chat }
                }
                if model.chatOpen && floating { chat.compositingGroup().shadow(color: .black.opacity(0.4), radius: 30, x: -8) }
            }.frame(width: g.size.width, height: g.size.height)
        }
        .background(Color.bg).foregroundStyle(Color.ink).tint(.gold)
        .transaction { if still { $0.animation = nil } } // Reduce Motion, pentru toată fereastra
        .ignoresSafeArea()
        .sheet(isPresented: $model.adding, onDismiss: { model.addDraft = nil }) { AddView(kind: model.addDraft?.kind ?? defaultKind, rec: model.addDraft).environmentObject(model) }
        .sheet(isPresented: $model.restoring) { RestoreView().environmentObject(model) }
        .alert("Problemă la salvare", isPresented: .init(get: { model.saveError != nil }, set: { if !$0 { model.saveError = nil } })) {
            Button("Bine") {}
        } message: { Text(model.saveError ?? "") }
    }

    private var chat: some View { ChatView().frame(width: 390).transition(still ? .opacity : .move(edge: .trailing)) }

    private var main: some View {
            ZStack {
                Color.bg
                content.id(model.section)
                if let i = model.item(model.openID) {
                    DetailView(item: i).id(i.id)
                        .transition(still ? .opacity : .opacity.combined(with: .scale(scale: 0.985)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
            .overlay(alignment: .bottom) { toast }
    }

    private var defaultKind: MediaKind { if case .kind(let k) = model.section { k } else { model.addKind } }

    @ViewBuilder private var content: some View {
        if let e = model.loadError { BrokenView(message: e) } else {
            switch model.section {
            case .home: HomeView()
            case .bucket: BucketView()
            case .recap: RecapView()
            case .all: LibraryView(kind: nil)
            case .review: ReviewView()
            case .kind(let k): LibraryView(kind: k)
            }
        }
    }

    @ViewBuilder private var toast: some View {
        if let t = model.toast {
            HStack(spacing: 14) {
                Text(t.text).font(.system(size: 13, weight: .medium)).lineLimit(1)
                if let u = t.undo { Button("Anulează") { u(); model.toast = nil }.buttonStyle(.plain).font(.system(size: 13, weight: .bold)).foregroundStyle(Color.gold) }
            }
            .padding(.horizontal, 18).padding(.vertical, 11).background(Capsule().fill(Color.cardHover)).overlay(Capsule().strokeBorder(Color.line))
            .shadow(color: .black.opacity(0.3), radius: 16, y: 6).padding(.bottom, 22)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

struct Sidebar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Media").font(.display(25))
                Text("Journal").font(.system(size: 25, weight: .regular, design: .serif).italic()).foregroundStyle(Color.gold)
            }.padding(.leading, 10).padding(.top, 46).padding(.bottom, 14)

            Menu {
                ForEach(model.library.years(including: AppModel.thisYear), id: \.self) { y in Button(String(y)) { model.year = y } }
                Divider()
                Button("Toți anii") { model.year = nil }
            } label: {
                HStack {
                    Image(systemName: "calendar").foregroundStyle(Color.gold)
                    Text(model.year.map(String.init) ?? "Toți anii").font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Color.ink3)
                }.padding(.horizontal, 11).padding(.vertical, 9).cardStyle(10).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).padding(.bottom, 12).accessibilityLabel("Anul afișat")

            row(.home, "Acasă", "house.fill")
            row(.bucket, "Bucket list", "bookmark.fill", count: model.library.bucketList.count, color: .gold)
            row(.recap, "Retrospectivă", "chart.bar.fill")
            row(.all, "Toată biblioteca", "square.grid.2x2.fill", count: model.library.items(in: model.year).count)
            Text("CATEGORII").font(.system(size: 10.5, weight: .bold)).tracking(1.1).foregroundStyle(Color.ink3).padding(.leading, 11).padding(.top, 16).padding(.bottom, 5)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(MediaKind.allCases) { k in
                        row(.kind(k), k.label, k.icon, count: model.library.items(in: model.year, kind: k).count, color: k.color)
                    }
                }
            }
            Spacer(minLength: 8)
            if !model.missingPosters.isEmpty || !model.proposals.isEmpty {
                row(.review, "De verificat", "wand.and.stars", count: max(model.proposals.count, model.missingPosters.count), color: .gold)
            }
            Button { model.adding = true } label: {
                Label("Adaugă", systemImage: "plus").frame(maxWidth: .infinity)
            }.buttonStyle(PillButton(prominent: true)).padding(.top, 8).help("Adaugă un titlu (⌘N)")
            Button { withAnimation(.smooth(duration: 0.25)) { model.chatOpen.toggle() } } label: {
                Label("Chat cu Claude", systemImage: "bubble.left.and.text.bubble.right.fill").frame(maxWidth: .infinity)
            }.buttonStyle(PillButton()).padding(.top, 5).help("Chat cu recomandări (⌘J)")
        }
        .padding(.horizontal, 12).padding(.bottom, 14)
        .frame(maxHeight: .infinity).background(Color.side)
        .overlay(alignment: .trailing) { Rectangle().fill(Color.line.opacity(0.6)).frame(width: 1) }
    }

    private func row(_ s: Section, _ title: String, _ icon: String, count: Int? = nil, color: Color = .ink2) -> some View {
        SidebarRow(title: title, icon: icon, count: count, color: color, selected: model.section == s) {
            model.section = s; model.openID = nil
        }
    }
}

struct SidebarRow: View {
    let title: String, icon: String
    let count: Int?
    let color: Color
    let selected: Bool
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 12.5)).foregroundStyle(color).frame(width: 20)
                Text(title).font(.system(size: 13, weight: selected ? .semibold : .medium)).foregroundStyle(selected ? Color.ink : Color.ink2)
                Spacer()
                if let count, count > 0 { Text("\(count)").font(.system(size: 11.5, weight: .medium)).monospacedDigit().foregroundStyle(Color.ink3) }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9).fill(selected ? Color.selected : hover ? Color.selected.opacity(0.45) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct BrokenView: View {
    let message: String
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "externaldrive.badge.exclamationmark").font(.system(size: 42)).foregroundStyle(Color.gold)
            Text("Nu pot deschide jurnalul").font(.display(26))
            Text(message).multilineTextAlignment(.center).foregroundStyle(Color.ink2).frame(maxWidth: 480)
            HStack {
                Button("Restaurează un backup…") { model.restoring = true }.buttonStyle(PillButton(prominent: true))
                Button("Arată fișierul") { NSWorkspace.shared.activateFileViewerSelecting([model.store.file]) }.buttonStyle(PillButton())
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct RestoreView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let list = model.store.backups()
        VStack(alignment: .leading, spacing: 12) {
            Text("Restaurează un backup").font(.display(22))
            Text("Biblioteca de acum este pusă deoparte, nu se pierde.").foregroundStyle(Color.ink2)
            if list.isEmpty { Text("Încă nu există backupuri. Primul se face automat.").foregroundStyle(Color.ink3).frame(maxHeight: .infinity) }
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(list, id: \.self) { u in
                        HStack {
                            let n = u.deletingPathExtension().lastPathComponent
                            if n.hasPrefix("inainte") {
                                Text(Date(timeIntervalSince1970: Double(n.split(separator: "-").dropLast().last ?? "") ?? 0).formatted(date: .numeric, time: .shortened)).monospacedDigit()
                                Text("înainte de o restaurare").foregroundStyle(Color.ink3)
                            } else {
                                Text(n.replacingOccurrences(of: "library-", with: "")).monospacedDigit()
                                Text(u.deletingLastPathComponent().lastPathComponent).foregroundStyle(Color.ink3)
                            }
                            Spacer()
                            Button("Restaurează") { model.restore(u); dismiss() }
                        }.padding(10).cardStyle(10)
                    }
                }
            }
            HStack { Spacer(); Button("Închide") { dismiss() }.keyboardShortcut(.cancelAction) }
        }.padding(22).frame(width: 460, height: 420).background(Color.bg).foregroundStyle(Color.ink)
    }
}
