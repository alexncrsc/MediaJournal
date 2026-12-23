import SwiftUI
import MediaJournalCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onQuit: (() -> Bool)?
    func applicationDidFinishLaunching(_ n: Notification) {
        // Un formular deschis nu trebuie să blocheze ⌘Q.
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { n in
            (n.object as? NSWindow)?.preventsApplicationTerminationWhenModal = false
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
    /// Salvează la ieșire; `false` dacă ceva nu s-a putut scrie.
    func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
        while onQuit?() == false {
            let a = NSAlert()
            a.messageText = "Ultimele modificări nu sunt salvate"
            a.informativeText = "Jurnalul nu se poate scrie pe disc. Verifică spațiul liber și încearcă din nou."
            for t in ["Încearcă din nou", "Rămân în aplicație", "Ieși fără salvare"] { a.addButton(withTitle: t) }
            switch a.runModal() {
            case .alertFirstButtonReturn: continue
            case .alertSecondButtonReturn: return .terminateCancel
            default: return .terminateNow
            }
        }
        return .terminateNow
    }
}

@main
struct MediaJournalApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("Media Journal", id: "main") {
            RootView()
                .environmentObject(model).environmentObject(model.chat)
                .frame(minWidth: 980, minHeight: 640)
                .onAppear {
                    model.applyTheme()
                    delegate.onQuit = { model.flush(); model.chat.stop(); model.chat.save(); return !model.unsaved }
                    #if DEBUG
                    DebugOpen.apply(model); DebugShot.schedule()
                    #endif
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Adaugă un titlu…") { model.addDraft = nil; model.adding = true }.keyboardShortcut("n")
            }
            CommandGroup(after: .newItem) {
                Divider()
                Button("Exportă în CSV (Excel)…") { model.export(csv: true) }
                Button("Exportă în JSON…") { model.export(csv: false) }
                Button("Restaurează un backup…") { model.restoring = true }
            }
            CommandGroup(after: .textEditing) {
                Button("Caută în jurnal") {
                    if model.section == .home || model.section == .recap || model.section == .bucket || model.section == .review { model.section = .all }
                    model.openID = nil; model.focusSearch += 1
                }.keyboardShortcut("f")
            }
            CommandGroup(before: .sidebar) {
                Button("Acasă") { model.section = .home; model.openID = nil }.keyboardShortcut("1")
                Button("Bucket list") { model.section = .bucket; model.openID = nil }.keyboardShortcut("b")
                Button("Biblioteca") { model.section = .all; model.openID = nil }.keyboardShortcut("2")
                Button("Retrospectiva") { model.section = .recap; model.openID = nil }.keyboardShortcut("3")
                Button(model.chatOpen ? "Ascunde chatul" : "Arată chatul") { withAnimation(.smooth(duration: 0.25)) { model.chatOpen.toggle() } }.keyboardShortcut("j")
                Picker("Temă", selection: $model.theme) { ForEach(AppTheme.allCases) { Text($0.label).tag($0) } }
                Divider()
            }
        }
    }
}

#if DEBUG
/// Deschide direct un ecran, pentru verificări: MEDIAJOURNAL_OPEN=recap,chat sau detail:Titlu.
@MainActor enum DebugOpen {
    /// Capturi cu pagina derulată până jos.
    private static let flags = (ProcessInfo.processInfo.environment["MEDIAJOURNAL_OPEN"] ?? "").split(separator: ",")
    static let anchor: UnitPoint = flags.contains("bottom") ? .bottom : flags.contains("mid") ? .init(x: 0.5, y: 0.42) : .top
    static let save = flags.contains("save")
    static let dice = flags.contains("dice")
    static var add: (stage: String, text: String)?
    static func apply(_ m: AppModel) {
        guard let v = ProcessInfo.processInfo.environment["MEDIAJOURNAL_OPEN"] else { return }
        for p in v.split(separator: ",").map(String.init) {
            switch p {
            case "home": m.section = .home
            case "all": m.section = .all
            case "bucket": m.section = .bucket
            case "recap": m.section = .recap
            case "review": m.section = .review
            case "startreview": m.section = .review; m.startReview()
            case "accept": m.accept(m.proposals)
            case "chat": m.chatOpen = true
            case "add": m.adding = true
            case "allyears": m.year = nil
            case "dark": m.theme = .dark
            case "light": m.theme = .light
            case "list": UserDefaults.standard.set(true, forKey: "asList")
            case "grid": UserDefaults.standard.set(false, forKey: "asList")
            default:
                if p.hasPrefix("draft:") {
                    let d = p.dropFirst(6).split(separator: "|").map(String.init)
                    if d.count == 3, let k = MediaKind(rawValue: d[1]) {
                        m.addDraft = Recommendation(title: d[0], kind: k, year: Int(d[2]), why: "")
                        m.adding = true
                    }
                }
                else if p.hasPrefix("detail:") { m.openID = m.library.items.first { $0.title == p.dropFirst(7) }?.id }
                else if p.hasPrefix("size:") {
                    let d = p.dropFirst(5).split(separator: "x").compactMap { Double($0) }
                    if d.count == 2 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.windows.first { $0.isVisible }?.setContentSize(NSSize(width: d[0], height: d[1])) } }
                }
                else if p.hasPrefix("add"), let c = p.firstIndex(of: ":") { add = (String(p[..<c]), String(p[p.index(after: c)...])); m.adding = true }
                else if p.hasPrefix("ask:") { m.chatOpen = true; m.chat.send(String(p.dropFirst(4))) }
                else if let k = MediaKind(rawValue: p) { m.section = .kind(k) }
            }
        }
    }
}

/// MEDIAJOURNAL_SHOT=cale.png,secunde salvează fereastra într-un PNG și închide aplicația. Nu cere permisiuni.
@MainActor enum DebugShot {
    static func schedule() {
        guard let v = ProcessInfo.processInfo.environment["MEDIAJOURNAL_SHOT"]?.split(separator: ","), v.count == 2, let s = Double(v[1]) else { return }
        Task {
            try? await Task.sleep(for: .seconds(s))
            for (n, w) in NSApp.windows.filter({ $0.isVisible && $0.frame.width > 300 }).enumerated() {
                guard let cg = image(of: w) else { continue }
                try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: n == 0 ? String(v[0]) : v[0].replacingOccurrences(of: ".png", with: "-\(n).png")))
            }
            NSApp.terminate(nil)
            try? await Task.sleep(for: .seconds(2)); exit(0)
        }
    }

    /// Imaginea compusă de WindowServer (cu blur și măști). O aplicație își poate captura propriile ferestre fără permisiuni.
    private static func image(of w: NSWindow) -> CGImage? {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(f, to: Fn.self)(.null, 1 << 3, UInt32(w.windowNumber), 1)?.takeRetainedValue()
    }
}
#endif

extension View {
    /// Capturile de verificare pot porni cu pagina derulată; în aplicația finală nu face nimic.
    @ViewBuilder func debugAnchor() -> some View {
        #if DEBUG
        defaultScrollAnchor(DebugOpen.anchor)
        #else
        self
        #endif
    }
}
