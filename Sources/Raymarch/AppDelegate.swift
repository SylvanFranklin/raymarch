import AppKit
import RaymarchCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var config = Config.standard
    private var configURL: URL?
    private var configModified: Date?
    private var hotKey: HotKey?
    private var panel: LauncherPanel!
    private var apps: [AppEntry] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        reloadConfig()
        panel = LauncherPanel(config: config)
        panel.search = { [unowned self] q in AppIndex.search(q, in: apps, limit: config.search.maxResults) }
        panel.onLaunch = { entry in
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: entry.path),
                                               configuration: NSWorkspace.OpenConfiguration())
        }
        registerHotKey()
        rescan()
    }

    private func toggle() {
        if panel.isVisible { panel.dismiss(); return }
        if reloadConfig() {
            panel.apply(config: config)
            registerHotKey()
        }
        rescan()
        panel.present()
    }

    /// Reloads the config if the file changed; returns whether it did.
    @discardableResult
    private func reloadConfig() -> Bool {
        do {
            let url = try ConfigLocation.ensureExists()
            let modified = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
            guard url != configURL || modified != configModified else { return false }
            configURL = url
            configModified = modified
            config = try Config.load(from: url)
            return true
        } catch {
            NSLog("raymarch: config error, keeping previous config: \(error)")
            return false
        }
    }

    private func registerHotKey() {
        hotKey = nil
        hotKey = HotKey(combo: config.hotkey) { [weak self] in self?.toggle() }
        if hotKey == nil { NSLog("raymarch: could not register hotkey \(config.hotkey)") }
    }

    private func rescan() {
        let search = config.search
        Task.detached(priority: .userInitiated) {
            let found = AppIndex.scan(paths: search.paths, maxDepth: search.maxDepth)
            await MainActor.run { self.apps = found }
        }
    }
}
