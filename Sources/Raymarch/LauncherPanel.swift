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

private final class ResultRow: FlippedView {
    let icon = NSImageView()
    let label = NSTextField(labelWithString: "")
    /// Right-aligned kind, e.g. "Application" or "Command".
    let kind = NSTextField(labelWithString: "")
    /// A shortcut that opens the item elsewhere, left of the kind.
    let shortcut = KeycapsView()
}

/// Keys drawn as small outlined caps, e.g. [⌥] [A].
private final class KeycapsView: NSView {
    var keys: [String] = [] { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var font = NSFont.systemFont(ofSize: 11) { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var textColor = NSColor.labelColor
    var borderColor = NSColor.separatorColor

    private let gap: CGFloat = 4, inset: CGFloat = 5, minWidth: CGFloat = 18

    private var attrs: [NSAttributedString.Key: Any] { [.font: font, .foregroundColor: textColor] }
    private var capHeight: CGFloat { ceil(font.ascender - font.descender) + 4 }
    private func capWidth(_ k: String) -> CGFloat {
        max(minWidth, ceil((k as NSString).size(withAttributes: attrs).width) + inset * 2)
    }

    override var intrinsicContentSize: NSSize {
        guard !keys.isEmpty else { return .zero }
        let w = keys.map(capWidth).reduce(0, +) + gap * CGFloat(keys.count - 1)
        return NSSize(width: w, height: capHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        var x: CGFloat = 0
        let h = capHeight, y = (bounds.height - h) / 2
        for k in keys {
            let w = capWidth(k)
            let cap = NSRect(x: x, y: y, width: w, height: h).insetBy(dx: 0.5, dy: 0.5)
            let path = NSBezierPath(roundedRect: cap, xRadius: 4, yRadius: 4)
            borderColor.setStroke()
            path.lineWidth = 1
            path.stroke()
            let size = (k as NSString).size(withAttributes: attrs)
            (k as NSString).draw(at: NSPoint(x: cap.midX - size.width / 2, y: cap.midY - size.height / 2),
                                 withAttributes: attrs)
            x += w + gap
        }
    }
}

/// What sort of thing a result is, shown on the right of its row.
/// Each new source of results (files, snippets, extensions…) adds a constant here.
struct ItemKind: Hashable {
    let label: String

    static let application = ItemKind(label: "Application")
    static let command = ItemKind(label: "Command")
    static let color = ItemKind(label: "Color")
    static let definition = ItemKind(label: "Definition")
    static let synonyms = ItemKind(label: "Synonyms")
    static let origin = ItemKind(label: "Origin")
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
    /// Run without closing the panel, e.g. for commands whose effect you want to see in place.
    var keepsOpen = false
    let action: () -> Void
}

/// What the panel is currently searching, e.g. apps or clipboard history.
struct PanelMode {
    let name: String
    let placeholder: String
    /// Called with the query on open (empty), on every edit and on requery.
    let search: (String) -> [PanelItem]
    /// What the close keybind does; nil closes the panel. Sub-views use it to go back to the root.
    var onClose: (() -> Void)? = nil
}

final class LauncherPanel: NSPanel, NSTextFieldDelegate, NSWindowDelegate {
    private(set) var mode = PanelMode(name: "", placeholder: "", search: { _ in [] })

    private var config: Config
    private var font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
    private let field = NSTextField()
    private var rows: [ResultRow] = []
    private var results: [PanelItem] = []
    private var selected = 0
    /// Index of the first result shown; the visible rows are a window onto `results`.
    private var offset = 0
    private var keyMonitor: Any?
    /// Trackpad scroll distance not yet turned into whole rows.
    private var scrollRemainder: CGFloat = 0
    private var symbolCache: [String: NSImage] = [:]

    init(config: Config) {
        self.config = config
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
        self.config = config
        symbolCache = [:]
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
        field.font = font
        field.textColor = NSColor(a.foreground)
        field.cell?.usesSingleLineMode = true
        field.cell?.lineBreakMode = .byTruncatingTail
        setPlaceholder()
        root.addSubview(field)

        rows = (0..<rowCapacity).map { _ in
            let row = ResultRow()
            row.wantsLayer = true
            row.layer?.cornerRadius = min(8, a.cornerRadius)
            row.label.font = font
            row.label.textColor = NSColor(a.foreground)
            row.label.lineBreakMode = .byTruncatingTail
            row.kind.font = NSFont(descriptor: font.fontDescriptor, size: a.fontSize * 0.8) ?? font
            row.kind.textColor = NSColor(a.dimmed)
            row.kind.alignment = .right
            row.shortcut.font = NSFont(descriptor: font.fontDescriptor, size: a.fontSize * 0.7) ?? font
            row.shortcut.textColor = NSColor(a.foreground)
            row.shortcut.borderColor = NSColor(a.dimmed)
            row.icon.imageScaling = .scaleProportionallyUpOrDown
            row.addSubview(row.icon)
            row.addSubview(row.label)
            row.addSubview(row.kind)
            row.addSubview(row.shortcut)
            root.addSubview(row)
            return row
        }
        contentView = root
        refresh()
    }

    private func layoutContents() {
        let a = config.appearance
        let pad = a.padding
        let fieldHeight = ceil(field.intrinsicContentSize.height)
        let headerHeight = max(a.rowHeight, fieldHeight) + pad * 2
        var height = headerHeight

        field.frame = NSRect(x: pad * 1.5, y: (headerHeight - fieldHeight) / 2,
                             width: a.width - pad * 3, height: fieldHeight)

        let shown = visibleCount
        for (i, row) in rows.enumerated() {
            row.isHidden = i >= shown
            guard i < shown else { continue }
            row.frame = NSRect(x: pad, y: headerHeight + Double(i) * a.rowHeight,
                               width: a.width - pad * 2, height: a.rowHeight)
            let iconSize = Self.iconPoints(config)
            row.icon.frame = NSRect(x: pad / 2, y: (a.rowHeight - iconSize) / 2, width: iconSize, height: iconSize)
            let labelX = row.icon.isHidden ? pad / 2 : pad + iconSize
            let kindSize = row.kind.isHidden ? .zero : row.kind.intrinsicContentSize
            let kindW = ceil(kindSize.width)
            row.kind.frame = NSRect(x: row.frame.width - pad - kindW, y: (a.rowHeight - ceil(kindSize.height)) / 2,
                                    width: kindW, height: ceil(kindSize.height))
            let rightEdge = row.kind.isHidden ? row.frame.width - pad / 2 : row.kind.frame.minX - pad * 2
            let shortcutSize = row.shortcut.isHidden ? .zero : row.shortcut.intrinsicContentSize
            let shortcutW = ceil(shortcutSize.width)
            row.shortcut.frame = NSRect(x: rightEdge - shortcutW, y: (a.rowHeight - ceil(shortcutSize.height)) / 2,
                                        width: shortcutW, height: ceil(shortcutSize.height))
            let labelH = ceil(row.label.intrinsicContentSize.height)
            let labelRight = row.shortcut.isHidden
                ? (row.kind.isHidden ? row.frame.width - pad / 2 : row.kind.frame.minX - pad)
                : row.shortcut.frame.minX - pad
            row.label.frame = NSRect(x: labelX, y: (a.rowHeight - labelH) / 2,
                                     width: max(0, labelRight - labelX), height: labelH)
        }
        // An expanded launcher keeps its full height so it doesn't jump while typing.
        if config.search.expanded { height = a.height }
        else if shown > 0 { height += Double(shown) * a.rowHeight + pad }

        // Keep the top edge fixed while the panel grows and shrinks.
        let top = frame.maxY
        setFrame(NSRect(x: frame.minX, y: top - height, width: a.width, height: height), display: true)
        invalidateShadow()
    }

    private func refresh() {
        let a = config.appearance
        for (i, row) in rows.enumerated() where i < visibleCount {
            let index = offset + i
            let item = results[index]
            row.label.stringValue = item.title
            row.kind.stringValue = item.kind?.label ?? ""
            row.kind.isHidden = item.kind == nil
            row.shortcut.keys = item.shortcut ?? []
            row.shortcut.isHidden = item.shortcut?.isEmpty ?? true
            if !a.showIcons {
                row.icon.image = nil
            } else if let path = item.iconPath {
                row.icon.image = icon(for: path)
            } else if let image = item.image {
                row.icon.image = image
            } else {
                row.icon.image = item.symbol.map(symbolImage(_:))
            }
            row.icon.isHidden = row.icon.image == nil
            row.layer?.backgroundColor = index == selected ? NSColor(a.selection).cgColor : NSColor.clear.cgColor
        }
        layoutContents()
    }

    private var visibleCount: Int { min(rows.count, max(0, results.count - offset)) }

    /// How many rows fit below the search field within the configured height.
    private var rowCapacity: Int {
        let a = config.appearance
        let header = max(a.rowHeight, ceil(field.intrinsicContentSize.height)) + a.padding * 2
        return max(1, Int((a.height - header - a.padding) / a.rowHeight))
    }

    /// Icon edge length in points, shared with the app delegate's preloading.
    static func iconPoints(_ config: Config) -> CGFloat { config.appearance.rowHeight * 0.75 }

    private func icon(for path: String) -> NSImage {
        IconCache.shared.icon(for: path, points: Self.iconPoints(config), scale: backingScaleFactor)
    }

    /// An SF Symbol if the text names one, otherwise the text itself drawn centered.
    private func symbolImage(_ symbol: String) -> NSImage {
        if let cached = symbolCache[symbol] { return cached }
        let size = Self.iconPoints(config)
        let color = NSColor(config.appearance.accent)
        let image: NSImage
        if let sf = NSImage(systemSymbolName: symbol, accessibilityDescription: symbol)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size * 0.7, weight: .regular)
                .applying(NSImage.SymbolConfiguration(paletteColors: [color]))) {
            image = sf
        } else {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont(descriptor: font.fontDescriptor, size: size * 0.75) ?? font, .foregroundColor: color,
            ]
            let text = NSAttributedString(string: symbol, attributes: attrs)
            image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
                let t = text.size()
                text.draw(at: NSPoint(x: rect.midX - t.width / 2, y: rect.midY - t.height / 2))
                return true
            }
        }
        symbolCache[symbol] = image
        return image
    }

    private func setPlaceholder() {
        let text = mode.placeholder.isEmpty ? config.appearance.placeholder : mode.placeholder
        field.placeholderAttributedString = NSAttributedString(
            string: text, attributes: [.foregroundColor: NSColor(config.appearance.dimmed), .font: font])
    }

    // MARK: Showing

    func present(_ mode: PanelMode) {
        self.mode = mode
        setPlaceholder()
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        field.stringValue = ""
        results = mode.search("")
        selected = 0
        offset = 0
        scrollRemainder = 0
        if let f = screen?.frame {
            // Same spot as Raycast: centered horizontally, top edge a fixed distance below the screen top.
            let top = f.maxY - config.appearance.topOffset
            setFrame(NSRect(x: (f.midX - config.appearance.width / 2).rounded(), y: top - 1,
                            width: config.appearance.width, height: 1), display: false)
        }
        refresh()
        if !isVisible { onVisibilityChange(true) }
        makeKeyAndOrderFront(nil)
        makeFirstResponder(field)
        (field.currentEditor() as? NSTextView)?.insertionPointColor = NSColor(config.appearance.foreground)
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                guard let self else { return e }
                return self.handle(e)
            }
        }
    }

    /// Told when the panel opens (true) and closes (false).
    var onVisibilityChange: (Bool) -> Void = { _ in }

    func dismiss() {
        if isVisible { onVisibilityChange(false) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) { dismiss() }

    // MARK: Input

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard isKeyWindow else { return event }
        let combo = KeyCombo(keyCode: event.keyCode, modifiers: Modifiers(event.modifierFlags))
        let k = config.keybinds
        if k.next.contains(combo) { move(1) }
        else if k.previous.contains(combo) { move(-1) }
        else if k.launch.contains(combo) { launchSelected() }
        else if k.close.contains(combo) { if let back = mode.onClose { back() } else { dismiss() } }
        else { return event }
        return nil
    }

    private func move(_ delta: Int) {
        guard !results.isEmpty else { return }
        selected = (selected + delta + results.count) % results.count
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
        dismiss()
        item.action()
    }

    /// Re-runs the search for the current text keeping the selection where possible, e.g. after a config reload.
    func reloadResults() {
        let keep = selected
        results = mode.search(field.stringValue)
        selected = min(keep, max(0, results.count - 1))
        offset = min(offset, selected)
        refresh()
        makeFirstResponder(field)
        (field.currentEditor() as? NSTextView)?.insertionPointColor = NSColor(config.appearance.foreground)
    }

    func controlTextDidChange(_ obj: Notification) { requery() }

    /// Re-runs the search for the current text, e.g. after typing or a rescan.
    func requery() {
        results = mode.search(field.stringValue)
        selected = 0
        offset = 0
        refresh()
    }
}