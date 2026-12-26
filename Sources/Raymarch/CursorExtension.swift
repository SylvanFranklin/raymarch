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

    // Respect the running copy and explicit installs in the user's Applications
    // folder. Homebrew's libexec may be invisible to Launch Services until first use.
    static func application(in workspace: NSWorkspace) -> URL? {
        if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.bundleURL {
            return running
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        return installed(in: [home.appendingPathComponent("Applications"),
                              URL(fileURLWithPath: "/opt/homebrew/opt/raymarch-cursor-fx/libexec"),
                              URL(fileURLWithPath: "/usr/local/opt/raymarch-cursor-fx/libexec")])
            ?? workspace.urlForApplication(withBundleIdentifier: bundleID)
    }

    static func installed(in folders: [URL]) -> URL? {
        for folder in folders {
            let url = folder.appendingPathComponent("Raymarch Cursor FX.app")
            guard let app = Bundle(url: url), app.bundleIdentifier == bundleID,
                  let exe = app.executableURL, FileManager.default.isExecutableFile(atPath: exe.path) else { continue }
            return app.bundleURL
        }
        return nil
    }

    private func select(_ name: String, toggle: Bool = false) {
        guard enabled, let url = Self.request(name, toggle: toggle) else { return }
        let workspace = NSWorkspace.shared
        guard let app = Self.application(in: workspace) else {
            return showInstall("Install Raymarch: Cursor to use cursor effects")
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        workspace.open([url], withApplicationAt: app, configuration: config) { [weak self] _, error in
            if let error { Task { @MainActor in self?.showInstall(error.localizedDescription) } }
        }
    }

    private func showInstall(_ message: String) {
        host.show(PanelMode(name: "cursor-install", placeholder: message, search: { _ in
            PanelResults([PanelItem(title: "Raymarch: Cursor", symbol: "arrow.up.right.square",
                                    launchTitle: "View Installation Instructions") {
                NSWorkspace.shared.open(URL(string: "https://github.com/SylvanFranklin/raymarch-cursor-fx")!)
            }])
        }, onClose: host.backToRoot), "")
    }
}
