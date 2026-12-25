import AppKit
import RaymarchCore

/// The companion owns the overlay, settings and assets. Enabling this extension only adds a menu.
@MainActor
final class CursorExtension: LauncherExtension {
    static let id = "cursor"
    static let bundleID = "dev.raymarch.CursorFX"
    static let effects = ["Tentacle", "Octopus", "Flock", "Coral Snake", "Whip", "Candy Cane", "None"]
    private let host: ExtensionHost
    private var enabled = false

    init(host: ExtensionHost) { self.host = host }
    func apply(_ settings: ExtensionSettings) { enabled = settings.enabled }
    func disable() { enabled = false }

    var commands: [Command] {
        let id = Self.qualified("effects")
        let menu = ChoiceMenu(id: id, title: id, choices: Self.effects,
                              symbol: host.symbol(id, "cursorarrow.rays"), selected: {
            UserDefaults.standard.persistentDomain(forName: Self.bundleID)?["SelectedEffect"] as? String
        }) { [weak self] in self?.select($0) }
        return [menu.command(host, localID: "effects") { [weak self] name in
            self?.select(name, toggle: true)
        }]
    }

    static func request(_ effect: String, toggle: Bool = false) -> URL? {
        guard effects.contains(effect) else { return nil }
        let slug = effect.replacingOccurrences(of: " ", with: "-")
        // The companion compares with the live overlay. Older versions ignore the
        // query and still select the effect. None is always an explicit off switch.
        let query = toggle && effect != "None" ? "?toggle=1" : ""
        return URL(string: "raymarch-cursor-fx://effects/" + slug + query)
    }

    // Homebrew builds from source. Its app may be outside Launch Services' search
    // paths until the user opens it for the first time.
    static func application(in workspace: NSWorkspace) -> URL? {
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.bundleURL {
            return running
        }
        for root in ["/opt/homebrew", "/usr/local"] {
            let path = root + "/opt/raymarch-cursor-fx/libexec/Raymarch Cursor FX.app"
            if let app = Bundle(path: path), app.bundleIdentifier == bundleID { return app.bundleURL }
        }
        return workspace.urlForApplication(withBundleIdentifier: bundleID)
    }

    private func select(_ name: String, toggle: Bool = false) {
        guard enabled, let url = Self.request(name, toggle: toggle) else { return }
        let workspace = NSWorkspace.shared
        guard let app = Self.application(in: workspace) else {
            return showInstall("Install Raymarch Cursor FX to use cursor effects")
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        workspace.open([url], withApplicationAt: app, configuration: config) { [weak self] _, error in
            if let error { Task { @MainActor in self?.showInstall(error.localizedDescription) } }
        }
    }

    private func showInstall(_ message: String) {
        host.show(PanelMode(name: "cursor-install", placeholder: message, search: { _ in
            PanelResults([PanelItem(title: "Raymarch Cursor FX", symbol: "arrow.up.right.square",
                                    launchTitle: "View Installation Instructions") {
                NSWorkspace.shared.open(URL(string: "https://github.com/SylvanFranklin/raymarch-cursor-fx")!)
            }])
        }, onClose: host.backToRoot), "")
    }
}
