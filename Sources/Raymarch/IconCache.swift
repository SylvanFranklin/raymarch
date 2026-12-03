import AppKit

/// App icons rendered once at row size and kept in memory and on disk
/// (~/Library/Caches/raymarch/icons), so opening the launcher never waits on
/// NSWorkspace to load and scale full-size icons.
final class IconCache: @unchecked Sendable {
    static let shared = IconCache()

    private let lock = NSLock()
    private var memory: [String: NSImage] = [:]
    private let dir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("raymarch/icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// The icon for a file at `points` size, rendered for `scale`. Safe to call from any thread.
    func icon(for path: String, points: CGFloat, scale: CGFloat) -> NSImage {
        let px = Int((points * scale).rounded())
        let key = "\(path)#\(px)"
        lock.lock()
        if let hit = memory[key] { lock.unlock(); return hit }
        lock.unlock()

        let file = diskURL(path: path, px: px)
        let image: NSImage
        if let data = try? Data(contentsOf: file), let rep = NSBitmapImageRep(data: data) {
            image = Self.wrap(rep, points: points)
        } else if let rep = Self.render(path: path, px: px) {
            try? rep.representation(using: .png, properties: [:])?.write(to: file)
            image = Self.wrap(rep, points: points)
        } else {
            image = NSWorkspace.shared.icon(forFile: path)
        }
        lock.lock()
        memory[key] = image
        lock.unlock()
        return image
    }

    /// Warms the cache for many files concurrently; call off the main thread.
    func preload(_ paths: [String], points: CGFloat, scale: CGFloat) {
        DispatchQueue.concurrentPerform(iterations: paths.count) { i in
            _ = icon(for: paths[i], points: points, scale: scale)
        }
    }

    /// Keyed by path, bundle modification time and pixel size, so updated apps get fresh icons.
    private func diskURL(path: String, px: Int) -> URL {
        let mtime = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? 0
        let name = path.replacingOccurrences(of: "/", with: "_")
        return dir.appendingPathComponent("\(name)-\(Int(mtime))-\(px).png")
    }

    private static func render(path: String, px: Int) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        let source = NSWorkspace.shared.icon(forFile: path)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        source.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func wrap(_ rep: NSBitmapImageRep, points: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: points, height: points))
        image.addRepresentation(rep)
        return image
    }
}
