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
        panel.search = { [unowned self] q in
            if q.trimmingCharacters(in: .whitespaces).isEmpty { return config.search.expanded ? apps : [] }
            return AppIndex.search(q, in: apps, limit: .max)
        }
        panel.onLaunch = { entry in
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: entry.path),
                                               configuration: NSWorkspace.OpenConfiguration())
        }
        registerHotKey()
        rescan()
        if CommandLine.arguments.contains("--show") { panel.present() }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            snapshot(to: CommandLine.arguments[i + 1])
        }
    }

    /// Renders the open launcher to a PNG and quits; for checking the look without screen recording.
    private func snapshot(to path: String) {
        Task { @MainActor in
            while apps.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
            panel.present()
            try? await Task.sleep(for: .milliseconds(300))
            if let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            NSApp.terminate(nil)
        }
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
            await MainActor.run {
                guard found != self.apps else { return }
                self.apps = found
                self.panel.requery()
            }
        }
    }
}
