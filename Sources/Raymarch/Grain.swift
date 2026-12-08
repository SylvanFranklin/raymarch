import AppKit
import RaymarchCore

/// A background color with grain: uniform noise blended into it with soft light, so each point sits a
/// little above or below the color. The blend is done once, into a tile the layer repeats.
enum Grain {
    static func color(_ c: RGBA, strength: Double) -> CGColor {
        guard strength > 0 else { return NSColor(c).cgColor }
        let side = 128
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15 // a fixed seed: the same grain on every launch
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for i in 0..<side * side {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let noise = Double(state >> 40) / Double(1 << 24)
            for (j, base) in [c.r, c.g, c.b].enumerated() {
                let lit = base <= 0.25 ? ((16 * base - 12) * base + 4) * base : base.squareRoot()
                let soft = noise <= 0.5 ? base - (1 - 2 * noise) * base * (1 - base) : base + (2 * noise - 1) * (lit - base)
                let mixed = min(1, max(0, base + (soft - base) * strength))
                pixels[i * 4 + j] = UInt8((mixed * c.a * 255).rounded()) // premultiplied
            }
            pixels[i * 4 + 3] = UInt8((c.a * 255).rounded())
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return NSColor(c).cgColor }
        // One noise value per point, as a CSS background tile has, whatever the screen's scale.
        return NSColor(patternImage: NSImage(cgImage: image, size: NSSize(width: side, height: side))).cgColor
    }
}
