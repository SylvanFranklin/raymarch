import AppKit
import RaymarchCore

@MainActor
final class SymbolsExtension: LauncherExtension {
    static let id = "symbols"
    private static let recentKey = "recentSymbols"
    private let host: ExtensionHost
    private var settings: SymbolPickerSettings?
    private var catalog: SymbolCatalog?

    init(host: ExtensionHost) { self.host = host }

    func apply(_ settings: ExtensionSettings) throws {
        let next = try SymbolPickerSettings(settings)
        if self.settings?.skinTone != next.skinTone { catalog = nil }
        self.settings = next
    }

    var commands: [Command] {
        [Command(id: "search", title: "search", keepsOpen: true, withText: { [unowned self] in host.show(mode, $0) }) { [unowned self] in
            host.present(mode, "")
        }]
    }

    private var recent: [String] { UserDefaults.standard.stringArray(forKey: Self.recentKey) ?? [] }

    var mode: PanelMode {
        PanelMode(name: Self.id, placeholder: "search emoji and symbols", search: { [unowned self] query in
            let catalog = self.catalog ?? SymbolCatalog(skinTone: settings?.skinTone ?? .none)
            self.catalog = catalog
            let found = catalog.search(query, recent: recent)
            return PanelResults(count: found.count) { [unowned self] index in
                let entry = found[index]
                return PanelItem(title: entry.name, iconPath: nil, gridText: entry.glyph, gridDetail: entry.codePoints,
                                 launchTitle: "Paste Symbol", copy: ("Copy Symbol", { [unowned self] in copy(entry.glyph) })) { [unowned self] in
                    copy(entry.glyph)
                    if AXIsProcessTrusted() { host.paste() }
                }
            }
        }, onClose: { [unowned self] in host.root("") }, gridCellSize: { [unowned self] in Double(settings?.cellSize ?? 52) })
    }

    private func copy(_ glyph: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(glyph, forType: .string)
        UserDefaults.standard.set(SymbolCatalog.recording(glyph, in: recent), forKey: Self.recentKey)
    }
}
