import AppKit
import RaymarchCore

/// The selected item's preview above a table of information, beside the list. Coordinates are flipped.
final class DetailView: FlippedView {
    private let divider = NSView()
    private let text = NSTextField(wrappingLabelWithString: "")
    private let terminal = NSTextField(labelWithString: "")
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
        terminal.font = NSFont.monospacedSystemFont(ofSize: (a.fontSize * 0.7).rounded(), weight: .regular)
        terminal.textColor = NSColor(a.foreground)
        terminal.lineBreakMode = .byClipping
        terminal.cell?.wraps = false
        terminal.maximumNumberOfLines = 0
        [divider, text, terminal, image, heading].forEach(addSubview)
    }

    func show(_ detail: PanelDetail?) {
        guard detail?.id != shown || detail == nil else { return }
        shown = detail?.id
        guard let detail else { isHidden = true; return }
        isHidden = false
        let pad = a.padding, width = bounds.width, rowH = (a.rowHeight * 0.9).rounded()
        divider.frame = NSRect(x: 0, y: 0, width: 1, height: bounds.height)
        // No list beside it to divide from when it fills the panel.
        divider.isHidden = frame.minX < 1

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
        case .terminal(let s):
            image.isHidden = true
            image.image = nil
            text.isHidden = true
            terminal.isHidden = false
            var lines = TerminalText.parse(s)
            while let last = lines.last, last.allSatisfy({ $0.text.allSatisfy(\.isWhitespace) }) { lines.removeLast() }
            let f = terminalFont(lines, width: area.width)
            terminal.font = f
            let lineH = ceil(f.ascender - f.descender + f.leading)
            terminal.attributedStringValue = styled(lines.suffix(max(1, Int(area.height / lineH) - 1)), font: f)
            let h = min(area.height, ceil(terminal.intrinsicContentSize.height))
            terminal.frame = NSRect(x: area.minX, y: area.maxY - h, width: area.width, height: h)
        case .text(let s):
            image.isHidden = true
            image.image = nil
            terminal.isHidden = true
            text.isHidden = false
            text.stringValue = String(s.prefix(4000))
            let lineH = ceil((text.font?.ascender ?? 10) - (text.font?.descender ?? 0) + (text.font?.leading ?? 0)) + 1
            text.maximumNumberOfLines = max(1, Int(area.height / lineH))
            let fit = text.sizeThatFits(NSSize(width: area.width, height: .greatestFiniteMagnitude))
            text.frame = NSRect(x: area.minX, y: area.minY, width: area.width, height: min(area.height, ceil(fit.height)))
        case .image(let url):
            text.isHidden = true
            terminal.isHidden = true
            image.isHidden = false
            image.image = NSImage(contentsOf: url)
            image.frame = area
        }
    }

    /// The terminal font: with terminal_fit, sized so the widest line fills the width, no smaller than
    /// the default and no bigger than font_size.
    private func terminalFont(_ lines: [[TerminalText.Run]], width: CGFloat) -> NSFont {
        let base = (a.fontSize * 0.7).rounded()
        let plain = NSFont.monospacedSystemFont(ofSize: base, weight: .regular)
        guard a.terminalFit else { return plain }
        let cols = lines.map { line in
            String(line.map(\.text).joined().reversed().drop(while: \.isWhitespace).reversed()).count
        }.max() ?? 0
        guard cols > 0 else { return plain }
        let advance = ("M" as NSString).size(withAttributes: [.font: plain]).width
        let size = (base * width * 0.98 / (CGFloat(cols) * advance) * 2).rounded(.down) / 2
        return NSFont.monospacedSystemFont(ofSize: min(max(base, size), max(base, a.fontSize)), weight: .regular)
    }

    /// Terminal lines in their colors and styles; the default colors are the panel's.
    private func styled(_ lines: ArraySlice<[TerminalText.Run]>, font: NSFont) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byClipping
        let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        let italic = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
        func color(_ c: TerminalText.Color) -> NSColor {
            let v = c.components
            return NSColor(srgbRed: CGFloat(v.r) / 255, green: CGFloat(v.g) / 255, blue: CGFloat(v.b) / 255, alpha: 1)
        }
        for (n, line) in lines.enumerated() {
            if n > 0 { out.append(NSAttributedString(string: "\n", attributes: [.font: font, .paragraphStyle: para])) }
            for run in line {
                let st = run.style
                var fg = st.foreground.map(color) ?? NSColor(a.foreground)
                var bg = st.background.map(color)
                if st.inverse { (fg, bg) = (bg ?? NSColor(a.background), fg) }
                if st.dim { fg = fg.withAlphaComponent(0.55) }
                var attrs: [NSAttributedString.Key: Any] = [
                    .font: st.bold ? bold : st.italic ? italic : font, .foregroundColor: fg, .paragraphStyle: para,
                ]
                if let bg { attrs[.backgroundColor] = bg }
                if st.underline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
                if st.strike { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                out.append(NSAttributedString(string: run.text, attributes: attrs))
            }
        }
        return out
    }
}
