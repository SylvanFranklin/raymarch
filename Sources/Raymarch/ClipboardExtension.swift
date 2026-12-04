import AppKit
import RaymarchCore

/// Clipboard history: copied text is remembered while enabled; clipboard:history browses it, and
/// choosing an entry copies it again (and pastes it, with paste = true).
@MainActor
final class ClipboardExtension: LauncherExtension {
    static let id = "clipboard"
    private let host: ExtensionHost
    let monitor = ClipboardMonitor()
    private var paste = true
    private var placeholder = ""

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws {
        let settings = try ClipboardSettings(s)
        paste = settings.paste
        placeholder = settings.placeholder
        monitor.apply(settings)
    }

    func disable() { monitor.apply(nil) }

    var commands: [Command] {
        [Command(id: "history", title: "history") { [unowned self] in host.present(mode, "") }]
    }

    var mode: PanelMode {
        PanelMode(name: "clipboard", placeholder: placeholder) { [unowned self] q in
            let found = monitor.history.search(q, limit: .max)
            return PanelResults(count: found.count) { [unowned self] i in
                let entry = found[i]
                return PanelItem(title: entry.preview, iconPath: nil) { [unowned self] in
                    monitor.copy(entry)
                    if paste { host.paste() }
                }
            }
        } onClose: { [unowned self] in
            host.root("")
        }
    }
}
