import SwiftUI
import MediaJournalCore

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    init(dark: UInt32, light: UInt32) {
        self.init(nsColor: NSColor(name: nil) { a in
            NSColor(Color(hex: a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light))
        })
    }
    static let bg = Color(dark: 0x0B0C10, light: 0xF6F4EF)
    static let side = Color(dark: 0x101218, light: 0xEDEAE3)
    static let card = Color(dark: 0x171A22, light: 0xFFFFFF)
    static let cardHover = Color(dark: 0x20242E, light: 0xF1EEE8)
    static let selected = Color(dark: 0x262B37, light: 0xDCD6C9)
    static let line = Color(dark: 0x282D39, light: 0xDEDAD1)
    static let ink = Color(dark: 0xF4F2EC, light: 0x17181C)
    static let ink2 = Color(dark: 0xA6ACBA, light: 0x575C68)
    static let ink3 = Color(dark: 0x7E8595, light: 0x747987)
    static let gold = Color(dark: 0xF6BD4A, light: 0x95600A)
    static let bar = Color(dark: 0x3987E5, light: 0x2A78D6)
}

extension MediaKind { var color: Color { Color(hex: hex) } }

extension Status {
    var color: Color {
        switch self {
        case .ongoing: Color(dark: 0x38BDF8, light: 0x0369A1); case .finished: Color(dark: 0x4ADE80, light: 0x15803D)
        case .planned: Color(dark: 0xC4B5FD, light: 0x6D28D9); case .onHold: Color(dark: 0xFBBF24, light: 0xA16207)
        case .dropped: Color(dark: 0xFB7185, light: 0xBE123C); case .cantEnd: Color(dark: 0x2DD4BF, light: 0x0F766E)
        }
    }
}

extension Font {
    static func display(_ s: CGFloat) -> Font { .system(size: s, weight: .bold, design: .serif) }
}

enum AppTheme: String, CaseIterable, Identifiable {
    case dark, light, system
    var id: String { rawValue }
    var label: String { switch self { case .dark: "Întunecată"; case .light: "Deschisă"; case .system: "Ca sistemul" } }
    var appearance: NSAppearance? {
        switch self { case .dark: NSAppearance(named: .darkAqua); case .light: NSAppearance(named: .aqua); case .system: nil }
    }
}

struct PillButton: ButtonStyle {
    var prominent = false
    var tint: Color = .ink
    @State private var hover = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(prominent ? Color.bg : Color.ink)
            .background(Capsule().fill(prominent ? tint : (hover ? Color.cardHover : Color.card)))
            .overlay(Capsule().strokeBorder(prominent ? .clear : Color.line))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .contentShape(Capsule())
            .onHover { hover = $0 }
    }
}

struct IconButton: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(hover ? Color.ink : Color.ink2)
            .frame(width: 30, height: 30)
            .background(RoundedRectangle(cornerRadius: 8).fill(hover ? Color.cardHover : .clear))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
            .onHover { hover = $0 }
    }
}

extension View {
    func cardStyle(_ r: CGFloat = 16) -> some View {
        background(RoundedRectangle(cornerRadius: r, style: .continuous).fill(Color.card))
            .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(Color.line.opacity(0.7)))
    }
    func fieldStyle() -> some View {
        textFieldStyle(.plain).font(.system(size: 13)).padding(.horizontal, 11).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 9).fill(Color.card))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.line))
    }
}
