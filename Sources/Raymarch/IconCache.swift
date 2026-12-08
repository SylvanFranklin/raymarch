import AppKit
import ImageIO
import os

/// App icons rendered once at row size and kept in memory and on disk
/// (~/Library/Caches/raymarch/icons), so opening the launcher never waits on
/// NSWorkspace to load and scale full-size icons.
///
/// In memory an icon is plain pixels in the layout and color space the rows draw in, so putting one
/// in a row is a copy: nothing is decoded, converted or scaled at draw time.
final class IconCache: @unchecked Sendable {
    static let shared = IconCache()

    private struct Key: Hashable {
        let path: String
        let px: Int
        /// Which color space the pixels are in; another display may have another.
        let space: Int
    }

    private let memory = OSAllocatedUnfairLock<[Key: CGImage]>(uncheckedState: [:])
    private let dir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("raymarch/icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// Writes the icon files, one at a time.
    private let writes = DispatchQueue(label: "raymarch.icons", qos: .utility)

    /// The pixel layout shared by the icons and the rows they are drawn into.
    static let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    /// The icon for a file at `points` size, rendered for `scale` in `space`. Safe to call from any thread.
    func icon(for path: String, points: CGFloat, scale: CGFloat, space: CGColorSpace) -> CGImage? {
        let px = Int((points * scale).rounded())
        let key = Key(path: path, px: px, space: Int(CFHash(space)))
        if let hit = memory.withLockUnchecked({ $0[key] }) { return hit }

        let file = diskURL(path: path, px: px)
        let whole = CGRect(x: 0, y: 0, width: px, height: px)
        var image: CGImage?
        if let source = CGImageSourceCreateWithURL(file as CFURL, nil),
           let stored = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            // Drawing it decodes the PNG and converts its colors now, on whichever thread asked.
            image = Self.bitmap(px: px, space: space) { $0.draw(stored, in: whole) }
        }
        if image == nil {
            let source = NSWorkspace.shared.icon(forFile: path)
            image = Self.bitmap(px: px, space: space) { ctx in
                let graphics = NSGraphicsContext(cgContext: ctx, flipped: false)
                graphics.imageInterpolation = .high
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = graphics
                source.draw(in: whole)
                NSGraphicsContext.restoreGraphicsState()
            }
            // The file is for later launches; the thread that asked (the main thread, for a file not
            // loaded ahead) does not wait for it.
            if let image {
                writes.async {
                    guard let out = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil) else { return }
                    CGImageDestinationAddImage(out, image, nil)
                    CGImageDestinationFinalize(out)
                }
            }
        }
        guard let image else { return nil }
        // Two threads may have made the same icon; everyone keeps the first so rows can compare by identity.
        return memory.withLockUnchecked { m in
            if let first = m[key] { return first }
            m[key] = image
            return image
        }
    }

    /// Warms the cache for many files concurrently; call off the main thread.
    func preload(_ paths: [String], points: CGFloat, scale: CGFloat, space: CGColorSpace) {
        DispatchQueue.concurrentPerform(iterations: paths.count) { i in
            _ = icon(for: paths[i], points: points, scale: scale, space: space)
        }
    }

    /// Keyed by path, bundle modification time and pixel size, so updated apps get fresh icons.
    private func diskURL(path: String, px: Int) -> URL {
        let mtime = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? 0
        let name = path.replacingOccurrences(of: "/", with: "_")
        return dir.appendingPathComponent("\(name)-\(Int(mtime))-\(px).png")
    }

    /// A square of pixels drawn by `draw`, in the rows' pixel layout.
    static func bitmap(px: Int, space: CGColorSpace, draw: (CGContext) -> Void) -> CGImage? {
        guard px > 0, let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: space, bitmapInfo: bitmapInfo) else { return nil }
        draw(ctx)
        return ctx.makeImage()
    }
}
