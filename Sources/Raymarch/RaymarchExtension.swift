import AppKit
import RaymarchCore

/// Raymarch's own commands: raymarch:reload re-reads the config even if the file looks unchanged;
/// raymarch:settings and raymarch:keybinds list the settings, and the shortcuts (the launcher hotkey,
/// [keybinds] and [hotkeys.*]), to search: Enter flips a true/false one, or opens any other for a new
/// value. Changes are written into the config file, which keeps its comments and layout.
@MainActor
final class RaymarchExtension: LauncherExtension {
    static let id = "raymarch"
    private let host: ExtensionHost
    private let reload: () -> Void
    /// The list an edit returns to, and what was typed in it.
    private var list = List.settings
    private var listQuery = ""

    private enum List: String {
        case settings, keybinds

        func contains(_ s: Setting) -> Bool {
            let shortcut = s.path == "hotkey" || s.table.first == "keybinds" || s.table.first == "hotkeys"
            return self == .keybinds ? shortcut : !shortcut
        }
    }

    init(host: ExtensionHost, reload: @escaping () -> Void) {
        self.host = host
        self.reload = reload
    }

    var commands: [Command] {
        [Command(id: "reload", title: "reload", keepsOpen: true) { [unowned self] in reload() },
         Command(id: "settings", title: "settings", keepsOpen: true) { [unowned self] in host.present(listMode(.settings), "") },
         Command(id: "keybinds", title: "keybinds", keepsOpen: true) { [unowned self] in host.present(listMode(.keybinds), "") }]
    }

    private func settings() -> [Setting] {
        let text = (try? String(contentsOf: ConfigLocation.url, encoding: .utf8)) ?? ""
        do { return try SettingsCatalog.list(user: text) } catch {
            NSLog("raymarch: settings: \(error)")
            return (try? SettingsCatalog.list(user: "")) ?? []
        }
    }

    private func listMode(_ which: List) -> PanelMode {
        PanelMode(name: which.rawValue, placeholder: "search \(which.rawValue)", search: { [unowned self] q in
            list = which
            listQuery = q
            let all = settings().filter(which.contains)
            let shown = q.trimmingCharacters(in: .whitespaces).isEmpty ? all : Fuzzy.rank(q, all, limit: .max, name: \.path)
            return PanelResults(count: shown.count) { [unowned self] i in row(shown[i]) }
        }, onClose: { [unowned self] in
            host.root("")
        })
    }

    private func row(_ s: Setting) -> PanelItem {
        let isBool = s.value.bool != nil
        return PanelItem(title: s.path, iconPath: nil,
                         symbol: isBool ? (s.value.bool! ? "checkmark.square" : "square") : "slider.horizontal.3",
                         kind: ItemKind(label: SettingsCatalog.display(s.value), standalone: true), keepsOpen: true) { [unowned self] in
            if let on = s.value.bool {
                if let error = write(s, literal: on ? "false" : "true") { NSLog("raymarch: \(error)") }
            } else {
                host.present(editMode(s), SettingsCatalog.display(s.value))
            }
        }
    }

    /// Type a new value: the one row sets it (or says why it can't), and another resets it to the default.
    private func editMode(_ s: Setting) -> PanelMode {
        PanelMode(name: "settings-edit", placeholder: "new value for \(s.path)", search: { [unowned self] q in
            var rows: [PanelItem] = []
            if let value = SettingsCatalog.parse(q, like: s.value) {
                let literal = SettingsCatalog.literal(value)
                rows.append(PanelItem(title: "Set \(s.path) to \(SettingsCatalog.display(value))", iconPath: nil,
                                      symbol: "checkmark", keepsOpen: true) { [unowned self] in
                    if let error = write(s, literal: literal) { showError(error, s) } else { back() }
                })
            } else {
                rows.append(PanelItem(title: "Not a \(s.typeName): \(q)", iconPath: nil, symbol: "xmark.octagon", keepsOpen: true) {})
            }
            if s.isSet {
                let reset = s.defaultValue.map { "Reset to default (\(SettingsCatalog.display($0)))" } ?? "Remove from your config"
                rows.append(PanelItem(title: reset, iconPath: nil, symbol: "arrow.uturn.backward", keepsOpen: true) { [unowned self] in
                    if let error = write(s, literal: nil) { showError(error, s) } else { back() }
                })
            }
            return PanelResults(rows)
        }, onClose: { [unowned self] in back() })
    }

    private func back() { host.present(listMode(list), listQuery) }

    private func showError(_ error: String, _ s: Setting) {
        host.present(PanelMode(name: "settings-error", placeholder: error, search: { _ in
            PanelResults([PanelItem(title: error, iconPath: nil, symbol: "xmark.octagon", keepsOpen: true) {}])
        }, onClose: { [unowned self] in host.present(editMode(s), SettingsCatalog.display(s.value)) }), "")
    }

    /// Writes the setting (nil removes it from the user's config), if the result still loads. Returns why not.
    private func write(_ s: Setting, literal: String?) -> String? {
        do {
            let url = try ConfigLocation.ensureExists()
            let text = ConfigWriter.set(try String(contentsOf: url, encoding: .utf8), table: s.header, key: s.key, literal: literal)
            _ = try Config.parse(text)
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            return "Couldn't set \(s.path): \(error)"
        }
        reload()
        return nil
    }
}
