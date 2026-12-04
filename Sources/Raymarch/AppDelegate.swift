import AppKit
import RaymarchCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var config = Config.standard {
        didSet {
            appHotkeyIndex = [String: KeyCombo](config.appHotkeys.map { ($0.key.lowercased(), $0.value) },
                                        uniquingKeysWith: { first, _ in first })
        }
    }
    /// [hotkeys.apps] keyed by lowercased app name, so each result row looks its hotkey up directly.
    private var appHotkeyIndex: [String: KeyCombo] = [:]
    /// The app index is rebuilt only when this is set: by FSEvents under the search paths, a changed
    /// shortcut import file, or the index getting old. Opening the launcher otherwise does no scanning.
    private var appsDirty = true
    private var lastScan = Date.distantPast
    private var appWatcher: DirectoryWatcher?
    /// Modification dates of the shortcut import files as of the last scan.
    private var importStamps: [Date?] = []
    /// Usage stats and clipboard history are written here, off the main thread, in order.
    static let ioQueue = DispatchQueue(label: "raymarch.io", qos: .utility)
    private var configURL: URL?
    private var configModified: Date?
    private var hotKey: HotKey?
    private var clipboardHotKey: HotKey?
    private var panel: LauncherPanel!
    private var apps: [AppEntry] = []
    /// Reminder shortcuts per app path, imported from window manager configs plus [apps.shortcuts].
    private var appShortcuts: [String: [String]] = [:]
    private let reminders = ReminderWatcher()
    private let clipboard = ClipboardMonitor()
    private let colorPicker = ColorPicker()
    private let brew = BrewInstaller()
    private let screenText = ScreenText()
    private var colorHotKey: HotKey?
    private var dictionaryHotKey: HotKey?
    private let dictionary = Dictionary()
    private var usage = UsageStats()
    /// Global hotkeys set for individual apps and commands ([hotkeys.apps], [hotkeys.commands]).
    private var itemHotKeys: [HotKey] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        brew.onChange = { [unowned self] in panel.updateResults() }
        _ = RunningApps.shared // start tracking running apps before the first open
        reloadConfig()
        do { usage = try UsageStats.load(from: UsageStats.storeURL) }
        catch { NSLog("raymarch: could not read usage stats: \(error)") }
        usage.prune()
        panel = LauncherPanel(config: config)
        panel.onSetHotkey = { [unowned self] in setHotkey($1, for: $0) }
        panel.onRemoveHotkey = { [unowned self] in setHotkey(nil, for: $0) }
        panel.hotkeyFor = { [unowned self] in hotkey(for: $0) }
        panel.onRecording = { [unowned self] recording in
            // Pause every global hotkey while recording so the keys reach the recorder.
            if recording { unregisterHotKeys() } else { registerHotKey() }
        }
        reminders.onHit = { [weak self] in
            guard let self, !panel.isRecordingHotkey else { return }
            panel.dismiss(restoreFocus: false) // the shortcut's owner is moving focus
        }
        panel.onVisibilityChange = { [weak self] visible in
            guard let self else { return }
            if visible { reminders.combos = reminderCombos; reminders.start() } else { reminders.stop(); brew.clearFinished() }
        }
        // Talking to the login item service can take a while; it need not hold up the first open.
        let launchAtLogin = config.launchAtLogin
        DispatchQueue.main.async { LoginItem.sync(enabled: launchAtLogin) }
        clipboard.apply(config.clipboard)
        colorPicker.apply(config.colorPicker)
        registerHotKey()
        rescan()
        if CommandLine.arguments.contains("--show") { panel.present(startMode) }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            snapshot(to: CommandLine.arguments[i + 1])
        }
    }

    /// Renders the open launcher to a PNG and quits; for checking the look without screen recording.
    private func snapshot(to path: String) {
        Task { @MainActor in
            while apps.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
            let args = CommandLine.arguments
            let query = args.firstIndex(of: "--query").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? ""
            panel.preview(startMode, query: query, actions: CommandLine.arguments.contains("--actions"),
                          record: CommandLine.arguments.contains("--record"))
            try? await Task.sleep(for: .milliseconds(300))
            if let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            NSApp.terminate(nil)
        }
    }

    // MARK: Modes

    /// `--clipboard` makes `--show` and `--snapshot` open clipboard history instead of apps.
    private var startMode: PanelMode {
        CommandLine.arguments.contains("--clipboard") ? clipboardMode : appsMode
    }

    // MARK: Commands

    /// A built-in action listed in the launcher alongside apps.
    private struct Command {
        /// Key under [commands.symbols] in the config.
        let id: String
        let title: String
        var keepsOpen = false
        let run: () -> Void
    }

    private var commands: [Command] {
        var list = [
            Command(id: "pick_color", title: "Pick Color") { [unowned self] in colorPicker.pick() },
            Command(id: "ocr_screenshot", title: "Copy Text from Screen") { [unowned self] in screenText.capture() },
            Command(id: "color_history", title: "Color History") { [unowned self] in
                toggle(colorMode, named: "colors")
            },
            Command(id: "define_word", title: "Define Word") { [unowned self] in
                toggle(dictionaryMode, named: "dictionary", query: SelectedText.word(allowCopy: !panel.isVisible))
            },
            Command(id: "reload_config", title: "Reload Config", keepsOpen: true) { [unowned self] in reloadNow() },
            // Open the launcher on "brew install " / "brew uninstall "; the entry appears as you type a name.
            Command(id: "brew_install", title: "Brew Install", keepsOpen: true) { [unowned self] in
                if reloadConfig() { applyConfig() }
                panel.present(appsMode, query: "brew install ", selectQuery: false)
            },
            Command(id: "brew_uninstall", title: "Brew Uninstall", keepsOpen: true) { [unowned self] in
                if reloadConfig() { applyConfig() }
                panel.present(appsMode, query: "brew uninstall ", selectQuery: false)
            },
        ]
        if config.clipboard.enabled {
            list.insert(Command(id: "clipboard_history", title: "Clipboard History") { [unowned self] in
                toggle(clipboardMode, named: "clipboard")
            }, at: 0)
        }
        return list
    }

    /// Re-reads the config even if the file looks unchanged, and applies it.
    private func reloadNow() {
        configModified = nil
        if reloadConfig() { applyConfig() }
        rescan()
        if panel.isVisible { panel.reloadResults() }
    }

    private func applyConfig() {
        panel.apply(config: config)
        LoginItem.sync(enabled: config.launchAtLogin)
        clipboard.apply(config.clipboard)
        colorPicker.apply(config.colorPicker)
        registerHotKey()
    }

    private var appsMode: PanelMode {
        PanelMode(name: "apps", placeholder: config.appearance.placeholder) { [unowned self] q in
            enum Hit { case app(AppEntry), command(Command) }
            func name(_ h: Hit) -> String { switch h { case .app(let a): a.name; case .command(let c): c.title } }
            func key(_ h: Hit) -> String { switch h { case .app(let a): "app:" + a.path; case .command(let c): "command:" + c.id } }
            let ranked = config.search.rankByUsage
            let now = Date()
            let all = commands.map(Hit.command) + apps.map(Hit.app)
            let found = q.trimmingCharacters(in: .whitespaces).isEmpty
                ? (config.search.expanded ? (ranked ? usage.sorted(all, at: now, key: key) : all) : [])
                : Fuzzy.rank(q, all, limit: .max, name: name) { ranked ? usage.boost(key($0), at: now) : 0 }
            var items = found.map { hit -> PanelItem in
                let used = { [unowned self] in recordLaunch(key(hit)) }
                switch hit {
                case .app(let entry):
                    return PanelItem(title: entry.name, iconPath: entry.path, kind: .application,
                                     shortcut: hotkey(for: .app(entry.name))?.symbols ?? appShortcuts[entry.path],
                                     hotkeyTarget: .app(entry.name), restoresFocus: false,
                                     quit: { Self.control(entry, $0) },
                                     isRunning: { RunningApps.shared.isRunning(entry.path) }) {
                        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: entry.path),
                                                           configuration: NSWorkspace.OpenConfiguration())
                        used()
                    }
                case .command(let c):
                    return PanelItem(title: c.title, iconPath: nil, symbol: config.commandSymbols[c.id] ?? "?",
                                     kind: .command, shortcut: hotkey(for: .command(c.id))?.symbols,
                                     hotkeyTarget: .command(c.id), keepsOpen: c.keepsOpen) { used(); c.run() }
                }
            }
            if let (action, args) = Brew.command(fromQuery: q) { items.insert(brewItem(action, args), at: 0) }
            // Started installs and uninstalls stay at the top once their text is cleared from the search bar.
            else if q.trimmingCharacters(in: .whitespaces).isEmpty {
                items.insert(contentsOf: brew.recent.map { brewItem($0.action, $0.args) }, at: 0)
            }
            return items
        }
    }

    /// The entry for a typed `brew install …` or `brew uninstall …`: runs it in place and shows its progress.
    private func brewItem(_ action: Brew.Action, _ args: [String]) -> PanelItem {
        let name = args.joined(separator: " ")
        let run = { [unowned self] in
            brew.run(action, args)
            panel.setQuery("")
        }
        switch brew.state(for: action, args) {
        case nil:
            return PanelItem(title: "\(action.verb) \(name)", iconPath: nil,
                             symbol: config.commandSymbols["brew_" + action.rawValue] ?? "shippingbox",
                             kind: ItemKind(label: "Homebrew"), keepsOpen: true, action: run)
        case .running(let status):
            return PanelItem(title: "\(action.ongoing) \(name)", iconPath: nil, kind: ItemKind(label: status, standalone: true),
                             keepsOpen: true, busy: true) {}
        case .done(let status):
            return PanelItem(title: "\(action.past) \(name)", iconPath: nil, symbol: "checkmark.circle",
                             kind: ItemKind(label: status, standalone: true), keepsOpen: true, action: run)
        case .failed(let status):
            return PanelItem(title: "Couldn't \(action.rawValue) \(name)", iconPath: nil, symbol: "xmark.octagon",
                             kind: ItemKind(label: status, standalone: true), keepsOpen: true, action: run)
        }
    }

    /// Picked colors, newest first, behind a "Pick Color" entry; choosing a color copies it again.
    private var colorMode: PanelMode {
        PanelMode(name: "colors", placeholder: config.colorPicker.placeholder) { [unowned self] q in
            let pick = PanelItem(title: "Pick Color", iconPath: nil,
                                 symbol: config.commandSymbols["pick_color"] ?? "eyedropper",
                                 kind: .command) { [unowned self] in colorPicker.pick() }
            let size = LauncherPanel.iconPoints(config)
            let border = NSColor(srgbRed: config.appearance.border.r, green: config.appearance.border.g,
                                 blue: config.appearance.border.b, alpha: config.appearance.border.a)
            let colors = colorPicker.history.entries.map { color in
                PanelItem(title: colorPicker.text(color), iconPath: nil,
                          image: colorPicker.swatch(color, size: size, border: border),
                          kind: .color) { [unowned self] in colorPicker.copy(color) }
            }
            let all = [pick] + colors
            return q.trimmingCharacters(in: .whitespaces).isEmpty ? all : Fuzzy.rank(q, all, limit: .max, name: \.title)
        } onClose: { [unowned self] in
            panel.present(appsMode)
        }
    }

    /// Type a word: definitions from the system dictionary, then synonyms from a thesaurus.
    /// Choosing a row copies its text.
    private var dictionaryMode: PanelMode {
        PanelMode(name: "dictionary", placeholder: config.dictionary.placeholder) { [unowned self] q in
            let word = q.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty else { return [] }
            let entry = dictionary.lookup(word, settings: config.dictionary)
            let open = PanelItem(title: "Open “\(word)” in Dictionary", iconPath: nil,
                                 symbol: config.commandSymbols["define_word"] ?? "book", kind: .command) {
                let encoded = word.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? word
                if let url = URL(string: "dict://" + encoded) { NSWorkspace.shared.open(url) }
            }
            func copy(_ text: String) -> () -> Void {
                { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
            }
            let senses = entry.senses.map { s in
                PanelItem(title: s.partOfSpeech.map { "\($0) · \(s.text)" } ?? s.text, iconPath: nil,
                          kind: .definition, action: copy(s.text))
            }
            let synonyms = entry.synonyms.map { s in
                PanelItem(title: s.partOfSpeech.map { "\($0) · \(s.text)" } ?? s.text, iconPath: nil,
                          kind: .synonyms, action: copy(s.text))
            }
            let origin = entry.origin.map { [PanelItem(title: $0, iconPath: nil, kind: .origin, action: copy($0))] } ?? []
            return senses + synonyms + origin + [open]
        } onClose: { [unowned self] in
            panel.present(appsMode)
        }
    }

    private var clipboardMode: PanelMode {
        PanelMode(name: "clipboard", placeholder: config.clipboard.placeholder) { [unowned self] q in
            clipboard.history.search(q, limit: .max).map { entry in
                PanelItem(title: entry.preview, iconPath: nil) { [unowned self] in
                    clipboard.copy(entry)
                    if config.clipboard.paste { pasteIntoFrontApp() }
                }
            }
        } onClose: { [unowned self] in
            panel.present(appsMode)
        }
    }

    /// Asks the app to quit (it may still prompt to save), kills it, or quits and reopens it.
    private static func control(_ app: AppEntry, _ how: AppControl) -> String {
        let instances = RunningApps.shared.instances(of: app.path)
        guard !instances.isEmpty else { return "\(app.name) isn't running" }
        let force = how == .forceQuit
        let ok = instances.map { force ? $0.forceTerminate() : $0.terminate() }.allSatisfy { $0 }
        switch how {
        case .forceQuit: return ok ? "Force quit \(app.name)" : "Couldn't force quit \(app.name)"
        case .quit: return ok ? "Quitting \(app.name)" : "Couldn't quit \(app.name)"
        case .restart:
            guard ok else { return "Couldn't quit \(app.name)" }
            reopen(app, after: instances, activate: instances.contains { $0.isActive })
            return "Restarting \(app.name)"
        }
    }

    /// Opens the app again once every old instance has exited; gives up after 15 s (say, a save prompt left open).
    private static func reopen(_ app: AppEntry, after old: [NSRunningApplication], activate: Bool) {
        Task { @MainActor in
            for _ in 0..<150 where old.contains(where: { !$0.isTerminated }) {
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard old.allSatisfy(\.isTerminated) else { return }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = activate
            _ = try? await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path), configuration: config)
        }
    }

    /// Counts a launch towards usage ranking and saves the stats.
    private func recordLaunch(_ key: String) {
        usage.record(key)
        let snapshot = usage
        Self.ioQueue.async {
            do { try snapshot.save(to: UsageStats.storeURL) }
            catch { NSLog("raymarch: could not save usage stats: \(error)") }
        }
    }

    /// Sends cmd+v to whichever app had focus; the panel never activates Raymarch, so that app is still frontmost.
    private func pasteIntoFrontApp() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(options) else {
            NSLog("raymarch: grant Accessibility permission to paste; the entry was only copied")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            let src = CGEventSource(stateID: .combinedSessionState)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: down) // 'v'
                e?.flags = .maskCommand
                e?.post(tap: .cghidEventTap)
            }
        }
    }

    private func toggle(_ mode: @autoclosure () -> PanelMode, named name: String, query: @autoclosure () -> String = "") {
        if panel.isVisible && panel.mode.name == name { panel.dismiss(); return }
        if reloadConfig() { applyConfig() }
        if name == "apps" { rescanIfNeeded() }
        panel.present(mode(), query: query())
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

    // MARK: Item hotkeys

    /// The hotkey set for an app (matched by name, ignoring case) or a command.
    private func hotkey(for target: HotkeyTarget) -> KeyCombo? {
        switch target {
        case .app(let name): appHotkeyIndex[name.lowercased()]
        case .command(let id): config.commandHotkeys[id]
        }
    }

    /// Writes a hotkey for an item into the config file (nil removes it), then reloads.
    /// Any other item using the same keys loses them. Returns a message for the footer.
    private func setHotkey(_ combo: KeyCombo?, for target: HotkeyTarget) -> String {
        let label: String
        switch target {
        case .app(let name): label = name
        case .command(let id): label = commands.first { $0.id == id }?.title ?? id
        }
        if let combo {
            let reserved = [config.hotkey, config.clipboard.hotkey] + [config.colorPicker.hotkey, config.dictionary.hotkey].compactMap { $0 }
            if reserved.contains(combo) { return "\(combo.symbols.joined()) is already a Raymarch shortcut" }
        }
        guard let url = configURL, var text = try? String(contentsOf: url, encoding: .utf8) else {
            return "Couldn't read the config"
        }
        func write(_ table: String, _ key: String, _ value: String?) {
            text = ConfigWriter.set(text, table: table, key: key, value: value)
        }
        if let combo {
            for (name, c) in config.appHotkeys where c == combo && target != .app(name) { write("hotkeys.apps", name, nil) }
            for (id, c) in config.commandHotkeys where c == combo && target != .command(id) { write("hotkeys.commands", id, nil) }
        }
        switch target {
        case .app(let name):
            // Reuse the key as already written, so "safari" and "Safari" don't both end up in the file.
            let key = config.appHotkeys.keys.first { $0.lowercased() == name.lowercased() } ?? name
            write("hotkeys.apps", key, combo?.configString)
        case .command(let id):
            write("hotkeys.commands", id, combo?.configString)
        }
        do {
            _ = try Config.parse(text)
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            return "Couldn't save: \(error)"
        }
        reloadNow()
        return combo.map { "\(label): \($0.symbols.joined(separator: " "))" } ?? "Removed hotkey for \(label)"
    }

    private func unregisterHotKeys() {
        hotKey = nil
        clipboardHotKey = nil
        colorHotKey = nil
        dictionaryHotKey = nil
        itemHotKeys = []
    }

    private func registerItemHotKeys() {
        itemHotKeys = []
        for (name, combo) in config.appHotkeys {
            let hk = HotKey(combo: combo) { [weak self] in
                guard let self else { return }
                if panel.isVisible { panel.dismiss(restoreFocus: false) }
                if let app = apps.first(where: { $0.name.lowercased() == name.lowercased() }) {
                    recordLaunch("app:" + app.path)
                    NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app.path),
                                                       configuration: NSWorkspace.OpenConfiguration())
                } else {
                    NSLog("raymarch: no app named \(name) for hotkey \(combo)")
                }
            }
            if let hk { itemHotKeys.append(hk) } else { NSLog("raymarch: could not register hotkey \(combo) for \(name)") }
        }
        for (id, combo) in config.commandHotkeys {
            let hk = HotKey(combo: combo) { [weak self] in
                guard let self, let command = commands.first(where: { $0.id == id }) else { return }
                if panel.isVisible && !command.keepsOpen { panel.dismiss() }
                recordLaunch("command:" + id)
                command.run()
            }
            if let hk { itemHotKeys.append(hk) } else { NSLog("raymarch: could not register hotkey \(combo) for \(id)") }
        }
    }

    private func registerHotKey() {
        registerItemHotKeys()
        hotKey = nil
        clipboardHotKey = nil
        hotKey = HotKey(combo: config.hotkey) { [weak self] in
            guard let self else { return }
            // The main shortcut always closes an open panel, whatever it is showing.
            if panel.isVisible { panel.dismiss() } else { toggle(appsMode, named: "apps") }
        }
        if hotKey == nil { NSLog("raymarch: could not register hotkey \(config.hotkey)") }
        colorHotKey = nil
        if let combo = config.colorPicker.hotkey {
            colorHotKey = HotKey(combo: combo) { [weak self] in
                guard let self else { return }
                if panel.isVisible { panel.dismiss() }
                colorPicker.pick()
            }
            if colorHotKey == nil { NSLog("raymarch: could not register hotkey \(combo)") }
        }
        dictionaryHotKey = nil
        if let combo = config.dictionary.hotkey {
            dictionaryHotKey = HotKey(combo: combo) { [weak self] in
                guard let self else { return }
                toggle(dictionaryMode, named: "dictionary", query: SelectedText.word(allowCopy: !panel.isVisible))
            }
            if dictionaryHotKey == nil { NSLog("raymarch: could not register hotkey \(combo)") }
        }
        guard config.clipboard.enabled else { return }
        clipboardHotKey = HotKey(combo: config.clipboard.hotkey) { [weak self] in
            guard let self else { return }
            toggle(clipboardMode, named: "clipboard")
        }
        if clipboardHotKey == nil { NSLog("raymarch: could not register hotkey \(config.clipboard.hotkey)") }
    }

    /// Reminder shortcuts that should close the panel: ones with a modifier (so typing a query never
    /// matches) that aren't Raymarch's own hotkeys.
    private var reminderCombos: Set<KeyCombo> {
        let own: Set<KeyCombo> = [config.hotkey, config.clipboard.hotkey, config.colorPicker.hotkey,
                                  config.dictionary.hotkey].compactMap { $0 }.reduce(into: []) { $0.insert($1) }
        return Set(appShortcuts.values.compactMap(ShortcutImport.combo(forKeys:)))
            .filter { !$0.modifiers.isEmpty && !own.contains($0) }
    }

    /// Rescans only when something the index depends on may have changed.
    private func rescanIfNeeded() {
        if appsDirty || Date().timeIntervalSince(lastScan) > 600 || currentImportStamps() != importStamps { rescan() }
    }

    private func currentImportStamps() -> [Date?] {
        config.shortcutImports.map {
            try? FileManager.default.attributesOfItem(atPath: ($0 as NSString).expandingTildeInPath)[.modificationDate] as? Date
        }
    }

    /// Watches the search paths, so adding, removing or moving an app marks the index for a rescan.
    private func watchSearchPaths() {
        let paths = config.search.paths.map { ($0 as NSString).expandingTildeInPath }
            .filter { FileManager.default.fileExists(atPath: $0) }
        guard appWatcher?.paths != paths else { return }
        appWatcher = DirectoryWatcher(paths: paths) { [weak self] in
            MainActor.assumeIsolated { self?.appsDirty = true }
        }
    }

    private func rescan() {
        appsDirty = false
        lastScan = Date()
        importStamps = currentImportStamps()
        watchSearchPaths()
        let search = config.search
        let imports = config.shortcutImports, manual = config.appShortcuts
        Task.detached(priority: .userInitiated) {
            let found = AppIndex.scan(paths: search.paths, maxDepth: search.maxDepth)
            let shortcuts = ShortcutImport.resolve(ShortcutImport.load(paths: imports), manual: manual, apps: found) {
                Bundle(path: $0)?.bundleIdentifier
            }
            await MainActor.run {
                if shortcuts != self.appShortcuts {
                    self.appShortcuts = shortcuts
                    if found == self.apps, self.panel.mode.name == "apps" { self.panel.requery() }
                }
                guard found != self.apps else { return }
                let points = LauncherPanel.iconPoints(self.config)
                let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
                let paths = found.map(\.path)
                Task.detached(priority: .utility) { IconCache.shared.preload(paths, points: points, scale: scale) }
                self.apps = found
                if self.panel.mode.name == "apps" { self.panel.requery() }
            }
        }
    }
}
