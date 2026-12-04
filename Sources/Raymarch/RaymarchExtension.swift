import AppKit
import RaymarchCore

/// Raymarch's own commands: raymarch:reload re-reads the config even if the file looks unchanged;
/// raymarch:settings and raymarch:keybinds list the settings, and the shortcuts (the launcher hotkey,
/// [keybinds] and [hotkeys.*]), to search, each one's documentation beside the list. Enter flips a
/// true/false one; a setting with fixed choices lists them, a list of text shows its entries to add to
/// and remove, and any other takes a typed value, checked as you type. Changes are written into the
/// config file, which keeps its comments and layout, and only when Raymarch would still load it.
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
        }, showsDetail: true)
    }

    /// A setting in the list: Enter flips a true/false one and opens the editor for any other.
    private func row(_ s: Setting) -> PanelItem {
        PanelItem(title: s.path, iconPath: nil, symbol: symbol(s), image: swatch(s),
                  kind: ItemKind(label: SettingsCatalog.display(s.value), standalone: true), keepsOpen: true,
                  detail: { [unowned self] in detail(s) }) { [unowned self] in
            if let on = s.value.bool {
                if let error = write(s, literal: on ? "false" : "true") { NSLog("raymarch: \(error)") }
            } else {
                edit(s)
            }
        }
    }

    private func symbol(_ s: Setting) -> String {
        if let on = s.value.bool { return on ? "checkmark.square" : "square" }
        if s.choices != nil { return "list.bullet.circle" }
        if s.value.array != nil { return "list.bullet" }
        if s.value.int != nil || s.value.double != nil { return "number" }
        return "textformat"
    }

    /// A color setting's color, drawn as a rounded square; nil for others or an empty color.
    private func swatch(_ s: Setting, _ text: String? = nil) -> NSImage? {
        guard s.isColor, let hex = text ?? s.value.string, let c = try? RGBA(hex: hex) else { return nil }
        return NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), xRadius: 4, yRadius: 4)
            NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a).setFill()
            path.fill()
            NSColor.gray.withAlphaComponent(0.6).setStroke()
            path.stroke()
            return true
        }
    }

    /// What the setting is for, beside the list: its documentation, then its value, default and type.
    private func detail(_ s: Setting) -> PanelDetail {
        var info: [(label: String, value: String, iconPath: String?)] = [
            ("Value", SettingsCatalog.display(s.value), nil),
            ("Default", s.defaultValue.map(SettingsCatalog.display) ?? "none", nil),
            ("Type", s.typeName, nil),
        ]
        if let c = s.choices { info.append(("Choices", c.joined(separator: ", "), nil)) }
        info.append(("Changed", s.isSet && s.value != s.defaultValue ? "yes" : "no", nil))
        let doc = s.doc.isEmpty ? "No description." : s.doc
        return PanelDetail(id: "\(s.path)=\(SettingsCatalog.literal(s.value))", preview: .text(doc), information: info)
    }

    /// Opens the editor that fits the value: a list of choices, a list's entries, or a typed value.
    private func edit(_ s: Setting, error: String? = nil) {
        if s.choices != nil { host.present(choiceMode(s, error: error), "") }
        else if s.items != nil { host.present(itemsMode(s, error: error), "") }
        else { host.present(valueMode(s, error: error), SettingsCatalog.editText(s.value)) }
    }

    /// Pick one of the allowed values; the current one is ticked.
    private func choiceMode(_ s: Setting, error: String?) -> PanelMode {
        editor(s, placeholder: "choose \(s.path)", error: error) { [unowned self] q in
            let options = s.choices ?? []
            let query = q.trimmingCharacters(in: .whitespaces).lowercased()
            let shown = query.isEmpty ? options : options.filter { $0.lowercased().contains(query) }
            if shown.isEmpty { return [message("No choice matches \u{201C}\(q)\u{201D}: pick \(options.joined(separator: ", "))")] }
            return shown.map { c in
                let current = s.value.string == c
                return PanelItem(title: c, iconPath: nil, symbol: current ? "checkmark.circle.fill" : "circle",
                                 kind: current ? ItemKind(label: "Current", standalone: true) : nil, keepsOpen: true,
                                 detail: { [unowned self] in detail(s) }) { [unowned self] in
                    current ? back() : commit(s, literal: SettingsCatalog.literal(.string(c)))
                }
            }
        }
    }

    /// A list of text, an entry a row: type to add one, Enter on an entry removes it. Typing a whole
    /// TOML list, starting with "[", replaces it instead.
    private func itemsMode(_ s: Setting, error: String?) -> PanelMode {
        editor(s, placeholder: "type to add to \(s.path); Enter on an entry removes it", error: error) { [unowned self] q in
            let items = s.items ?? []
            let typed = q.trimmingCharacters(in: .whitespaces)
            var rows: [PanelItem] = []
            if typed.hasPrefix("[") {
                if let v = SettingsCatalog.parse(typed, like: s.value) {
                    rows.append(setRow(s, v, title: "Replace with \(SettingsCatalog.display(v))"))
                } else {
                    rows.append(message("Not a list yet: \(typed)"))
                }
                return rows
            }
            if !typed.isEmpty && !items.contains(typed) {
                rows.append(setRow(s, .array((items + [typed]).map(TOMLValue.string)), title: "Add \u{201C}\(typed)\u{201D}",
                                   symbol: "plus.circle", label: "Add"))
            }
            let shown = typed.isEmpty ? items : items.filter { $0.localizedCaseInsensitiveContains(typed) }
            for item in shown {
                var rest = items
                rest.remove(at: rest.firstIndex(of: item)!)
                rows.append(setRow(s, .array(rest.map(TOMLValue.string)), title: item, symbol: "minus.circle", label: "Remove",
                                   stay: true))
            }
            if items.isEmpty && typed.isEmpty { rows.append(message("Empty: type an entry to add it")) }
            return rows
        }
    }

    /// Type a value; the first row says what Enter will do, or why it can't yet.
    private func valueMode(_ s: Setting, error: String?) -> PanelMode {
        editor(s, placeholder: "\(s.typeName) for \(s.path)", error: error) { [unowned self] q in
            guard let value = SettingsCatalog.parse(q, like: s.value) else {
                return [message(q.trimmingCharacters(in: .whitespaces).isEmpty ? "Type a \(s.typeName)" : "Not a \(s.typeName): \(q)")]
            }
            if value == s.value {
                return [PanelItem(title: "Keep \(SettingsCatalog.display(value))", iconPath: nil, symbol: "checkmark",
                                  image: swatch(s, value.string), kind: ItemKind(label: "Current", standalone: true),
                                  keepsOpen: true, detail: { [unowned self] in detail(s) }) { [unowned self] in back() }]
            }
            return [setRow(s, value, title: "Set to \(SettingsCatalog.display(value))")]
        }
    }

    /// An editing view: `rows` for what is typed, then a row resetting a changed setting to its default.
    /// A failed write's message comes first until something is typed.
    private func editor(_ s: Setting, placeholder: String, error: String?, rows: @escaping (String) -> [PanelItem]) -> PanelMode {
        var error = error
        return PanelMode(name: "settings-edit", placeholder: placeholder, search: { [unowned self] q in
            var out = rows(q)
            if let e = error { out.insert(message(e), at: 0) }
            if !q.isEmpty { error = nil }
            if s.isSet, s.value != s.defaultValue || s.defaultValue == nil {
                let title = s.defaultValue.map { "Reset to default: \(SettingsCatalog.display($0))" } ?? "Remove from your config"
                out.append(PanelItem(title: title, iconPath: nil, symbol: "arrow.uturn.backward", keepsOpen: true,
                                     detail: { [unowned self] in detail(s) }) { [unowned self] in commit(s, literal: nil) })
            }
            return PanelResults(out)
        }, onClose: { [unowned self] in back() }, showsDetail: true)
    }

    /// A row that sets the value, checked first: a value Raymarch wouldn't load shows why instead.
    /// `stay` keeps the editor open after, for changing several entries of a list.
    private func setRow(_ s: Setting, _ value: TOMLValue, title: String, symbol: String = "checkmark",
                        label: String = "Set", stay: Bool = false) -> PanelItem {
        let literal = SettingsCatalog.literal(value)
        let current = (try? String(contentsOf: ConfigLocation.url, encoding: .utf8)) ?? ""
        do { _ = try SettingsCatalog.apply(current, s, literal: literal) } catch {
            return message("\(title): \(error)")
        }
        return PanelItem(title: title, iconPath: nil, symbol: symbol, image: swatch(s, value.string),
                         kind: ItemKind(label: label, standalone: true), keepsOpen: true,
                         detail: { [unowned self] in detail(s) }) { [unowned self] in
            commit(s, literal: literal, stay: stay || s.items != nil)
        }
    }

    /// A row that only tells something; Enter does nothing.
    private func message(_ text: String) -> PanelItem {
        PanelItem(title: text, iconPath: nil, symbol: "exclamationmark.circle", keepsOpen: true) {}
    }

    /// Writes the change, then goes back to the list, or with `stay` reopens the editor on the new value.
    private func commit(_ s: Setting, literal: String?, stay: Bool = false) {
        if let error = write(s, literal: literal) { return edit(s, error: error) }
        guard stay, literal != nil, let fresh = settings().first(where: { $0.path == s.path }) else { return back() }
        edit(fresh)
    }

    private func back() { host.present(listMode(list), listQuery) }

    /// Writes the setting (nil removes it from the user's config), if the result still loads. Returns why not.
    private func write(_ s: Setting, literal: String?) -> String? {
        do {
            let url = try ConfigLocation.ensureExists()
            let text = try SettingsCatalog.apply(try String(contentsOf: url, encoding: .utf8), s, literal: literal)
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            return "Couldn't set \(s.path): \(error)"
        }
        reload()
        return nil
    }
}
