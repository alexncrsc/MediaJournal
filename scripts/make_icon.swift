// Desenează iconița: trei postere în evantai și o stea. Utilizare: swift scripts/make_icon.swift <dosar.iconset>
import AppKit

let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
func rgb(_ h: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1) }

func render(_ px: Int) -> Data? {
    let s = CGFloat(px)
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                     isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = g
    let r = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    let base = NSBezierPath(roundedRect: r, xRadius: s * 0.18, yRadius: s * 0.18)
    base.addClip()
    NSGradient(starting: rgb(0x2A2338), ending: rgb(0x0B0C10))!.draw(in: r, angle: -70)
    let w = s * 0.31, h = w * 1.5
    for (color, angle, dx) in [(rgb(0x0891B2), 15.0, -0.135), (rgb(0x7C3AED), -15.0, 0.135), (rgb(0xE11D48), 0.0, 0.0)] {
        g.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: s * (0.5 + dx), yBy: s * 0.5 - abs(dx) * s * 0.16)
        t.rotate(byDegrees: angle)
        if angle == 0 { t.scale(by: 1.12) } // cartea din față acoperă colțurile celor din spate
        t.concat()
        let shadow = NSShadow(); shadow.shadowColor = .black.withAlphaComponent(0.5); shadow.shadowBlurRadius = s * 0.03; shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01); shadow.set()
        let c = NSRect(x: -w / 2, y: -h / 2, width: w, height: h)
        let p = NSBezierPath(roundedRect: c, xRadius: s * 0.03, yRadius: s * 0.03)
        color.setFill(); p.fill()
        NSShadow().set()
        NSGradient(starting: color.blended(withFraction: 0.18, of: .white)!, ending: color.blended(withFraction: 0.45, of: .black)!)!.draw(in: p, angle: -65)
        g.restoreGraphicsState()
    }
    let star = NSBezierPath()
    for i in 0..<10 {
        let a = CGFloat.pi / 2 + CGFloat(i) * .pi / 5, q = s * (i % 2 == 0 ? 0.105 : 0.046)
        let pt = NSPoint(x: s * 0.5 + cos(a) * q, y: s * 0.495 + sin(a) * q)
        i == 0 ? star.move(to: pt) : star.line(to: pt)
    }
    star.close(); star.lineJoinStyle = .round; star.lineWidth = s * 0.016
    rgb(0xF6BD4A).set(); star.fill(); star.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}
for (n, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try render(px)!.write(to: URL(fileURLWithPath: "\(out)/icon_\(n).png"))
}
