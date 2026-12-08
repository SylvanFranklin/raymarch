import CoreGraphics
import RaymarchCore

/// An app's icon in one color, for an app that sketchybar-app-font has no figure for. Most icons are a
/// figure on a tile of one brightness: where a brightness covers much of the icon it is taken for the
/// tile, and a point gets as much of the color as it differs from it, so the figure shows and the tile
/// does not. An icon of nearly one brightness is drawn whole. Any other gets the color by brightness,
/// stretched over the range it has, its dark parts instead when it is light on the whole.
enum InkIcon {
    static func image(_ icon: CGImage, color: RGBA, space: CGColorSpace) -> CGImage? {
        let w = icon.width, h = icon.height, n = w * h
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: space, bitmapInfo: IconCache.bitmapInfo), let data = ctx.data else { return nil }
        ctx.draw(icon, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = data.bindMemory(to: UInt8.self, capacity: n * 4) // premultiplied B G R A
        var brightness = [Double](repeating: 0, count: n)
        var low = 1.0, high = 0.0, sum = 0.0, weight = 0.0
        for i in 0..<n {
            let a = Double(p[i * 4 + 3]) / 255
            guard a > 0.05 else { continue }
            let l = min(1, (0.114 * Double(p[i * 4]) + 0.587 * Double(p[i * 4 + 1]) + 0.299 * Double(p[i * 4 + 2])) / 255 / a)
            brightness[i] = l
            low = min(low, l); high = max(high, l)
            sum += l * a; weight += a
        }
        guard weight > 0 else { return icon }
        // The brightness most of the icon has, in 16 steps, and how much of the icon has it.
        var steps = [Double](repeating: 0, count: 16)
        for i in 0..<n where p[i * 4 + 3] > 12 { steps[min(15, Int(brightness[i] * 16))] += Double(p[i * 4 + 3]) / 255 }
        let most = steps.indices.max { steps[$0] < steps[$1] }!
        let share = steps[most] / weight, tile = (Double(most) + 0.5) / 16
        let flat = high - low < 0.05 || share > 0.85
        let light = sum / weight > (low + high) / 2
        let reach = max(high - tile, tile - low)
        for i in 0..<n {
            let a = Double(p[i * 4 + 3]) / 255
            var t: Double
            if flat { t = 1 }
            else if share > 0.4 { t = min(1, abs(brightness[i] - tile) / reach) }
            else { t = (brightness[i] - low) / (high - low); if light { t = 1 - t } }
            t = t * t * (3 - 2 * t) // toward all or nothing, so a mid-tone tile does not leave a haze
            let out = a * t * color.a
            p[i * 4] = UInt8((color.b * out * 255).rounded())
            p[i * 4 + 1] = UInt8((color.g * out * 255).rounded())
            p[i * 4 + 2] = UInt8((color.r * out * 255).rounded())
            p[i * 4 + 3] = UInt8((out * 255).rounded())
        }
        return ctx.makeImage()
    }
}
