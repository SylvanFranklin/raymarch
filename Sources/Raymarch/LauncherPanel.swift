import AppKit
import RaymarchCore

private class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

private extension NSColor {
    convenience init(_ c: RGBA) { self.init(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a) }
}

private extension Modifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.control) { insert(.control) }
        if flags.contains(.shift) { insert(.shift) }
    }
}

/// Lines of text laid out once and kept, so a title scrolling back into view or a kind shown on every
/// row is never shaped twice. A style is a font and a color, registered up front.
private final class LineCache {
    struct Line {
        let line: CTLine
        let width: CGFloat
    }

    private struct Key: Hashable {
        let text: String
        let style: Int
        /// 0 for the whole line, otherwise the width it was cut to fit.
        let width: Int
    }

    private var attributes: [CFDictionary] = []
    private var lines: [Key: Line] = [:]

    func addStyle(font: NSFont, color: NSColor) -> Int {
        attributes.append([kCTFontAttributeName as String: font,
                           kCTForegroundColorAttributeName as String: color.cgColor] as CFDictionary)
        return attributes.count - 1
    }

    func line(_ text: String, style: Int) -> Line {
        let key = Key(text: text, style: style, width: 0)
        if let hit = lines[key] { return hit }
        let made = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes[style]))
        return store(Line(line: made, width: CGFloat(CTLineGetTypographicBounds(made, nil, nil, nil))), for: key)
    }

    /// The line, ending in an ellipsis if it is wider than `width`.
    func line(_ text: String, style: Int, fitting width: CGFloat) -> Line {
        let whole = line(text, style: style)
        guard whole.width > width else { return whole }
        let key = Key(text: text, style: style, width: max(1, Int(width)))
        if let hit = lines[key] { return hit }
        let ellipsis = line("…", style: style).line
        let cut = CTLineCreateTruncatedLine(whole.line, Double(max(0, width)), .end, ellipsis) ?? ellipsis
        return store(Line(line: cut, width: CGFloat(CTLineGetTypographicBounds(cut, nil, nil, nil))), for: key)
    }

    private func store(_ line: Line, for key: Key) -> Line {
        // Clipboard entries and definitions come and go; start over rather than grow without bound.
        if lines.count >= 4096 { lines.removeAll(keepingCapacity: true) }
        lines[key] = line
        return line
    }
}

/// Draws keys as small outlined caps, e.g. [⌥] [A], measuring each key once. Coordinates are flipped.
private final class Keycaps {
    let font: NSFont
    let textColor: NSColor
    let borderColor: NSColor
    let capHeight: CGFloat

    private let gap: CGFloat = 4, inset: CGFloat = 5, minWidth: CGFloat = 18
    private let attributes: CFDictionary

    private struct Cap {
        let width: CGFloat
        /// Size of what is drawn inside: the text's line, or the symbol.
        let size: NSSize
        let line: CTLine?
        let ascent: CGFloat
        let image: NSImage?
        /// Where the symbol's drawn ink sits inside `size`, flipped (y down): symbols carry uneven padding.
        var ink = NSRect.zero
    }
    private var caps: [String: Cap] = [:]

    init(font: NSFont, textColor: NSColor, borderColor: NSColor) {
        self.font = font
        self.textColor = textColor
        self.borderColor = borderColor
        capHeight = ceil(font.ascender - font.descender) + 4
        attributes = [kCTFontAttributeName as String: font,
                      kCTForegroundColorAttributeName as String: textColor.cgColor] as CFDictionary
    }

    /// Keys drawn as an SF Symbol instead of text: Hyper (⌃⌥⇧⌘) is a filled diamond, and shift uses
    /// the SF shift arrow, since the font's ⇧ glyph is hard to read; it is scaled down to sit beside letters.
    private func symbol(for key: String) -> NSImage? {
        let name: String, scale: CGFloat, weight: NSFont.Weight
        switch key.lowercased() {
        case "hyper": (name, scale, weight) = ("diamond.fill", 0.85, .regular)
        case "⇧": (name, scale, weight) = ("shift", 0.7, .medium)
        default: return nil
        }
        return NSImage(systemSymbolName: name, accessibilityDescription: key)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: font.pointSize * scale, weight: weight)
                .applying(NSImage.SymbolConfiguration(paletteColors: [textColor])))
    }

    /// The bounds of the image's visible pixels, in its own points (y up); the whole image if it has none.
    private static func inkBounds(_ image: NSImage) -> NSRect {
        let scale: CGFloat = 4, w = Int(ceil(image.size.width * scale)), h = Int(ceil(image.size.height * scale))
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else { return NSRect(origin: .zero, size: image.size) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return NSRect(origin: .zero, size: image.size) }
        var minX = w, maxX = -1, minRow = h, maxRow = -1
        for row in 0..<h { for x in 0..<w where data[row * w + x] > 40 {
            minX = min(minX, x); maxX = max(maxX, x); minRow = min(minRow, row); maxRow = max(maxRow, row)
        } }
        guard maxX >= 0 else { return NSRect(origin: .zero, size: image.size) }
        // Bitmap rows run top down in memory.
        return NSRect(x: CGFloat(minX) / scale, y: CGFloat(h - 1 - maxRow) / scale,
                      width: CGFloat(maxX - minX + 1) / scale, height: CGFloat(maxRow - minRow + 1) / scale)
    }

    private func cap(_ key: String) -> Cap {
        if let hit = caps[key] { return hit }
        let cap: Cap
        if let image = symbol(for: key) {
            // The symbol's size, shrunk if needed to leave a 3pt margin inside its cap.
            let room = capHeight - 6, s = image.size
            let size = s.height > room ? NSSize(width: s.width * room / s.height, height: room) : s
            let k = size.width / s.width, b = Self.inkBounds(image)
            let ink = NSRect(x: b.minX * k, y: (s.height - b.maxY) * k, width: b.width * k, height: b.height * k)
            cap = Cap(width: max(minWidth, ceil(size.width) + inset * 2), size: size, line: nil, ascent: 0, image: image, ink: ink)
        } else {
            let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, key as CFString, attributes))
            var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
            let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
            cap = Cap(width: max(minWidth, ceil(width) + inset * 2),
                      size: NSSize(width: width, height: ascent + descent + leading), line: line, ascent: ascent, image: nil)
        }
        caps[key] = cap
        return cap
    }

    func size(_ keys: [String]) -> NSSize {
        guard !keys.isEmpty else { return .zero }
        var width = gap * CGFloat(keys.count - 1)
        for k in keys { width += cap(k).width }
        return NSSize(width: width, height: capHeight)
    }

    /// Draws the caps with their top left corner at `origin`. The context's text matrix must be flipped.
    func draw(_ keys: [String], at origin: NSPoint, in ctx: CGContext) {
        var x = origin.x
        ctx.setStrokeColor(borderColor.cgColor)
        ctx.setLineWidth(1)
        for k in keys {
            let c = cap(k)
            let box = NSRect(x: x, y: origin.y, width: c.width, height: capHeight).insetBy(dx: 0.5, dy: 0.5)
            ctx.addPath(CGPath(roundedRect: box, cornerWidth: 4, cornerHeight: 4, transform: nil))
            ctx.strokePath()
            if let image = c.image {
                // Symbols are drawn by AppKit, which needs its own context around ours when a row is drawing.
                let current = NSGraphicsContext.current
                let wrap = current?.cgContext !== ctx
                if wrap { NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true) }
                // Centre the ink, not the image's padded frame.
                image.draw(in: NSRect(x: box.midX - c.ink.midX, y: box.midY - c.ink.midY,
                                      width: c.size.width, height: c.size.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                if wrap { NSGraphicsContext.current = current }
            } else if let line = c.line {
                // The line's top sits on a whole point, as drawing a string at a point puts it.
                ctx.textPosition = CGPoint(x: box.midX - c.size.width / 2, y: (box.midY - c.size.height / 2).rounded(.down) + c.ascent)
                CTLineDraw(line, ctx)
            }
            x += c.width + gap
        }
    }
}

/// Key caps as a view of their own, for the footer and the actions menu.
private final class KeycapsView: NSView {
    var keys: [String] = [] {
        didSet { if keys != oldValue { invalidateIntrinsicContentSize(); needsDisplay = true } }
    }
    var font = NSFont.systemFont(ofSize: 11) { didSet { restyle() } }
    var textColor = NSColor.labelColor { didSet { restyle() } }
    var borderColor = NSColor.separatorColor { didSet { restyle() } }

    private var made: Keycaps?
    private var caps: Keycaps {
        if let made { return made }
        let caps = Keycaps(font: font, textColor: textColor, borderColor: borderColor)
        made = caps
        return caps
    }

    private func restyle() {
        made = nil
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize { caps.size(keys) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        caps.draw(keys, at: NSPoint(x: 0, y: (bounds.height - caps.capHeight) / 2), in: ctx)
    }
}

/// A row of the actions menu.
private final class MenuRow: FlippedView {
    let label = NSTextField(labelWithString: "")
    let shortcut = KeycapsView()
}

/// Everything a result row shows. A row draws again only when this changes, so moving the selection
/// or typing a letter that leaves the list as it was redraws nothing.
private struct RowContent: Equatable {
    var title = ""
    /// Right-aligned kind, e.g. "Application" or "Command"; empty shows none.
    var kind = ""
    /// Running apps show their kind in the accent color.
    var kindAccent = false
    /// The kind's width: the column shared by the rows showing, or its own for a one-off status.
    var kindWidth: CGFloat = 0
    /// A shortcut that opens the item elsewhere, left of the kind.
    var keys: [String] = []
    /// The icon of the app that defines `keys`, left of them.
    var badge: CGImage?
    /// The icon, as pixels at the size it is shown.
    var image: CGImage?
    /// A spinner stands in for the icon, e.g. while a brew install is in progress.
    var busy = false
    /// An icon left of `image`, e.g. the app a coding agent runs in.
    var source: CGImage?
    /// Title in the working color after a turning ring.
    var working = false

    static func == (a: RowContent, b: RowContent) -> Bool {
        a.image === b.image && a.source === b.source && a.working == b.working && a.badge === b.badge && a.kindWidth == b.kindWidth && a.kindAccent == b.kindAccent && a.busy == b.busy
            && a.title == b.title && a.kind == b.kind && a.keys == b.keys
    }
}

/// Fonts, colors and measurements shared by the result rows, made once per build.
private final class RowStyle {
    let rowHeight: CGFloat, pad: CGFloat, iconSize: CGFloat
    let lines = LineCache()
    let title: Int, kind: Int, kindAccent: Int, working: Int
    let workingColor: CGColor
    /// Side of the working ring, the size Herdr draws it beside its text.
    let ringSize: CGFloat
    /// Where each text's baseline sits below the top of the row.
    let titleBaseline: CGFloat, kindBaseline: CGFloat
    let caps: Keycaps
    let spinnerAppearance: NSAppearance?

    init(_ a: Config.Appearance, font: NSFont, titleHeight: CGFloat) {
        rowHeight = a.rowHeight
        pad = a.padding
        iconSize = a.rowHeight * 0.75
        let kindFont = NSFont(descriptor: font.fontDescriptor, size: a.fontSize * 0.8) ?? font
        let keyFont = NSFont(descriptor: font.fontDescriptor, size: a.fontSize * 0.7) ?? font
        title = lines.addStyle(font: font, color: NSColor(a.foreground))
        kind = lines.addStyle(font: kindFont, color: NSColor(a.dimmed))
        kindAccent = lines.addStyle(font: kindFont, color: NSColor(a.accent))
        working = lines.addStyle(font: font, color: NSColor(a.working))
        workingColor = NSColor(a.working).cgColor
        ringSize = (a.fontSize * 0.75).rounded()
        titleBaseline = Self.baseline(font, lineHeight: titleHeight, in: a.rowHeight)
        kindBaseline = Self.baseline(kindFont, lineHeight: LauncherPanel.lineHeight(kindFont), in: a.rowHeight)
        caps = Keycaps(font: keyFont, textColor: NSColor(a.foreground), borderColor: NSColor(a.dimmed))
        let bg = a.background
        spinnerAppearance = NSAppearance(named: 0.299 * bg.r + 0.587 * bg.g + 0.114 * bg.b < 0.5 ? .darkAqua : .aqua)
    }

    /// The baseline of a line `lineHeight` tall centered in the row, as a label lays it out.
    private static func baseline(_ font: NSFont, lineHeight: CGFloat, in rowHeight: CGFloat) -> CGFloat {
        (rowHeight - lineHeight) / 2 + font.ascender
    }

    /// Width of a kind label, with the 2pt a label leaves on each side of its text.
    func kindWidth(_ text: String) -> CGFloat { ceil(lines.line(text, style: kind).width) + 4 }
}

/// One result row, drawn in a single pass into a single layer: icon, title, key caps and kind.
private final class RowView: NSView {
    private let style: RowStyle
    private(set) var content = RowContent()
    /// Whether the layer shows something other than `content`.
    private var stale = true
    /// The key caps and kind, as a layer of their own against the right edge.
    private var right: CALayer?
    private var spinner: NSProgressIndicator?
    /// The working ring, turning while `content.working`.
    private var ring: CALayer?
    /// How many rows have been drawn since launch, for --bench.
    nonisolated(unsafe) static var draws = 0

    init(style: RowStyle) {
        self.style = style
        super.init(frame: .zero)
        wantsLayer = true
        // Drawn only when its content changes; moving or showing it reuses what is already drawn.
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        // The layer's contents are the left patch only: kept at their size against the left edge.
        layerContentsPlacement = .left
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    private var iconFrame: NSRect {
        NSRect(x: style.pad / 2, y: (style.rowHeight - style.iconSize) / 2, width: style.iconSize, height: style.iconSize)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let widthChanged = newSize.width != frame.width
        super.setFrameSize(newSize)
        if widthChanged { stale = true; needsDisplay = true }
    }

    func show(_ new: RowContent) {
        guard new != content else { return }
        let busyChanged = new.busy != content.busy
        content = new
        stale = true
        needsDisplay = true
        if busyChanged { setSpinning(new.busy) }
    }

    private func setSpinning(_ on: Bool) {
        if on, spinner == nil {
            let s = NSProgressIndicator()
            s.style = .spinning
            s.controlSize = .small
            s.isDisplayedWhenStopped = false
            s.appearance = style.spinnerAppearance
            s.frame = iconFrame.insetBy(dx: style.iconSize * 0.15, dy: style.iconSize * 0.15)
            addSubview(s)
            spinner = s
        }
        spinner?.isHidden = !on
        if on { spinner?.startAnimation(nil) } else { spinner?.stopAnimation(nil) }
    }

    override var wantsUpdateLayer: Bool { true }

    /// Where everything in the row goes. The row is two patches of pixels, the icon and title on the
    /// left and the key caps and kind on the right, with nothing drawn (or stored, or sent to the window
    /// server) for the empty stretch between them.
    private struct Layout {
        var titleX: CGFloat = 0
        var title: CTLine?
        /// Where the main icon goes; the source icon, if any, takes the icon square left of it.
        var iconX: CGFloat = 0
        var ringX: CGFloat = 0
        /// Width of the left patch: up to the end of the title.
        var leftWidth: CGFloat = 0
        var kind: CTLine?
        var kindX: CGFloat = 0
        var capsX: CGFloat = 0
        var capsY: CGFloat = 0
        var badgeX: CGFloat = 0
        /// Where the right patch starts; the row's width when there is none.
        var rightX: CGFloat = 0
    }

    private func layout(scale: CGFloat) -> Layout {
        let c = content, pad = style.pad, width = bounds.width
        var l = Layout()
        l.iconX = c.source == nil ? 0 : style.iconSize + pad / 4
        l.titleX = c.image == nil && !c.busy ? pad / 2 + l.iconX : pad + style.iconSize + l.iconX
        if c.working {
            l.ringX = l.titleX + 2
            l.titleX += style.ringSize + pad * 0.75
        }
        var capsRight = width - pad / 2, titleRight = capsRight
        l.rightX = width
        if !c.kind.isEmpty {
            l.kindX = width - pad - c.kindWidth
            l.kind = style.lines.line(c.kind, style: c.kindAccent ? style.kindAccent : style.kind, fitting: c.kindWidth - 4).line
            capsRight = l.kindX - pad * 2
            titleRight = l.kindX - pad
            l.rightX = l.kindX
        }
        if !c.keys.isEmpty {
            let size = style.caps.size(c.keys)
            l.capsX = capsRight - ceil(size.width)
            l.capsY = (style.rowHeight - size.height) / 2
            titleRight = l.capsX - pad
            l.rightX = l.capsX
            if c.badge != nil {
                l.badgeX = l.capsX - pad / 2 - style.caps.capHeight
                titleRight = l.badgeX - pad
                l.rightX = l.badgeX
            }
        }
        // A label keeps 2pt clear on each side of its text.
        let title = style.lines.line(c.title, style: c.working ? style.working : style.title, fitting: max(0, titleRight - l.titleX - 4))
        l.title = title.line
        // Patches start and end on whole pixels, so the same pixels come out wherever a patch is put.
        l.rightX = max(0, (l.rightX * scale).rounded(.down) / scale - 1)
        l.leftWidth = min(l.rightX, ((l.titleX + title.width + 6) * scale).rounded(.up) / scale)
        return l
    }

    private func drawLeft(_ l: Layout, in ctx: CGContext, scale: CGFloat, ontoClear: Bool) {
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        if let source = content.source { drawIcon(source, in: iconFrame, ctx: ctx, scale: scale, ontoClear: ontoClear) }
        if let image = content.image, !content.busy {
            drawIcon(image, in: iconFrame.offsetBy(dx: l.iconX, dy: 0), ctx: ctx, scale: scale, ontoClear: ontoClear)
        }
        if let title = l.title {
            ctx.textPosition = CGPoint(x: l.titleX + 2, y: style.titleBaseline)
            CTLineDraw(title, ctx)
        }
    }

    /// Centered in the icon's square on whole pixels and at its own size, so it is copied as it is.
    private func drawIcon(_ image: CGImage, in frame: NSRect, ctx: CGContext, scale: CGFloat, ontoClear: Bool) {
        let w = CGFloat(image.width) / scale, h = CGFloat(image.height) / scale
        let x = ((frame.midX - w / 2) * scale).rounded() / scale, y = ((frame.midY - h / 2) * scale).rounded() / scale
        ctx.saveGState()
        ctx.translateBy(x: x, y: y + h)
        ctx.scaleBy(x: 1, y: -1)
        // With nothing under the row yet, the icon's pixels replace what is there instead of blending over it.
        if ontoClear { ctx.setBlendMode(.copy) }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
    }

    /// Herdr's working spinner: a faint ring with a bright quarter of it, turning once every 900 ms.
    private func placeRing(_ l: Layout) {
        guard content.working, let layer else {
            ring?.removeFromSuperlayer()
            ring = nil
            return
        }
        let s = style.ringSize
        let frame = CGRect(x: l.ringX, y: ((style.rowHeight - s) / 2).rounded(), width: s, height: s)
        if let ring {
            if ring.frame != frame { CATransaction.begin(); CATransaction.setDisableActions(true); ring.frame = frame; CATransaction.commit() }
            return
        }
        let made = CALayer()
        made.actions = ["position": NSNull(), "bounds": NSNull()]
        made.frame = frame
        // The artwork is Herdr's 24-point spinner.svg, scaled to the ring's size.
        let k = s / 24, center = CGPoint(x: s / 2, y: s / 2), radius = 9.4 * k
        func stroke(_ path: CGPath, alpha: CGFloat) -> CAShapeLayer {
            let shape = CAShapeLayer()
            shape.frame = CGRect(x: 0, y: 0, width: s, height: s)
            shape.path = path
            shape.fillColor = nil
            shape.strokeColor = style.workingColor.copy(alpha: style.workingColor.alpha * alpha)
            shape.lineWidth = 3.2 * k
            shape.lineCap = .round
            shape.contentsScale = window?.backingScaleFactor ?? 2
            return shape
        }
        made.addSublayer(stroke(CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), transform: nil), alpha: 0.24))
        let arc = CGMutablePath()
        arc.addArc(center: center, radius: radius, startAngle: -.pi / 2, endAngle: 0, clockwise: false)
        made.addSublayer(stroke(arc, alpha: 1))
        layer.addSublayer(made)
        // Clockwise on screen whichever way the layers above run their y axis.
        var flipped = false
        var up: CALayer? = layer
        while let l = up { if l.isGeometryFlipped { flipped.toggle() }; up = l.superlayer }
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.byValue = (flipped ? 1 : -1) * 2 * Double.pi
        spin.duration = 0.9
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        made.add(spin, forKey: "spin")
        ring = made
    }

    private func drawRight(_ l: Layout, in ctx: CGContext) {
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        if let kind = l.kind {
            ctx.textPosition = CGPoint(x: l.kindX + 2, y: style.kindBaseline)
            CTLineDraw(kind, ctx)
        }
        if !content.keys.isEmpty { style.caps.draw(content.keys, at: NSPoint(x: l.capsX, y: l.capsY), in: ctx) }
        if let badge = content.badge, !content.keys.isEmpty {
            let s = style.caps.capHeight
            ctx.saveGState()
            ctx.translateBy(x: l.badgeX, y: l.capsY + s)
            ctx.scaleBy(x: 1, y: -1)
            ctx.interpolationQuality = .high
            ctx.draw(badge, in: CGRect(x: 0, y: 0, width: s, height: s))
            ctx.restoreGState()
        }
    }

    /// The row is drawn here into plain 8-bit pixels in the window's color space, which become the
    /// layers' contents. A view drawing itself the usual way gets a backing store shared with the window
    /// server, in a deep pixel format on a wide-color display: slower to draw into, and each update first
    /// waits for the server to let go of the last one.
    override func updateLayer() {
        guard stale, let layer, let window else { return }
        let scale = window.backingScaleFactor, height = bounds.height
        let space = window.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let l = layout(scale: scale)
        Self.draws += 1
        stale = false
        placeRing(l)

        // The left patch is the view's own layer's contents.
        layer.contentsScale = scale
        layer.contents = Self.pixels(width: l.leftWidth, height: height, scale: scale, space: space) { ctx in
            drawLeft(l, in: ctx, scale: scale, ontoClear: true)
        }

        let rightWidth = bounds.width - l.rightX
        guard rightWidth > 0 else {
            right?.isHidden = true
            return
        }
        let right = self.right ?? {
            let made = CALayer()
            // A bare layer animates every change unless told not to.
            made.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
            layer.addSublayer(made)
            self.right = made
            return made
        }()
        right.isHidden = false
        right.contentsScale = scale
        right.frame = CGRect(x: l.rightX, y: 0, width: rightWidth, height: height)
        right.contents = Self.pixels(width: rightWidth, height: height, scale: scale, space: space) { ctx in
            ctx.translateBy(x: -l.rightX, y: 0)
            drawRight(l, in: ctx)
        }
    }

    /// A patch of pixels `width` by `height` points drawn by `draw`, with the origin at its top left.
    private static func pixels(width: CGFloat, height: CGFloat, scale: CGFloat, space: CGColorSpace,
                               draw: (CGContext) -> Void) -> CGImage? {
        let w = Int((width * scale).rounded()), h = Int((height * scale).rounded())
        let bytesPerRow = w * 4, size = bytesPerRow * h
        // The pixels are handed to the image as they are, to free when it is done: no copy is made.
        guard size > 0, let pixels = calloc(size, 1) else { return nil }
        guard let ctx = CGContext(data: pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                  space: space, bitmapInfo: IconCache.bitmapInfo),
              let provider = CGDataProvider(dataInfo: nil, data: pixels, size: size,
                                            releaseData: { _, data, _ in free(UnsafeMutableRawPointer(mutating: data)) })
        else { free(pixels); return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: scale, y: -scale)
        draw(ctx)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bytesPerRow, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: IconCache.bitmapInfo), provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        stale = true
        needsDisplay = true
    }

    /// Draws the row now if it has changed, even in a hidden window, which is never asked to draw.
    func drawIfStale() { updateLayer() }

    /// Only reached when something draws the view outside its layers, as --snapshot does.
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let scale = window?.backingScaleFactor ?? 2, l = layout(scale: scale)
        drawLeft(l, in: ctx, scale: scale, ontoClear: false)
        drawRight(l, in: ctx)
    }
}

/// What sort of thing a result is, shown on the right of its row.
/// Each new source of results (files, snippets, extensions…) adds a constant here.
struct ItemKind: Hashable {
    let label: String
    /// A one-off message such as a brew status: sized on its own rather than widening the shared kind column.
    var standalone = false

    static let application = ItemKind(label: "Application")
    static let command = ItemKind(label: "Command")
    static let color = ItemKind(label: "Color")
    static let definition = ItemKind(label: "Definition")
    static let synonyms = ItemKind(label: "Synonyms")
    static let origin = ItemKind(label: "Origin")
    static let calculator = ItemKind(label: "Copy Answer")
    static let url = ItemKind(label: "Open URL")
    static let password = ItemKind(label: "Password")
}

/// Something a global hotkey can be bound to; written to [hotkeys.apps] or [hotkeys.commands].
enum HotkeyTarget: Hashable {
    case app(String)
    case command(String)
}

/// One result row: what it shows and what choosing it does.
struct PanelItem {
    let title: String
    /// A file whose Finder icon is shown.
    let iconPath: String?
    /// Shown when there is no icon path: an SF Symbol name or short text.
    var symbol: String? = nil
    /// A ready-made icon, e.g. a color swatch; used when there is no icon path.
    var image: NSImage? = nil
    /// Shown on the right; nil shows nothing.
    var kind: ItemKind? = nil
    /// Key caps shown just left of the kind, e.g. an AeroSpace binding for an app. Display only.
    var shortcut: [String]? = nil
    /// A file whose icon goes left of the key caps: the app that defines a suggested shortcut, e.g. AeroSpace.
    var shortcutBadge: String? = nil
    /// What a hotkey set from the actions menu would open; nil means the item can't have one.
    var hotkeyTarget: HotkeyTarget? = nil
    /// Run without closing the panel, e.g. for commands whose effect you want to see in place.
    var keepsOpen = false
    /// Give focus back to the previous app on close; false for items that bring another app forward.
    var restoresFocus = true
    /// Quits, force quits or restarts the item's app and returns a message; nil for items that aren't apps.
    var quit: ((AppControl) -> String)? = nil
    /// Whether quitting applies right now (the app is running).
    var isRunning: () -> Bool = { false }
    /// Show a spinner instead of the icon.
    var busy = false
    /// A file whose icon goes left of the row's own, e.g. the app a coding agent runs in.
    var sourceIconPath: String? = nil
    /// A coding agent at work: the title in the working color after a turning ring, as Herdr shows it.
    var working = false
    /// What the detail pane shows while this is selected, in modes with one.
    var detail: (() -> PanelDetail)? = nil
    let action: () -> Void
}

/// What the pane beside the list shows for the selected item, in modes that have one.
struct PanelDetail {
    enum Preview {
        case text(String)
        case image(URL)
    }
    /// Says when the pane shows something else, so moving to another row with the same detail does nothing.
    let id: String
    let preview: Preview
    /// Label and value rows under "Information"; a value may have a file whose icon goes beside it.
    var information: [(label: String, value: String, iconPath: String?)] = []
}

/// The results of a search. Rows are made only when they are shown, so a search that matches
/// hundreds of items builds the dozen on screen.
final class PanelResults {
    let count: Int
    private let make: (Int) -> PanelItem
    private var made: [Int: PanelItem] = [:]

    init(count: Int, make: @escaping (Int) -> PanelItem) {
        self.count = count
        self.make = make
    }

    convenience init(_ items: [PanelItem]) { self.init(count: items.count) { items[$0] } }

    static let empty = PanelResults([])

    var isEmpty: Bool { count == 0 }
    var first: PanelItem? { count > 0 ? self[0] : nil }

    subscript(index: Int) -> PanelItem {
        if let item = made[index] { return item }
        let item = make(index)
        made[index] = item
        return item
    }
}

/// What to do to a running app.
enum AppControl { case quit, forceQuit, restart }

/// What the panel is currently searching, e.g. apps or clipboard history.
struct PanelMode {
    let name: String
    let placeholder: String
    /// Called with the query on open (empty), on every edit and on requery.
    let search: (String) -> PanelResults
    /// What the close keybind does; nil closes the panel. Sub-views use it to go back to the root.
    var onClose: (() -> Void)? = nil
    /// The list takes the left part and the selected item's detail the rest.
    var showsDetail = false
}

/// The selected item's preview above a table of information, beside the list. Coordinates are flipped.
private final class DetailView: FlippedView {
    private let divider = NSView()
    private let text = NSTextField(wrappingLabelWithString: "")
    private let image = NSImageView()
    private let heading = NSTextField(labelWithString: "Information")
    private var rows: [(stripe: NSView, label: NSTextField, value: NSTextField, icon: NSImageView)] = []
    private var shown: String?
    private var a: Config.Appearance!
    private var font = NSFont.systemFont(ofSize: 12)

    func style(_ a: Config.Appearance, font: NSFont) {
        self.a = a
        self.font = font
        subviews.forEach { $0.removeFromSuperview() }
        rows = []
        shown = nil
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor(a.border).cgColor
        text.font = NSFont(descriptor: font.fontDescriptor, size: a.fontSize * 0.8) ?? font
        text.textColor = NSColor(a.foreground)
        text.lineBreakMode = .byCharWrapping
        text.cell?.truncatesLastVisibleLine = true
        image.imageScaling = .scaleProportionallyDown
        image.imageAlignment = .alignCenter
        heading.font = text.font
        heading.textColor = NSColor(a.dimmed)
        [divider, text, image, heading].forEach(addSubview)
    }

    func show(_ detail: PanelDetail?) {
        guard detail?.id != shown || detail == nil else { return }
        shown = detail?.id
        guard let detail else { isHidden = true; return }
        isHidden = false
        let pad = a.padding, width = bounds.width, rowH = (a.rowHeight * 0.9).rounded()
        divider.frame = NSRect(x: 0, y: 0, width: 1, height: bounds.height)

        // The table sits at the bottom, a row per fact, every other one striped.
        let info = detail.information
        while rows.count < info.count {
            let stripe = NSView()
            stripe.wantsLayer = true
            stripe.layer?.backgroundColor = NSColor(a.selection).withAlphaComponent(0.45).cgColor
            stripe.layer?.cornerRadius = min(6, a.cornerRadius)
            let label = NSTextField(labelWithString: ""), value = NSTextField(labelWithString: "")
            label.font = text.font
            label.textColor = NSColor(a.dimmed)
            value.font = text.font
            value.textColor = NSColor(a.foreground)
            value.alignment = .right
            value.lineBreakMode = .byTruncatingHead
            let icon = NSImageView()
            [stripe, label, value, icon].forEach(addSubview)
            rows.append((stripe, label, value, icon))
        }
        let tableTop = bounds.height - CGFloat(info.count) * rowH - pad
        let labelH = ceil(heading.intrinsicContentSize.height)
        heading.frame = NSRect(x: pad * 2, y: tableTop - labelH - pad / 2, width: width - pad * 3, height: labelH)
        heading.isHidden = info.isEmpty
        for (i, r) in rows.enumerated() {
            let on = i < info.count
            [r.stripe, r.label, r.value, r.icon].forEach { $0.isHidden = !on }
            guard on else { continue }
            let y = tableTop + CGFloat(i) * rowH, h = ceil(r.label.intrinsicContentSize.height)
            r.stripe.frame = NSRect(x: pad, y: y, width: width - pad * 2, height: rowH)
            r.stripe.isHidden = i % 2 == 1
            r.label.stringValue = info[i].label
            r.label.frame = NSRect(x: pad * 2, y: y + ((rowH - h) / 2).rounded(), width: (width - pad * 4) * 0.4, height: h)
            r.value.stringValue = info[i].value
            // A label clips its last glyph at its exact width, so it gets a little more.
            let valueW = min(ceil(r.value.intrinsicContentSize.width) + 4, (width - pad * 4) * 0.6)
            r.value.frame = NSRect(x: width - pad * 2 - valueW, y: r.label.frame.minY, width: valueW, height: h)
            if let path = info[i].iconPath {
                let s = (rowH * 0.6).rounded()
                r.icon.image = NSWorkspace.shared.icon(forFile: path)
                r.icon.frame = NSRect(x: r.value.frame.minX - s - pad / 2, y: y + (rowH - s) / 2, width: s, height: s)
            } else {
                r.icon.isHidden = true
            }
        }

        // The preview fills what is left above.
        let area = NSRect(x: pad * 2, y: pad, width: width - pad * 3,
                          height: max(0, (info.isEmpty ? bounds.height : heading.frame.minY - pad) - pad * 2))
        switch detail.preview {
        case .text(let s):
            image.isHidden = true
            image.image = nil
            text.isHidden = false
            text.stringValue = String(s.prefix(4000))
            let lineH = ceil((text.font?.ascender ?? 10) - (text.font?.descender ?? 0) + (text.font?.leading ?? 0)) + 1
            text.maximumNumberOfLines = max(1, Int(area.height / lineH))
            let fit = text.sizeThatFits(NSSize(width: area.width, height: .greatestFiniteMagnitude))
            text.frame = NSRect(x: area.minX, y: area.minY, width: area.width, height: min(area.height, ceil(fit.height)))
        case .image(let url):
            text.isHidden = true
            image.isHidden = false
            image.image = NSImage(contentsOf: url)
            image.frame = area
        }
    }
}

final class LauncherPanel: NSPanel, NSTextFieldDelegate, NSWindowDelegate {
    private(set) var mode = PanelMode(name: "", placeholder: "", search: { _ in .empty })

    /// The config as written; `config` is this with the zoom applied to sizes.
    private var baseConfig: Config
    private var config: Config
    /// Scale for text, rows and padding, changed with the zoom keybinds and remembered between launches.
    private var zoom: Double = {
        let z = UserDefaults.standard.double(forKey: "zoom")
        return z > 0 ? z : 1
    }()
    private var font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
    private let field = NSTextField()
    /// The search field's editor with macOS's typing aids off: autocomplete, inline predictions, Writing
    /// Tools and AutoFill each pop a window of their own over the field, which in this borderless panel
    /// shows up as a large blank rectangle.
    private lazy var searchEditor: NSTextView = {
        let editor = NSTextView()
        editor.isFieldEditor = true
        editor.isAutomaticTextCompletionEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isGrammarCheckingEnabled = false
        editor.enabledTextCheckingTypes = 0
        if #available(macOS 14.0, *) { editor.inlinePredictionType = .no }
        if #available(macOS 15.0, *) { editor.writingToolsBehavior = .none }
        return editor
    }()

    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        if let object = object as? NSTextField, object === field { return searchEditor }
        return super.fieldEditor(createFlag, for: object)
    }
    /// Drawn behind the empty field instead of its own placeholder, which AppKit lays out with the
    /// default font's line metrics and so clips the top of larger fonts.
    private let placeholder = NSTextField(labelWithString: "")
    private var rows: [RowView] = []
    private var style: RowStyle!
    /// Sits behind the selected row. Moving the selection moves this and draws nothing.
    private let selectionView = NSView()
    private let detailView = DetailView()
    private var results = PanelResults.empty
    /// The search text as last searched for. Asking the field for it makes it check with its editor each
    /// time, so everything but the search itself reads this.
    private var query = ""
    private var selected = 0
    /// Index of the first result shown; the visible rows are a window onto `results`.
    private var offset = 0
    private var keyMonitor: Any?
    /// Trackpad scroll distance not yet turned into whole rows.
    private var scrollRemainder: CGFloat = 0
    /// Symbols and ready-made images (color swatches) as pixels at icon size, made once each.
    private var symbolCache: [String: CGImage] = [:]
    private var readyImages: [ObjectIdentifier: (source: NSImage, pixels: CGImage)] = [:]
    /// Text metrics measured once per build rather than on every keystroke: the search field's and a
    /// row label's height, and the footer's.
    private var fieldHeight: CGFloat = 0
    private var rowLabelHeight: CGFloat = 0
    private var footerHeight: CGFloat = 0
    /// What the footer was last laid out for; while it holds, the footer is left alone.
    private struct FooterState: Equatable {
        struct Hint: Equatable {
            let title: String
            let keys: [String]
        }
        let height: CGFloat
        let status: String
        let hints: [Hint]
        let back: Bool
    }
    private var footerState: FooterState?
    /// The message in the footer.
    private var statusText = "" {
        didSet { if statusText != oldValue { status.stringValue = statusText } }
    }

    /// Hotkey plumbing, provided by the app delegate. Setting and removing return a message for the footer.
    var onSetHotkey: (HotkeyTarget, KeyCombo) -> String = { _, _ in "" }
    var onRemoveHotkey: (HotkeyTarget) -> String = { _ in "" }
    var hotkeyFor: (HotkeyTarget) -> KeyCombo? = { _ in nil }
    /// Called with true when recording starts, so global hotkeys can be paused, and false when it ends.
    var onRecording: (Bool) -> Void = { _ in }

    private enum Overlay: Equatable {
        case none
        case actions
        case recording(HotkeyTarget, title: String)
    }
    private var overlay = Overlay.none
    private var menuSelected = 0
    /// Second line of the recorder popup: the prompt, or why the last keys were refused.
    private var recordingHint = "Press a shortcut"
    private let footer = FlippedView()
    private let footerLine = NSView()
    private let status = NSTextField(labelWithString: "")
    private let actionsLabel = NSTextField(labelWithString: "Actions")
    /// Shown at the footer's left in sub-views such as clipboard history: the close key goes back up.
    private let backKeys = KeycapsView()
    private let backLabel = NSTextField(labelWithString: "Back")
    private let actionsKeys = KeycapsView()
    /// Commands from the actions menu shown in the footer, left of "Actions", as many as fit.
    private var footerHints: [(label: NSTextField, keys: KeycapsView, run: () -> Void)] = []
    /// Every hint the footer has shown since it was built, by title and keys.
    private var hintViews: [String: (label: NSTextField, keys: KeycapsView)] = [:]
    private let actionsMenuView = FlippedView()
    private var menuRows: [MenuRow] = []
    private var statusClear: DispatchWorkItem?

    private struct MenuEntry {
        let title: String
        let keys: [String]
        /// Also offered in the footer; false for ones too obvious to hint, like Open.
        var inFooter = true
        let run: () -> Void
    }

    init(config: Config) {
        self.config = config
        self.baseConfig = config
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        delegate = self
        field.delegate = self
        apply(config: config)
    }

    override var canBecomeKey: Bool { true }

    // MARK: Building

    func apply(config: Config) {
        baseConfig = config
        build(Self.zoomed(config, by: zoom))
    }

    /// Sizes scaled by the zoom; the window keeps its configured width and height, so more or fewer rows fit.
    private static func zoomed(_ config: Config, by zoom: Double) -> Config {
        var c = config
        c.appearance.fontSize = (c.appearance.fontSize * zoom).rounded()
        c.appearance.rowHeight = (c.appearance.rowHeight * zoom).rounded()
        c.appearance.padding = (c.appearance.padding * zoom).rounded()
        return c
    }

    /// Changes the zoom by steps of 10% (0 resets it), rebuilding the panel in place.
    private func setZoom(_ step: Int) {
        let z = step == 0 ? 1 : min(2.5, max(0.5, ((zoom + Double(step) * 0.1) * 10).rounded() / 10))
        guard z != zoom else { return }
        zoom = z
        UserDefaults.standard.set(z, forKey: "zoom")
        build(Self.zoomed(baseConfig, by: zoom))
        if selected >= offset + rows.count { offset = selected - rows.count + 1; refresh() }
        // Rebuilding swaps the content view, which drops keyboard focus from the search field.
        makeFirstResponder(field)
        if let editor = field.currentEditor() as? NSTextView {
            editor.insertionPointColor = NSColor(config.appearance.foreground)
            editor.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        }
        showStatus("Zoom \(Int((z * 100).rounded()))%")
    }

    private func build(_ config: Config) {
        self.config = config
        symbolCache = [:]
        readyImages = [:]
        let a = config.appearance
        font = a.font.isEmpty ? NSFont.systemFont(ofSize: a.fontSize)
            : NSFont(name: a.font, size: a.fontSize) ?? NSFont.systemFont(ofSize: a.fontSize)

        let root = FlippedView()
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(a.background).cgColor
        root.layer?.cornerRadius = a.cornerRadius
        root.layer?.masksToBounds = true
        root.layer?.borderWidth = a.borderWidth
        root.layer?.borderColor = NSColor(a.border).cgColor

        field.removeFromSuperview()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.isAutomaticTextCompletionEnabled = false
        field.contentType = nil
        if #available(macOS 15.2, *) { field.allowsWritingTools = false }
        let searchFont = NSFont(descriptor: font.fontDescriptor, size: (a.fontSize * 1.15).rounded()) ?? font
        field.font = searchFont
        placeholder.removeFromSuperview()
        placeholder.font = searchFont
        placeholder.textColor = NSColor(a.dimmed)
        placeholder.lineBreakMode = .byTruncatingTail
        root.addSubview(placeholder)
        field.textColor = NSColor(a.foreground)
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        fieldHeight = ceil(field.intrinsicContentSize.height)
        rowLabelHeight = Self.lineHeight(font)
        setPlaceholder()
        root.addSubview(field)
        let pad = a.padding
        field.frame = NSRect(x: pad * 1.5, y: headerInset, width: a.width - pad * 3, height: fieldHeight)
        placeholder.frame = field.frame.insetBy(dx: 2, dy: 0)

        // The footer's height decides how many rows fit, so it is measured first.
        buildFooter(in: root, font: font)

        selectionView.removeFromSuperview()
        selectionView.wantsLayer = true
        selectionView.layer?.backgroundColor = NSColor(a.selection).cgColor
        selectionView.layer?.cornerRadius = min(8, a.cornerRadius)
        selectionView.isHidden = true
        root.addSubview(selectionView)

        // One view per row that fits. They are shuffled between these slots as the list changes (see place).
        let style = RowStyle(a, font: font, titleHeight: rowLabelHeight)
        self.style = style
        rows = (0..<rowCapacity).map { i in
            let row = RowView(style: style)
            row.frame = NSRect(x: pad, y: headerHeight + Double(i) * a.rowHeight, width: a.width - pad * 2, height: a.rowHeight)
            row.isHidden = true
            root.addSubview(row)
            return row
        }
        detailView.removeFromSuperview()
        detailView.style(a, font: font)
        detailView.isHidden = true
        root.addSubview(detailView)
        buildMenu(in: root, font: font)
        contentView = root
        refresh()
    }

    /// Height of one line of text in `font`, as a label lays it out.
    fileprivate static func lineHeight(_ font: NSFont) -> CGFloat {
        let probe = NSTextField(labelWithString: "Ag")
        probe.font = font
        return ceil(probe.intrinsicContentSize.height)
    }

    private func smallFont(_ scale: CGFloat) -> NSFont {
        NSFont(descriptor: font.fontDescriptor, size: config.appearance.fontSize * scale) ?? font
    }

    private func buildFooter(in root: NSView, font: NSFont) {
        let a = config.appearance
        footer.subviews.forEach { $0.removeFromSuperview() }
        footerHints = []
        hintViews = [:]
        footerState = nil
        footerLine.wantsLayer = true
        footerLine.layer?.backgroundColor = NSColor(a.border).cgColor
        status.font = smallFont(0.8)
        status.textColor = NSColor(a.dimmed)
        status.lineBreakMode = .byTruncatingTail
        actionsLabel.font = smallFont(0.8)
        actionsLabel.textColor = NSColor(a.foreground)
        actionsKeys.font = smallFont(0.7)
        actionsKeys.textColor = NSColor(a.foreground)
        actionsKeys.borderColor = NSColor(a.dimmed)
        actionsKeys.keys = config.keybinds.actions.first?.symbols ?? []
        backLabel.font = smallFont(0.8)
        backLabel.textColor = NSColor(a.dimmed)
        backKeys.font = smallFont(0.7)
        backKeys.textColor = NSColor(a.dimmed)
        backKeys.borderColor = NSColor(a.dimmed)
        backKeys.keys = config.keybinds.close.first?.symbols ?? ["esc"]
        for v in [footerLine, status, actionsLabel, actionsKeys, backKeys, backLabel] { footer.addSubview(v) }
        footer.isHidden = !a.footer
        root.addSubview(footer)
        footerHeight = !a.footer ? 0
            : max(ceil(actionsKeys.intrinsicContentSize.height), ceil(actionsLabel.intrinsicContentSize.height)) + headerInset * 2
    }

    private func buildMenu(in root: NSView, font: NSFont) {
        let a = config.appearance
        actionsMenuView.subviews.forEach { $0.removeFromSuperview() }
        actionsMenuView.wantsLayer = true
        actionsMenuView.layer?.backgroundColor = NSColor(a.background).cgColor
        actionsMenuView.layer?.borderColor = NSColor(a.border).cgColor
        actionsMenuView.layer?.borderWidth = max(1, a.borderWidth)
        actionsMenuView.layer?.cornerRadius = min(10, a.cornerRadius)
        menuRows = (0..<7).map { _ in
            let row = MenuRow()
            row.wantsLayer = true
            row.layer?.cornerRadius = min(6, a.cornerRadius)
            row.label.font = smallFont(0.9)
            row.label.textColor = NSColor(a.foreground)
            row.shortcut.font = smallFont(0.7)
            row.shortcut.textColor = NSColor(a.foreground)
            row.shortcut.borderColor = NSColor(a.dimmed)
            row.addSubview(row.label)
            row.addSubview(row.shortcut)
            actionsMenuView.addSubview(row)
            return row
        }
        actionsMenuView.isHidden = true
        root.addSubview(actionsMenuView)
    }

    /// Space above and below the search field; the footer uses the same around its contents.
    private var headerInset: CGFloat {
        ((headerHeight - fieldHeight) / 2).rounded()
    }

    /// The search field's band: at least a row tall, with a padding's worth of room above and below.
    private var headerHeight: CGFloat {
        let a = config.appearance
        return max(a.rowHeight, fieldHeight) + a.padding * 2
    }

    private func layoutFooter(height: CGFloat) {
        let a = config.appearance, pad = a.padding, fh = footerHeight
        guard a.footer else { return }
        // Menu commands are offered right to left before "Actions" in menu order, while they fit. Moving
        // the selection mostly leaves the same ones: then the footer stays as it is and takes the new actions.
        let shownEntries = overlay == .none ? menuEntries.filter(\.inFooter) : []
        let state = FooterState(height: height, status: statusText,
                                hints: shownEntries.map { FooterState.Hint(title: $0.title, keys: $0.keys) },
                                back: mode.onClose != nil)
        if state == footerState {
            for i in footerHints.indices { footerHints[i].run = shownEntries[i].run }
            return
        }
        footerState = state
        footer.frame = NSRect(x: 0, y: height - fh, width: a.width, height: fh)
        footerLine.frame = NSRect(x: 0, y: 0, width: a.width, height: 1)
        let keys = actionsKeys.intrinsicContentSize
        actionsKeys.frame = NSRect(x: a.width - pad * 1.5 - ceil(keys.width), y: ((fh - keys.height) / 2).rounded(),
                                   width: ceil(keys.width), height: ceil(keys.height))
        let label = actionsLabel.intrinsicContentSize
        actionsLabel.frame = NSRect(x: actionsKeys.frame.minX - pad - ceil(label.width), y: ((fh - label.height) / 2).rounded(),
                                    width: ceil(label.width), height: ceil(label.height))
        // In a sub-view the close key's caps and "Back" lead on the left.
        var left = pad * 1.5
        backKeys.isHidden = !state.back
        backLabel.isHidden = !state.back
        if state.back {
            let ks = backKeys.intrinsicContentSize, ls = backLabel.intrinsicContentSize
            backKeys.frame = NSRect(x: left, y: ((fh - ks.height) / 2).rounded(), width: ceil(ks.width), height: ceil(ks.height))
            backLabel.frame = NSRect(x: backKeys.frame.maxX + pad, y: ((fh - ls.height) / 2).rounded(),
                                     width: ceil(ls.width) + 2, height: ceil(ls.height))
            left = backLabel.frame.maxX + pad * 2
        }
        // A status message keeps the room it needs (up to half the footer); it truncates past that.
        let statusWidth = statusText.isEmpty ? 0 : min(ceil(status.intrinsicContentSize.width), a.width / 2)
        let leftLimit = left + (statusWidth > 0 ? statusWidth + pad * 2 : 0)
        let available = actionsLabel.frame.minX - pad * 2 - leftLimit
        footerHints.forEach { $0.label.isHidden = true; $0.keys.isHidden = true }
        footerHints = []
        var groups: [(NSTextField, KeycapsView, CGFloat, () -> Void)] = []
        var used: CGFloat = 0
        for entry in shownEntries {
            // A hint's views are made once and kept in the footer, hidden while it isn't offered.
            let name = entry.title + "\u{1}" + entry.keys.joined(separator: "\u{1}")
            let (label, caps) = hintViews[name] ?? {
                let label = NSTextField(labelWithString: entry.title)
                label.font = actionsLabel.font
                label.textColor = NSColor(a.foreground)
                label.sizeToFit()
                label.frame.size.width = ceil(label.frame.width) + 2 // labels clip their last glyph at the exact width
                let caps = KeycapsView()
                caps.font = actionsKeys.font
                caps.textColor = actionsKeys.textColor
                caps.borderColor = actionsKeys.borderColor
                caps.keys = entry.keys
                label.isHidden = true
                caps.isHidden = true
                footer.addSubview(label)
                footer.addSubview(caps)
                hintViews[name] = (label, caps)
                return (label, caps)
            }()
            let w = label.frame.width + (entry.keys.isEmpty ? 0 : pad + ceil(caps.intrinsicContentSize.width))
            guard used + w + (groups.isEmpty ? 0 : pad * 2) <= available else { break }
            used += w + (groups.isEmpty ? 0 : pad * 2)
            groups.append((label, caps, w, entry.run))
        }
        var right = actionsLabel.frame.minX - pad * 2
        for (label, caps, w, run) in groups.reversed() {
            let x = right - w
            let ls = label.frame.size, ks = caps.intrinsicContentSize
            label.frame = NSRect(x: x, y: ((fh - ls.height) / 2).rounded(), width: ls.width, height: ceil(ls.height))
            caps.frame = NSRect(x: label.frame.maxX + pad, y: ((fh - ks.height) / 2).rounded(),
                                width: ceil(ks.width), height: ceil(ks.height))
            caps.isHidden = caps.keys.isEmpty
            label.isHidden = false
            footerHints.insert((label, caps, run), at: 0)
            right = x - pad * 2
        }
        let sh = ceil(status.intrinsicContentSize.height)
        status.frame = NSRect(x: left, y: ((fh - sh) / 2).rounded(),
                              width: max(0, right - left), height: sh)
    }

    private func layoutMenu(height: CGFloat) {
        if overlay == .none {
            if !actionsMenuView.isHidden { actionsMenuView.isHidden = true }
            return
        }
        let a = config.appearance, pad = a.padding
        // The same popup shows the actions, or the recorder while a hotkey is being set.
        let entries: [MenuEntry]
        var recording = false
        switch overlay {
        case .actions: entries = menuEntries
        case .recording(_, let title):
            recording = true
            entries = [MenuEntry(title: "Hotkey for \(title)", keys: []) {},
                       MenuEntry(title: recordingHint, keys: config.keybinds.close.first?.symbols ?? []) {}]
        case .none: entries = []
        }
        actionsMenuView.isHidden = entries.isEmpty
        guard !entries.isEmpty else { return }
        menuSelected = min(menuSelected, entries.count - 1)
        let rowH = a.rowHeight, width = min(320, a.width - pad * 2)
        let menuH = CGFloat(entries.count) * rowH + pad
        let x = a.actionsMenu == "right" ? a.width - pad - width : pad
        actionsMenuView.frame = NSRect(x: x, y: height - footerHeight - pad / 2 - menuH, width: width, height: menuH)
        for (i, row) in menuRows.enumerated() {
            row.isHidden = i >= entries.count
            guard i < entries.count else { continue }
            row.frame = NSRect(x: pad / 2, y: pad / 2 + CGFloat(i) * rowH, width: width - pad, height: rowH)
            row.label.stringValue = entries[i].title
            row.label.textColor = NSColor(recording && i == 1 ? a.accent : a.foreground)
            row.shortcut.keys = entries[i].keys
            row.shortcut.isHidden = entries[i].keys.isEmpty
            let keys = row.shortcut.intrinsicContentSize
            row.shortcut.frame = NSRect(x: row.frame.width - pad - ceil(keys.width), y: ((rowH - keys.height) / 2).rounded(),
                                        width: ceil(keys.width), height: ceil(keys.height))
            let lh = ceil(row.label.intrinsicContentSize.height)
            row.label.frame = NSRect(x: pad, y: ((rowH - lh) / 2).rounded(),
                                     width: max(0, row.shortcut.frame.minX - pad * 2), height: lh)
            row.layer?.backgroundColor = !recording && i == menuSelected ? NSColor(a.selection).cgColor : NSColor.clear.cgColor
        }
    }

    /// What the actions menu offers for the selected item.
    private var menuEntries: [MenuEntry] {
        guard selected < results.count else { return [] }
        let item = results[selected]
        var entries = [MenuEntry(title: "Open", keys: config.keybinds.launch.first?.symbols ?? [], inFooter: false) {
            [unowned self] in
            overlay = .none
            launchSelected()
        }]
        if let target = item.hotkeyTarget {
            // An app's footer shows only Actions; its actions are all in the menu.
            entries.append(MenuEntry(title: "Set Hotkey", keys: config.keybinds.setHotkey.first?.symbols ?? [],
                                     inFooter: item.quit == nil) {
                [unowned self] in startRecording(target, title: item.title)
            })
            if hotkeyFor(target) != nil {
                entries.append(MenuEntry(title: "Remove Hotkey", keys: [], inFooter: false) { [unowned self] in
                    overlay = .none
                    showStatus(onRemoveHotkey(target))
                })
            }
        }
        if item.quit != nil, item.isRunning() {
            entries.append(MenuEntry(title: "Quit", keys: config.keybinds.quit.first?.symbols ?? [], inFooter: false) {
                [unowned self] in control(.quit)
            })
            entries.append(MenuEntry(title: "Force Quit", keys: config.keybinds.forceQuit.first?.symbols ?? [], inFooter: false) {
                [unowned self] in control(.forceQuit)
            })
            entries.append(MenuEntry(title: "Restart", keys: config.keybinds.restart.first?.symbols ?? [], inFooter: false) {
                [unowned self] in control(.restart)
            })
        }
        return entries
    }

    /// Quits or restarts the selected app, keeping the panel open to show the result.
    private func control(_ how: AppControl) {
        overlay = .none
        guard selected < results.count, let quit = results[selected].quit else { return }
        showStatus(quit(how))
        refresh()
    }

    private func appControl(for combo: KeyCombo) -> AppControl? {
        let k = config.keybinds
        if k.forceQuit.contains(combo) { return .forceQuit }
        if k.quit.contains(combo) { return .quit }
        if k.restart.contains(combo) { return .restart }
        return nil
    }

    // MARK: Hotkeys and messages

    /// Gets the hidden panel ready for its next opening: searches, lays out and draws `mode` with nothing
    /// typed. Opening it then finds every row already drawn and only has to put the window on screen.
    func prewarm(_ mode: PanelMode) {
        guard !isVisible else { return }
        self.mode = mode
        setPlaceholder()
        if !query.isEmpty || !field.stringValue.isEmpty { field.stringValue = "" }
        query = ""
        results = mode.search("")
        selected = 0
        offset = 0
        scrollRemainder = 0
        overlay = .none
        statusText = ""
        refresh()
        // A hidden window lays out and draws nothing by itself, so it is told to.
        contentView?.layoutSubtreeIfNeeded()
        for row in rows where !row.isHidden { row.drawIfStale() }
    }

    /// Lays the panel out off screen without taking keyboard focus, for --snapshot: rendering it
    /// must never steal what the user is typing elsewhere.
    func preview(_ mode: PanelMode, query: String = "", actions: Bool = false, record: Bool = false) {
        self.mode = mode
        setPlaceholder()
        field.stringValue = query
        self.query = query
        results = mode.search(query)
        selected = 0
        offset = 0
        overlay = .none
        // As when presenting, a panel already this size keeps it, along with what is drawn in it.
        let target = NSRect(x: -20000, y: -20000, width: config.appearance.width, height: max(1, frame.height))
        if target != frame { setFrame(target, display: false) }
        if actions && !results.isEmpty { overlay = .actions }
        if record, let item = results.first, let target = item.hotkeyTarget {
            overlay = .recording(target, title: item.title)
            recordingHint = "Press a shortcut"
        }
        refresh()
        orderFrontRegardless()
    }

    /// Starts recording a hotkey for the selected item, as the set_hotkey keybind does.
    func recordHotkeyForSelected() { recordSelected() }

    /// Opens the actions menu for the selected item, as the actions keybind does.
    func openActions() {
        guard !results.isEmpty else { return }
        overlay = .actions
        menuSelected = 0
        refresh()
    }

    private func startRecording(_ target: HotkeyTarget, title: String) {
        overlay = .recording(target, title: title)
        onRecording(true)
        recordingHint = "Press a shortcut"
        showStatus("")
        refresh()
    }

    private func recordSelected() {
        guard selected < results.count else { return }
        let item = results[selected]
        guard let target = item.hotkeyTarget else { showStatus("\(item.title) can't have a hotkey"); return }
        startRecording(target, title: item.title)
    }

    private func finishRecording(_ message: String) {
        overlay = .none
        onRecording(false)
        showStatus(message)
        refresh()
    }

    /// Shows a message in the footer; it clears itself after a few seconds unless sticky.
    private func showStatus(_ text: String, sticky: Bool = false, accent: Bool = false) {
        statusClear?.cancel()
        statusText = text
        status.textColor = NSColor(accent ? config.appearance.accent : config.appearance.dimmed)
        layoutFooter(height: frame.height)
        guard !sticky, !text.isEmpty else { return }
        let clear = DispatchWorkItem { [weak self] in self?.statusText = "" }
        statusClear = clear
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: clear)
    }

    /// Places everything that moves when the results change: the footer, the menu and the window's height.
    private func layoutContents(shown: Int) {
        let a = config.appearance
        let typed = !query.isEmpty
        if placeholder.isHidden != typed { placeholder.isHidden = typed }
        // An expanded launcher keeps its full height so it doesn't jump while typing.
        let height = config.search.expanded || mode.showsDetail ? a.height
            : headerHeight + (shown > 0 ? Double(shown) * a.rowHeight + a.padding : 0) + footerHeight
        layoutFooter(height: height)
        layoutMenu(height: height)

        // Keep the top edge fixed while the panel grows and shrinks.
        let top = frame.maxY
        let target = NSRect(x: frame.minX, y: top - height, width: a.width, height: height)
        if target != frame {
            setFrame(target, display: true)
            invalidateShadow()
        }
    }

    private func refresh() {
        let a = config.appearance
        let shown = visibleCount
        let scale = backingScaleFactor, points = Self.iconPoints(config), space = pixelSpace
        // One column for the kind labels, as wide as the widest one showing, so key caps line up.
        var kindColumn: CGFloat = 0
        for i in 0..<shown {
            if let kind = results[offset + i].kind, !kind.standalone { kindColumn = max(kindColumn, style.kindWidth(kind.label)) }
        }
        var wanted: [RowContent] = []
        wanted.reserveCapacity(shown)
        let ownKindLimit = ((a.width - a.padding * 2) * 0.55).rounded()
        for i in 0..<shown {
            let item = results[offset + i]
            var content = RowContent(title: item.title, keys: item.shortcut ?? [], busy: item.busy)
            content.working = item.working
            if a.showIcons, let source = item.sourceIconPath {
                content.source = IconCache.shared.icon(for: source, points: points, scale: scale, space: space)
            }
            if a.showIcons, let badge = item.shortcutBadge, content.keys.count > 0 {
                content.badge = IconCache.shared.icon(for: badge, points: style.caps.capHeight, scale: scale, space: space)
            }
            if let kind = item.kind {
                content.kind = kind.label
                content.kindAccent = item.quit != nil && item.isRunning()
                content.kindWidth = kind.standalone ? min(style.kindWidth(kind.label), ownKindLimit) : kindColumn
            }
            if !a.showIcons {
                content.image = nil
            } else if let path = item.iconPath {
                content.image = IconCache.shared.icon(for: path, points: points, scale: scale, space: space)
            } else if let ready = item.image {
                content.image = pixels(of: ready)
            } else {
                content.image = item.symbol.flatMap(symbolImage(_:))
            }
            wanted.append(content)
        }
        if (0..<shown).contains(where: { rows[$0].content != wanted[$0] || rows[$0].frame.width != listWidth }) { place(wanted) }
        for (i, row) in rows.enumerated() where row.isHidden != (i >= shown) { row.isHidden = i >= shown }
        let selectedRow = selected - offset
        if selectedRow >= 0 && selectedRow < shown {
            let frame = rows[selectedRow].frame
            if selectionView.frame != frame { selectionView.frame = frame }
            if selectionView.isHidden { selectionView.isHidden = false }
        } else if !selectionView.isHidden {
            selectionView.isHidden = true
        }
        layoutContents(shown: shown)
        layoutDetail()
    }

    /// Puts the wanted contents on screen drawing as little as possible. A row already showing what a
    /// slot wants is moved there as it is, so scrolling by a row, or typing a letter that keeps most of
    /// the list, slides drawn rows about and draws only the new ones.
    private func place(_ wanted: [RowContent]) {
        var slots = [RowView?](repeating: nil, count: rows.count)
        var taken = [Bool](repeating: false, count: rows.count)
        for i in wanted.indices where rows[i].content == wanted[i] {
            slots[i] = rows[i]
            taken[i] = true
        }
        for i in wanted.indices where slots[i] == nil {
            guard let j = rows.indices.first(where: { !taken[$0] && rows[$0].content == wanted[i] }) else { continue }
            slots[i] = rows[j]
            taken[j] = true
        }
        // Whatever is left is drawn afresh, on the rows nothing claimed.
        var spare = rows.indices.lazy.filter { !taken[$0] }.makeIterator()
        for i in slots.indices where slots[i] == nil {
            guard let j = spare.next() else { break }
            slots[i] = rows[j]
            taken[j] = true
        }
        rows = slots.compactMap { $0 }
        let a = config.appearance
        for (i, row) in rows.enumerated() {
            let y = headerHeight + Double(i) * a.rowHeight
            if row.frame.minY != y { row.setFrameOrigin(NSPoint(x: a.padding, y: y)) }
            if row.frame.width != listWidth { row.setFrameSize(NSSize(width: listWidth, height: a.rowHeight)) }
            if i < wanted.count { row.show(wanted[i]) }
        }
    }

    private var visibleCount: Int { min(rows.count, max(0, results.count - offset)) }

    /// Width of the result rows: the whole panel, or the left part beside a detail pane.
    private var listWidth: CGFloat {
        let a = config.appearance
        return mode.showsDetail ? (a.width * 0.4).rounded() : a.width - a.padding * 2
    }

    /// Shows the selected item's detail beside the list, in modes that have one.
    private func layoutDetail() {
        guard mode.showsDetail, overlay == .none || overlay == .actions else { detailView.show(nil); return }
        let a = config.appearance
        let x = a.padding * 1.5 + listWidth
        let frame = NSRect(x: x, y: headerHeight, width: a.width - x, height: a.height - headerHeight - footerHeight)
        if detailView.frame != frame { detailView.frame = frame; detailView.show(nil) }
        detailView.show(selected < results.count ? results[selected].detail?() : nil)
    }

    /// How many rows fit below the search field within the configured height.
    private var rowCapacity: Int {
        let a = config.appearance
        return max(1, Int((a.height - headerHeight - footerHeight) / a.rowHeight))
    }

    /// Icon edge length in points, shared with the app delegate's preloading.
    static func iconPoints(_ config: Config) -> CGFloat { config.appearance.rowHeight * 0.75 }

    /// The color space rows are drawn in: the window's, so what they draw reaches the screen unconverted.
    var pixelSpace: CGColorSpace { colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)! }

    /// An SF Symbol if the text names one, otherwise the text itself drawn centered. Either is drawn once
    /// into pixels at the icon's size, so a row showing it copies them instead of filling the symbol's
    /// outline again.
    private func symbolImage(_ symbol: String) -> CGImage? {
        if let cached = symbolCache[symbol] { return cached }
        let size = Self.iconPoints(config)
        let color = NSColor(config.appearance.accent)
        let source: NSImage
        if let sf = NSImage(systemSymbolName: symbol, accessibilityDescription: symbol)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size * 0.7, weight: .regular)
                .applying(NSImage.SymbolConfiguration(paletteColors: [color]))) {
            source = sf
        } else {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont(descriptor: font.fontDescriptor, size: size * 0.75) ?? font, .foregroundColor: color,
            ]
            let text = NSAttributedString(string: symbol, attributes: attrs)
            source = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
                let t = text.size()
                text.draw(at: NSPoint(x: rect.midX - t.width / 2, y: rect.midY - t.height / 2))
                return true
            }
        }
        let image = rasterized(source, points: size)
        symbolCache[symbol] = image
        return image
    }

    /// A ready-made image as pixels; the image is kept with them so the same one is found again.
    private func pixels(of image: NSImage) -> CGImage? {
        if let hit = readyImages[ObjectIdentifier(image)] { return hit.pixels }
        guard let made = rasterized(image, points: Self.iconPoints(config)) else { return nil }
        if readyImages.count >= 256 { readyImages = [:] }
        readyImages[ObjectIdentifier(image)] = (image, made)
        return made
    }

    /// The image fitted to a square of `points`, keeping its proportions, as pixels for this window.
    private func rasterized(_ source: NSImage, points: CGFloat) -> CGImage? {
        let scale = backingScaleFactor, s = source.size
        guard s.width > 0, s.height > 0 else { return nil }
        return IconCache.bitmap(px: Int((points * scale).rounded()), space: pixelSpace) { ctx in
            ctx.scaleBy(x: scale, y: scale)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            let k = min(points / s.width, points / s.height)
            source.draw(in: NSRect(x: (points - s.width * k) / 2, y: (points - s.height * k) / 2, width: s.width * k, height: s.height * k))
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// Another screen has another scale and color space: what was drawn for the last one is made again.
    func windowDidChangeBackingProperties(_ notification: Notification) {
        symbolCache = [:]
        readyImages = [:]
        if contentView != nil { refresh() }
    }

    private func setPlaceholder() {
        let text = mode.placeholder.isEmpty ? config.appearance.placeholder : mode.placeholder
        if placeholder.stringValue != text { placeholder.stringValue = text }
    }

    // MARK: Showing

    /// Shows the panel in `mode`, starting with `query` typed (and selected, so typing replaces it).
    /// `selectQuery` false leaves the caret after a prefilled query instead, e.g. "brew install ".
    func present(_ mode: PanelMode, query: String = "", selectQuery: Bool = true) {
        self.mode = mode
        setPlaceholder()
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        // A panel got ready while hidden already has this text, and its editor is left alone.
        if self.query != query { field.stringValue = query }
        self.query = query
        results = mode.search(query)
        selected = 0
        offset = 0
        scrollRemainder = 0
        overlay = .none
        statusText = ""
        if let f = screen?.frame {
            // Same spot as Raycast: centered horizontally, top edge a fixed distance below the screen top.
            // Opening where it last was moves nothing, so the window keeps its size and its drawn contents.
            let top = f.maxY - config.appearance.topOffset, width = config.appearance.width
            let x = (f.midX - width / 2).rounded(), height = max(1, frame.height)
            let target = NSRect(x: x, y: top - height, width: width, height: height)
            if target != frame { setFrame(target, display: false) }
        }
        refresh()
        if !isVisible {
            let front = NSWorkspace.shared.frontmostApplication
            previousApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
            onVisibilityChange(true)
            watchApps(true)
        }
        makeKeyAndOrderFront(nil)
        makeFirstResponder(field)
        if selectQuery { field.currentEditor()?.selectAll(nil) }
        else { (field.currentEditor() as? NSTextView)?.selectedRange = NSRange(location: (query as NSString).length, length: 0) }
        (field.currentEditor() as? NSTextView)?.insertionPointColor = NSColor(config.appearance.foreground)
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                guard let self else { return e }
                return self.handle(e)
            }
        }
    }

    /// How many result rows have been drawn since launch, for --bench.
    static var rowsDrawn: Int { RowView.draws }

    /// Told when the panel opens (true) and closes (false).
    var onVisibilityChange: (Bool) -> Void = { _ in }

    /// Redraws while open when apps launch or quit, keeping running-app colors and Quit actions current.
    private func watchApps(_ on: Bool) {
        RunningApps.shared.onChange = on ? { [weak self] in if self?.isVisible == true { self?.refresh() } } : {}
    }

    /// True while a hotkey is being recorded, when every key press belongs to the recorder.
    var isRecordingHotkey: Bool { if case .recording = overlay { return true }; return false }

    /// The app that was in front when the panel opened; it gets keyboard focus back on close.
    private var previousApp: NSRunningApplication?

    /// Closes the panel. `restoreFocus` hands keyboard focus back to the app that was in front, so typing
    /// (or dictation) continues there; pass false when focus is deliberately moving elsewhere.
    func dismiss(restoreFocus: Bool = true) {
        let wasVisible = isVisible
        if isVisible { onVisibilityChange(false); watchApps(false) }
        if case .recording = overlay { onRecording(false) }
        overlay = .none
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        orderOut(nil)
        if wasVisible && restoreFocus, let app = previousApp { refocus(app) }
        previousApp = nil
    }

    /// Re-activates the app and makes its focused window key again. Raymarch's panel never activates
    /// Raymarch, so the app is usually still "active" but its window lost key status to the panel;
    /// Accessibility is what reliably gives it back, with plain activation as the fallback.
    private func refocus(_ app: NSRunningApplication) {
        DispatchQueue.main.async { [weak self] in
            // The panel reopened (e.g. switching modes) or the app quit: leave focus alone.
            guard self?.isVisible != true, !app.isTerminated else { return }
            app.activate(options: [])
            guard AXIsProcessTrusted() else { return }
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetAttributeValue(ax, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            var window: CFTypeRef?
            if AXUIElementCopyAttributeValue(ax, kAXFocusedWindowAttribute as CFString, &window) == .success,
               let window, CFGetTypeID(window) == AXUIElementGetTypeID() {
                let w = window as! AXUIElement
                AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(w, kAXRaiseAction as CFString)
            }
        }
    }

    // Another window took key (a click elsewhere, a window manager switch): focus is already moving.
    func windowDidResignKey(_ notification: Notification) { dismiss(restoreFocus: false) }

    // MARK: Input

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard isKeyWindow else { return event }
        let combo = KeyCombo(keyCode: event.keyCode, modifiers: Modifiers(event.modifierFlags))
        let k = config.keybinds
        switch overlay {
        case .actions:
            let entries = menuEntries
            if k.next.contains(combo) { menuSelected = (menuSelected + 1) % max(1, entries.count); refresh() }
            else if k.previous.contains(combo) { menuSelected = (menuSelected - 1 + entries.count) % max(1, entries.count); refresh() }
            else if k.launch.contains(combo), menuSelected < entries.count { entries[menuSelected].run() }
            else if k.setHotkey.contains(combo) { recordSelected() }
            else if let how = appControl(for: combo) { control(how) }
            else if k.close.contains(combo) || k.actions.contains(combo) { overlay = .none; refresh() }
            return nil
        case .recording(let target, let title):
            if k.close.contains(combo) { finishRecording("Cancelled") }
            else if combo.modifiers.isEmpty && !combo.isFunctionKey { recordingHint = "Add a modifier: ⌃ ⌥ ⇧ ⌘"; _ = title; refresh() }
            else if combo.configString == nil { recordingHint = "That key can't be used"; refresh() }
            else { finishRecording(onSetHotkey(target, combo)) }
            return nil
        case .none:
            break
        }
        if k.actions.contains(combo) {
            guard !results.isEmpty else { return nil }
            overlay = .actions
            menuSelected = 0
            refresh()
        }
        else if k.setHotkey.contains(combo) { recordSelected() }
        else if let how = appControl(for: combo), selected < results.count, results[selected].quit != nil {
            control(how)
        }
        else if k.zoomIn.contains(combo) { setZoom(1) }
        else if k.zoomOut.contains(combo) { setZoom(-1) }
        else if k.zoomReset.contains(combo) { setZoom(0) }
        else if k.scrollUp.contains(combo) { scrollThird(-1) }
        else if k.scrollDown.contains(combo) { scrollThird(1) }
        else if k.next.contains(combo) { move(1) }
        else if k.previous.contains(combo) { move(-1) }
        else if k.launch.contains(combo) { launchSelected() }
        else if k.close.contains(combo) { if let back = mode.onClose { back() } else { dismiss() } }
        else { return event }
        return nil
    }

    /// Moves the selection as the next and previous keybinds do.
    func moveSelection(_ delta: Int) { move(delta) }

    private func move(_ delta: Int) {
        guard !results.isEmpty else { return }
        selected = (selected + delta + results.count) % results.count
        if selected < offset { offset = selected }
        if selected >= offset + rows.count { offset = selected - rows.count + 1 }
        refresh()
    }

    /// Moves the list and the selection together by a third of the rows on screen, like vim's ctrl-u and
    /// ctrl-d; stops at the first and last entries instead of wrapping.
    private func scrollThird(_ direction: Int) {
        guard !results.isEmpty else { return }
        let step = max(1, rows.count / 3) * direction
        offset = min(max(0, results.count - rows.count), max(0, offset + step))
        selected = min(results.count - 1, max(0, selected + step))
        if selected < offset { offset = selected }
        if selected >= offset + rows.count { offset = selected - rows.count + 1 }
        refresh()
    }

    /// Scrolls the list by whole rows, stopping at the first and last entries.
    /// The selection stays on screen, so scrolling past it drags it along.
    override func scrollWheel(with event: NSEvent) {
        let maxOffset = max(0, results.count - rows.count)
        guard maxOffset > 0 else { return }
        let rowsMoved: Int
        if event.hasPreciseScrollingDeltas {
            scrollRemainder -= event.scrollingDeltaY
            let step = config.appearance.rowHeight
            rowsMoved = Int(scrollRemainder / step)
            scrollRemainder -= CGFloat(rowsMoved) * step
        } else {
            rowsMoved = event.scrollingDeltaY > 0 ? -1 : event.scrollingDeltaY < 0 ? 1 : 0
        }
        guard rowsMoved != 0 else { return }
        let newOffset = min(maxOffset, max(0, offset + rowsMoved))
        if newOffset == offset { scrollRemainder = 0; return }
        offset = newOffset
        selected = min(max(selected, offset), offset + rows.count - 1)
        refresh()
    }

    /// Clicking a row runs it.
    override func mouseDown(with event: NSEvent) {
        guard let root = contentView else { return super.mouseDown(with: event) }
        let point = root.convert(event.locationInWindow, from: nil)
        if overlay == .actions {
            let inMenu = actionsMenuView.convert(event.locationInWindow, from: nil)
            if let i = menuRows.indices.first(where: { !menuRows[$0].isHidden && menuRows[$0].frame.contains(inMenu) }) {
                let entries = menuEntries
                if i < entries.count { entries[i].run() }
            } else {
                overlay = .none
                refresh()
            }
            return
        }
        if case .recording = overlay { return }
        if footer.frame.contains(point) {
            let p = footer.convert(event.locationInWindow, from: nil)
            if !backLabel.isHidden, backKeys.frame.union(backLabel.frame).contains(p), let back = mode.onClose {
                back()
                return
            }
            if let hint = footerHints.first(where: { $0.label.frame.union($0.keys.frame).contains(p) }) {
                hint.run()
                return
            }
        }
        if footer.frame.contains(point), actionsLabel.frame.union(actionsKeys.frame).contains(footer.convert(event.locationInWindow, from: nil)) {
            guard !results.isEmpty else { return }
            overlay = .actions
            menuSelected = 0
            refresh()
            return
        }
        guard let i = rows.indices.first(where: { !rows[$0].isHidden && rows[$0].frame.contains(point) }) else {
            return super.mouseDown(with: event)
        }
        selected = offset + i
        launchSelected()
    }

    private func launchSelected() {
        guard selected < results.count else { return }
        let item = results[selected]
        if item.keepsOpen { item.action(); return }
        dismiss(restoreFocus: item.restoresFocus)
        item.action()
    }

    /// Re-runs the search for the current text in place, keeping the selection, e.g. when a status changes.
    func updateResults() {
        guard isVisible, overlay == .none else { return }
        let keep = selected
        query = field.stringValue
        results = mode.search(query)
        selected = min(keep, max(0, results.count - 1))
        refresh()
    }

    /// Re-runs the search for the current text keeping the selection where possible, e.g. after a config reload.
    func reloadResults() {
        let keep = selected
        query = field.stringValue
        results = mode.search(query)
        selected = min(keep, max(0, results.count - 1))
        offset = min(offset, selected)
        refresh()
        makeFirstResponder(field)
        (field.currentEditor() as? NSTextView)?.insertionPointColor = NSColor(config.appearance.foreground)
    }

    func controlTextDidChange(_ obj: Notification) { requery() }

    /// Re-runs the search for the current text, e.g. after typing or a rescan.
    /// Replaces the search text and searches again, e.g. clearing a brew command once it starts.
    func setQuery(_ query: String) {
        field.stringValue = query
        requery()
    }

    func requery() {
        query = field.stringValue
        results = mode.search(query)
        selected = 0
        offset = 0
        refresh()
    }
}
