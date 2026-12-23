import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import MediaJournalCore

/// Miniaturi de pe disc, ținute în memorie cât e nevoie.
final class PosterCache: @unchecked Sendable {
    static let shared = PosterCache()
    private let images = NSCache<NSString, NSImage>()
    private let tints = NSCache<NSString, NSColor>()
    init() { images.countLimit = 400 }

    func cached(_ url: URL, _ size: Int) -> NSImage? { images.object(forKey: "\(size)|\(url.path)" as NSString) }

    func load(_ url: URL, _ size: Int) async -> NSImage? {
        if let i = cached(url, size) { return i }
        return await Task.detached(priority: .userInitiated) { [self] in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = Self.thumb(src, size) else { return nil }
            let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            images.setObject(img, forKey: "\(size)|\(url.path)" as NSString)
            return img
        }.value
    }

    static func thumb(_ src: CGImageSource, _ size: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                     kCGImageSourceThumbnailMaxPixelSize: size, kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    /// Culoarea predominantă a posterului, făcută puțin mai vie.
    func tint(_ url: URL) async -> Color? {
        if let c = tints.object(forKey: url.path as NSString) { return Color(nsColor: c) }
        return await Task.detached { [self] in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = Self.thumb(src, 24) else { return nil }
            var px = [UInt8](repeating: 0, count: 24 * 24 * 4)
            guard let ctx = CGContext(data: &px, width: 24, height: 24, bitsPerComponent: 8, bytesPerRow: 96, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 24, height: 24))
            var r = 0.0, g = 0.0, b = 0.0, w = 0.0
            for i in stride(from: 0, to: px.count, by: 4) {
                let (x, y, z) = (Double(px[i]) / 255, Double(px[i + 1]) / 255, Double(px[i + 2]) / 255)
                let sat = max(x, y, z) - min(x, y, z), k = 0.05 + sat
                r += x * k; g += y * k; b += z * k; w += k
            }
            let c = NSColor(srgbRed: r / w, green: g / w, blue: b / w, alpha: 1)
            let out = NSColor(hue: c.hueComponent, saturation: min(c.saturationComponent * 1.3, 0.8), brightness: min(max(c.brightnessComponent, 0.35), 0.6), alpha: 1)
            tints.setObject(out, forKey: url.path as NSString)
            return Color(nsColor: out)
        }.value
    }
}

enum PosterFiles {
    /// Descarcă prima variantă care chiar este o imagine și o salvează micșorată.
    static func download(_ candidates: [String], into dir: URL, pixels: Int = 1000) async -> (file: String, url: String)? {
        for c in candidates {
            guard let u = URL(string: c), u.scheme == "https" else { continue }
            var req = URLRequest(url: u, timeoutInterval: 20)
            req.setValue("MediaJournal/1.0 (personal macOS app)", forHTTPHeaderField: "User-Agent")
            for attempt in 0..<3 {
                guard let (d, r) = try? await URLSession.shared.data(for: req) else { break }
                let code = (r as? HTTPURLResponse)?.statusCode ?? 0
                if code == 429, attempt < 2 { try? await Task.sleep(for: .seconds(2 * (attempt + 1))); continue }
                if code == 200, let f = store(d, into: dir, pixels: pixels) { return (f, c) }
                break
            }
        }
        return nil
    }
    static func store(_ data: Data, into dir: URL, pixels: Int = 1000) -> String? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int, w > 40, h > 40,
              let cg = PosterCache.thumb(src, min(max(w, h), pixels)) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = UUID().uuidString + ".jpg"
        guard let dst = CGImageDestinationCreateWithURL(dir.appending(path: name) as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dst, cg, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
        return CGImageDestinationFinalize(dst) ? name : nil
    }
}

/// Poster 2:3. Imaginile late sau pătrate stau întregi, pe un fundal din aceeași imagine.
struct PosterView: View {
    let item: MediaItem
    var width: CGFloat
    var radius: CGFloat = 12
    var pixels = 520
    @EnvironmentObject private var model: AppModel
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            if let image { PosterFill(image: Image(nsImage: image), ratio: image.size.width / max(image.size.height, 1)) }
            else { GeneratedCover(title: item.title, kind: item.kind, width: width) }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.09)))
        .task(id: item.posterFile) {
            guard let u = model.posterURL(item) else { image = nil; return }
            image = await PosterCache.shared.load(u, pixels)
        }
        .accessibilityHidden(true)
    }
}

struct PosterFill: View {
    let image: Image
    let ratio: CGFloat
    var body: some View {
        GeometryReader { g in
            ZStack {
                image.resizable().scaledToFill().frame(width: g.size.width, height: g.size.height)
                    .blur(radius: ratio > 0.82 ? 24 : 0).overlay(Color.black.opacity(ratio > 0.82 ? 0.35 : 0)).clipped()
                if ratio > 0.82 { image.resizable().scaledToFit().shadow(radius: 10) }
            }
        }
    }
}

/// Coperta de rezervă: titlul jos, iconița categoriei sus.
struct GeneratedCover: View {
    let title: String
    let kind: MediaKind
    let width: CGFloat
    var body: some View {
        LinearGradient(colors: [kind.color.mix(.white, 0.06), kind.color.mix(.black, 0.68)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(alignment: .topTrailing) {
                Image(systemName: kind.icon).font(.system(size: width * 0.62)).foregroundStyle(.white.opacity(0.13))
                    .rotationEffect(.degrees(-10)).fixedSize().offset(x: width * 0.14, y: width * 0.2)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: width * 0.055) {
                    Rectangle().fill(.white.opacity(0.85)).frame(width: width * 0.15, height: max(1.5, width * 0.014))
                    Text(title).font(.display(max(7, width * 0.112))).foregroundStyle(.white).lineLimit(5).minimumScaleFactor(0.55).multilineTextAlignment(.leading)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(width * 0.095)
            }
            .frame(width: width, height: width * 1.5).clipped()
    }
}

extension Color {
    func mix(_ other: NSColor, _ f: CGFloat) -> Color {
        Color(nsColor: NSColor(self).usingColorSpace(.sRGB)?.blended(withFraction: f, of: other.usingColorSpace(.sRGB)!) ?? NSColor(self))
    }
}
