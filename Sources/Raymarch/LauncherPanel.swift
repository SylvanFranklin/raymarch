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
    /// The kind is a status sized on its own (ItemKind.standalone).
    var kindStandalone = false
    /// Shown in place of the icon while the item is busy, e.g. a brew install in progress.
    let spinner: NSProgressIndicator = {
        let s = NSProgressIndicator()
        s.style = .spinning
        s.controlSize = .small
        s.isDisplayedWhenStopped = false
        return s
    }()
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
        if let image = symbol(for: k) { return max(minWidth, ceil(fitted(image).width) + inset * 2) }
        return max(minWidth, ceil((k as NSString).size(withAttributes: attrs).width) + inset * 2)
    }

    /// Keys drawn as an SF Symbol instead of text: Hyper (⌃⌥⇧⌘) is a filled diamond, and shift uses
    /// the larger shift arrow, since the font's ⇧ glyph is small and hard to read.
    private func symbol(for key: String) -> NSImage? {
        let name: String, scale: CGFloat, weight: NSFont.Weight
        switch key.lowercased() {
        case "hyper": (name, scale, weight) = ("diamond.fill", 0.85, .regular)
        case "⇧": (name, scale, weight) = ("shift", 1.0, .semibold)
        default: return nil
        }
        return NSImage(systemSymbolName: name, accessibilityDescription: key)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: font.pointSize * scale, weight: weight)
                .applying(NSImage.SymbolConfiguration(paletteColors: [textColor])))
    }

    /// The symbol's size, shrunk if needed to leave a 3pt margin inside its cap.
    private func fitted(_ image: NSImage) -> NSSize {
        let room = capHeight - 6, s = image.size
        return s.height > room ? NSSize(width: s.width * room / s.height, height: room) : s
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
            if let image = symbol(for: k) {
                let s = fitted(image)
                image.draw(in: NSRect(x: (cap.midX - s.width / 2).rounded(), y: (cap.midY - s.height / 2).rounded(),
                                      width: s.width, height: s.height))
                x += w + gap
                continue
            }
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
    /// A one-off message such as a brew status: sized on its own rather than widening the shared kind column.
    var standalone = false

    static let application = ItemKind(label: "Application")
    static let command = ItemKind(label: "Command")
    static let color = ItemKind(label: "Color")
    static let definition = ItemKind(label: "Definition")
    static let synonyms = ItemKind(label: "Synonyms")
    static let origin = ItemKind(label: "Origin")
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
    let action: () -> Void
}

/// What to do to a running app.
enum AppControl { case quit, forceQuit, restart }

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
    /// Drawn behind the empty field instead of its own placeholder, which AppKit lays out with the
    /// default font's line metrics and so clips the top of larger fonts.
    private let placeholder = NSTextField(labelWithString: "")
    private var rows: [ResultRow] = []
    private var results: [PanelItem] = []
    private var selected = 0
    /// Index of the first result shown; the visible rows are a window onto `results`.
    private var offset = 0
    private var keyMonitor: Any?
    /// Trackpad scroll distance not yet turned into whole rows.
    private var scrollRemainder: CGFloat = 0
    private var symbolCache: [String: NSImage] = [:]
    /// Text metrics measured once per build rather than on every keystroke: the search field's and a
    /// row label's height, and each kind label's size.
    private var fieldHeight: CGFloat = 0
    private var rowLabelHeight: CGFloat = 0
    private var kindSizes: [String: NSSize] = [:]
    /// What the footer hints were last laid out for; while it holds, their views are reused.
    private var footerHintsKey: String?
    private var footerHintsRight: CGFloat = 0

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
    private let actionsKeys = KeycapsView()
    /// Commands from the actions menu shown in the footer, left of "Actions", as many as fit.
    private var footerHints: [(label: NSTextField, keys: KeycapsView, run: () -> Void)] = []
    private let actionsMenuView = FlippedView()
    private var menuRows: [ResultRow] = []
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
        kindSizes = [:]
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

        rows = (0..<rowCapacity).map { _ in
            let row = ResultRow()
            row.wantsLayer = true
            row.layer?.cornerRadius = min(8, a.cornerRadius)
            row.label.font = font
            row.label.textColor = NSColor(a.foreground)
            row.label.lineBreakMode = .byTruncatingTail
            row.kind.font = NSFont(descriptor: font.fontDescriptor, size: a.fontSize * 0.8) ?? font
            row.kind.textColor = NSColor(a.dimmed)
            row.kind.alignment = .left
            row.kind.lineBreakMode = .byTruncatingTail
            row.shortcut.font = NSFont(descriptor: font.fontDescriptor, size: a.fontSize * 0.7) ?? font
            row.shortcut.textColor = NSColor(a.foreground)
            row.shortcut.borderColor = NSColor(a.dimmed)
            row.icon.imageScaling = .scaleProportionallyUpOrDown
            row.addSubview(row.icon)
            row.addSubview(row.label)
            row.addSubview(row.kind)
            row.addSubview(row.shortcut)
            let bg = a.background
            row.spinner.appearance = NSAppearance(named: 0.299 * bg.r + 0.587 * bg.g + 0.114 * bg.b < 0.5 ? .darkAqua : .aqua)
            row.addSubview(row.spinner)
            root.addSubview(row)
            return row
        }
        buildFooter(in: root, font: font)
        buildMenu(in: root, font: font)
        contentView = root
        refresh()
    }

    /// Height of one line of text in `font`, as a label lays it out.
    private static func lineHeight(_ font: NSFont) -> CGFloat {
        let probe = NSTextField(labelWithString: "Ag")
        probe.font = font
        return ceil(probe.intrinsicContentSize.height)
    }

    private func kindSize(_ row: ResultRow) -> NSSize {
        let text = row.kind.stringValue
        if let s = kindSizes[text] { return s }
        let s = row.kind.intrinsicContentSize
        kindSizes[text] = s
        return s
    }

    private func smallFont(_ scale: CGFloat) -> NSFont {
        NSFont(descriptor: font.fontDescriptor, size: config.appearance.fontSize * scale) ?? font
    }

    private func buildFooter(in root: NSView, font: NSFont) {
        let a = config.appearance
        footer.subviews.forEach { $0.removeFromSuperview() }
        footerHints = []
        footerHintsKey = nil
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
        for v in [footerLine, status, actionsLabel, actionsKeys] { footer.addSubview(v) }
        footer.isHidden = !a.footer
        root.addSubview(footer)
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
            let row = ResultRow()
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

    private var footerHeight: CGFloat {
        guard config.appearance.footer else { return 0 }
        let content = max(ceil(actionsKeys.intrinsicContentSize.height), ceil(actionsLabel.intrinsicContentSize.height))
        return content + headerInset * 2
    }

    private func layoutFooter(height: CGFloat) {
        let a = config.appearance, pad = a.padding, fh = footerHeight
        guard a.footer else { return }
        footer.frame = NSRect(x: 0, y: height - fh, width: a.width, height: fh)
        footerLine.frame = NSRect(x: 0, y: 0, width: a.width, height: 1)
        let keys = actionsKeys.intrinsicContentSize
        actionsKeys.frame = NSRect(x: a.width - pad * 1.5 - ceil(keys.width), y: ((fh - keys.height) / 2).rounded(),
                                   width: ceil(keys.width), height: ceil(keys.height))
        let label = actionsLabel.intrinsicContentSize
        actionsLabel.frame = NSRect(x: actionsKeys.frame.minX - pad - ceil(label.width), y: ((fh - label.height) / 2).rounded(),
                                    width: ceil(label.width), height: ceil(label.height))
        // Menu commands, laid out right to left before "Actions" in menu order, while they fit. A status
        // message keeps the room it needs (up to half the footer); it truncates past that.
        let statusWidth = status.stringValue.isEmpty ? 0 : min(ceil(status.intrinsicContentSize.width), a.width / 2)
        let leftLimit = pad * 1.5 + (statusWidth > 0 ? statusWidth + pad * 2 : 0)
        let entries = overlay == .none ? menuEntries : []
        let available = actionsLabel.frame.minX - pad * 2 - leftLimit
        // Moving the selection mostly leaves the same hints in the same room: keep their views, take the new actions.
        let shownEntries = entries.filter(\.inFooter)
        let key = "\(fh) \(available) " + shownEntries.map { $0.title + "\u{1}" + $0.keys.joined() }.joined(separator: "\u{2}")
        if key == footerHintsKey {
            for i in footerHints.indices { footerHints[i].run = shownEntries[i].run }
            let sh = ceil(status.intrinsicContentSize.height)
            status.frame = NSRect(x: pad * 1.5, y: ((fh - sh) / 2).rounded(),
                                  width: max(0, footerHintsRight - pad * 1.5), height: sh)
            return
        }
        footerHints.forEach { $0.label.removeFromSuperview(); $0.keys.removeFromSuperview() }
        footerHints = []
        var groups: [(NSTextField, KeycapsView, CGFloat, () -> Void)] = []
        var used: CGFloat = 0
        for entry in shownEntries {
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
            footer.addSubview(label)
            footer.addSubview(caps)
            footerHints.insert((label, caps, run), at: 0)
            right = x - pad * 2
        }
        footerHintsKey = key
        footerHintsRight = right
        let sh = ceil(status.intrinsicContentSize.height)
        status.frame = NSRect(x: pad * 1.5, y: ((fh - sh) / 2).rounded(),
                              width: max(0, right - pad * 1.5), height: sh)
    }

    private func layoutMenu(height: CGFloat) {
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
            entries.append(MenuEntry(title: "Set Hotkey", keys: config.keybinds.setHotkey.first?.symbols ?? []) {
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
            entries.append(MenuEntry(title: "Quit", keys: config.keybinds.quit.first?.symbols ?? []) {
                [unowned self] in control(.quit)
            })
            entries.append(MenuEntry(title: "Force Quit", keys: config.keybinds.forceQuit.first?.symbols ?? []) {
                [unowned self] in control(.forceQuit)
            })
            entries.append(MenuEntry(title: "Restart", keys: config.keybinds.restart.first?.symbols ?? []) {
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

    /// Lays the panel out off screen without taking keyboard focus, for --snapshot: rendering it
    /// must never steal what the user is typing elsewhere.
    func preview(_ mode: PanelMode, query: String = "", actions: Bool = false, record: Bool = false) {
        self.mode = mode
        setPlaceholder()
        field.stringValue = query
        results = mode.search(query)
        selected = 0
        offset = 0
        overlay = .none
        setFrame(NSRect(x: -20000, y: -20000, width: config.appearance.width, height: 1), display: false)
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
        status.stringValue = text
        status.textColor = NSColor(accent ? config.appearance.accent : config.appearance.dimmed)
        layoutFooter(height: frame.height)
        guard !sticky, !text.isEmpty else { return }
        let clear = DispatchWorkItem { [weak self] in self?.status.stringValue = "" }
        statusClear = clear
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: clear)
    }

    private func layoutContents() {
        let a = config.appearance
        let pad = a.padding
        let headerHeight = self.headerHeight
        var height = headerHeight

        field.frame = NSRect(x: pad * 1.5, y: headerInset, width: a.width - pad * 3, height: fieldHeight)
        placeholder.frame = field.frame.insetBy(dx: 2, dy: 0)
        placeholder.isHidden = !field.stringValue.isEmpty

        let shown = visibleCount
        // One column for the kind labels, as wide as the widest one showing, so key caps line up.
        let kindColumn = rows.prefix(shown).filter { !$0.kind.isHidden && !$0.kindStandalone }
            .map { ceil(kindSize($0).width) }.max() ?? 0
        for (i, row) in rows.enumerated() {
            row.isHidden = i >= shown
            guard i < shown else { continue }
            row.frame = NSRect(x: pad, y: headerHeight + Double(i) * a.rowHeight,
                               width: a.width - pad * 2, height: a.rowHeight)
            let iconSize = Self.iconPoints(config)
            row.icon.frame = NSRect(x: pad / 2, y: (a.rowHeight - iconSize) / 2, width: iconSize, height: iconSize)
            row.spinner.frame = row.icon.frame.insetBy(dx: iconSize * 0.15, dy: iconSize * 0.15)
            // A spinner stands in for the icon, so it keeps the icon's room.
            let labelX = row.icon.isHidden && row.spinner.isHidden ? pad / 2 : pad + iconSize
            let kindSize = row.kind.isHidden ? .zero : kindSize(row)
            let kindW = row.kind.isHidden ? 0
                : row.kindStandalone ? min(ceil(kindSize.width), (row.frame.width * 0.55).rounded()) : kindColumn
            row.kind.frame = NSRect(x: row.frame.width - pad - kindW, y: (a.rowHeight - ceil(kindSize.height)) / 2,
                                    width: kindW, height: ceil(kindSize.height))
            let rightEdge = row.kind.isHidden ? row.frame.width - pad / 2 : row.kind.frame.minX - pad * 2
            let shortcutSize = row.shortcut.isHidden ? .zero : row.shortcut.intrinsicContentSize
            let shortcutW = ceil(shortcutSize.width)
            row.shortcut.frame = NSRect(x: rightEdge - shortcutW, y: (a.rowHeight - ceil(shortcutSize.height)) / 2,
                                        width: shortcutW, height: ceil(shortcutSize.height))
            let labelH = rowLabelHeight
            let labelRight = row.shortcut.isHidden
                ? (row.kind.isHidden ? row.frame.width - pad / 2 : row.kind.frame.minX - pad)
                : row.shortcut.frame.minX - pad
            row.label.frame = NSRect(x: labelX, y: (a.rowHeight - labelH) / 2,
                                     width: max(0, labelRight - labelX), height: labelH)
        }
        // An expanded launcher keeps its full height so it doesn't jump while typing.
        if config.search.expanded { height = a.height }
        else { height += (shown > 0 ? Double(shown) * a.rowHeight + pad : 0) + footerHeight }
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
        for (i, row) in rows.enumerated() where i < visibleCount {
            let index = offset + i
            let item = results[index]
            if row.label.stringValue != item.title { row.label.stringValue = item.title }
            // Running apps show their kind ("Application") in the accent color.
            let running = item.quit != nil && item.isRunning()
            row.kind.textColor = NSColor(running ? a.accent : a.dimmed)
            let kindText = item.kind?.label ?? ""
            if row.kind.stringValue != kindText { row.kind.stringValue = kindText }
            row.kind.isHidden = item.kind == nil
            row.kindStandalone = item.kind?.standalone ?? false
            if row.shortcut.keys != item.shortcut ?? [] { row.shortcut.keys = item.shortcut ?? [] }
            row.shortcut.isHidden = item.shortcut?.isEmpty ?? true
            let image: NSImage?
            if !a.showIcons {
                image = nil
            } else if let path = item.iconPath {
                image = icon(for: path)
            } else if let ready = item.image {
                image = ready
            } else {
                image = item.symbol.map(symbolImage(_:))
            }
            if row.icon.image !== image { row.icon.image = image }
            row.icon.isHidden = row.icon.image == nil || item.busy
            row.spinner.isHidden = !item.busy
            if item.busy { row.spinner.startAnimation(nil) } else { row.spinner.stopAnimation(nil) }
            row.layer?.backgroundColor = index == selected ? NSColor(a.selection).cgColor : NSColor.clear.cgColor
        }
        layoutContents()
    }

    private var visibleCount: Int { min(rows.count, max(0, results.count - offset)) }

    /// How many rows fit below the search field within the configured height.
    private var rowCapacity: Int {
        let a = config.appearance
        return max(1, Int((a.height - headerHeight - footerHeight) / a.rowHeight))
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
        placeholder.stringValue = text
    }

    // MARK: Showing

    /// Shows the panel in `mode`, starting with `query` typed (and selected, so typing replaces it).
    /// `selectQuery` false leaves the caret after a prefilled query instead, e.g. "brew install ".
    func present(_ mode: PanelMode, query: String = "", selectQuery: Bool = true) {
        self.mode = mode
        setPlaceholder()
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        field.stringValue = query
        results = mode.search(query)
        selected = 0
        offset = 0
        scrollRemainder = 0
        overlay = .none
        status.stringValue = ""
        if let f = screen?.frame {
            // Same spot as Raycast: centered horizontally, top edge a fixed distance below the screen top.
            let top = f.maxY - config.appearance.topOffset
            setFrame(NSRect(x: (f.midX - config.appearance.width / 2).rounded(), y: top - 1,
                            width: config.appearance.width, height: 1), display: false)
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
        results = mode.search(field.stringValue)
        selected = min(keep, max(0, results.count - 1))
        refresh()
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
    /// Replaces the search text and searches again, e.g. clearing a brew command once it starts.
    func setQuery(_ query: String) {
        field.stringValue = query
        requery()
    }

    func requery() {
        results = mode.search(field.stringValue)
        selected = 0
        offset = 0
        refresh()
    }
}
