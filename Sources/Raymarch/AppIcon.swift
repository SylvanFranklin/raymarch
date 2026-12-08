import CoreGraphics
import Foundation
import ImageIO
import RaymarchCore
import UniformTypeIdentifiers

/// Draws the app icon from `Config.Icon`: the picture of its style on the icon's body (the plate inside
/// Apple's 1024 grid margin).
enum AppIcon {
    static func image(_ icon: Config.Icon, pixels: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let s = CGFloat(pixels)
        // macOS icons sit on an 824pt plate inside the 1024 canvas.
        let inset = s * 100 / 1024
        let body = CGRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
        if let art = art(icon.style) {
            ctx.interpolationQuality = .high
            ctx.draw(art, in: body)
        }
        return ctx.makeImage()!
    }

    /// The picture of a style.
    private static func art(_ style: Config.Icon.Style) -> CGImage? {
        guard let text = IconArt.png[style.rawValue], let data = Data(base64Encoded: text),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw ConfigError("cannot write \(url.path)")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw ConfigError("cannot write \(url.path)") }
    }

    /// Writes an .iconset directory for iconutil.
    static func writeIconset(_ icon: Config.Icon, to dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            try writePNG(image(icon, pixels: size), to: dir.appendingPathComponent("icon_\(size)x\(size).png"))
            try writePNG(image(icon, pixels: size * 2), to: dir.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
        }
    }

    /// Every style side by side.
    static func sheet(_ icon: Config.Icon, pixels: Int = 256) -> CGImage {
        let styles = Config.Icon.Style.allCases
        let ctx = CGContext(data: nil, width: pixels * styles.count, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for (i, style) in styles.enumerated() {
            var v = icon
            v.style = style
            ctx.draw(image(v, pixels: pixels), in: CGRect(x: i * pixels, y: 0, width: pixels, height: pixels))
        }
        return ctx.makeImage()!
    }
}
