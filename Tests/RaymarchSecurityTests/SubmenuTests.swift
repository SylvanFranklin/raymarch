import AppKit
import RaymarchCore
import Testing
@testable import Raymarch

@MainActor
@Suite(.serialized) struct SubmenuTests {
    @Test func fixedChoicesUseExactTitlesAndBypassFiltering() throws {
        let app = AppDelegate()
        var selected: [String] = []
        let menu = ChoiceMenu(id: "script:lua:theme", title: "Theme", choices: ["Dark", "Dark / Blue", "Light"],
                              symbol: "paintbrush", selected: { "Light" }) { selected.append($0) }
        let mode = menu.mode(app.extensionHost)
        let filtered = mode.search("blue")
        let target = "script:lua:theme/Dark / Blue"
        #expect(filtered.count == 1)
        #expect(filtered.first?.hotkeyTarget == .command(target))
        #expect(mode.search("")[2].symbol == "checkmark")
        filtered.first?.action()
        let commands = [menu.command(app.extensionHost)]
        #expect(Command.hotkey("script:lua:theme", in: commands)?.item == nil)
        #expect(Command.hotkey("script:lua:theme/blue", in: commands) == nil)
        #expect(Command.hotkey("script:lua:theme/", in: commands) == nil)
        let row = try #require(Command.hotkey(target, in: commands)?.item)
        row.action()
        #expect(selected == ["Dark / Blue", "Dark / Blue"])
        #expect(Command.hotkey(target, in: []) == nil)
    }

    @Test func cursorIsOptionalAndUsesOnlyKnownEffects() throws {
        let app = AppDelegate()
        let ext = CursorExtension(host: app.extensionHost)
        #expect(Config.standard.extensions["cursor"]?.enabled == false)
        #expect(Config.standard.commandHotkeys.keys.allSatisfy { !$0.hasPrefix("cursor:") })
        #expect(Command.hotkey("cursor:effects", in: app.commands) == nil)
        app.activeExtensions = [ext]
        let commands = app.commands
        #expect(commands.filter { $0.id.hasPrefix("cursor:") }.map(\.id) == ["cursor:effects"])
        for name in ["Tentacle", "Octopus", "Coral Snake", "Whip", "Flock", "Candy Cane", "None"] {
            let id = "cursor:effects/" + name
            let row = try #require(Command.hotkey(id, in: commands)?.item)
            #expect(row.title == name && row.hotkeyTarget == .command(id))
            let slug = name.replacingOccurrences(of: " ", with: "-")
            #expect(CursorExtension.request(name)?.absoluteString == "raymarch-cursor-fx://effects/" + slug)
            let query = name == "None" ? "" : "?toggle=1"
            #expect(CursorExtension.request(name, toggle: true)?.absoluteString == "raymarch-cursor-fx://effects/" + slug + query)
        }
        #expect(CursorExtension.request("Unknown") == nil)
        #expect(Command.hotkey("cursor:effects/Wh", in: commands) == nil)
        app.activeExtensions = []
        #expect(Command.hotkey("cursor:effects/Whip", in: app.commands) == nil)
    }

    @Test func cursorPrefersInstalledCopyAndSkipsUnrelatedOrIncompleteBundles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        func folder(_ name: String, id: String? = nil, executable: Bool = true) throws -> URL {
            let location = root.appendingPathComponent(name, isDirectory: true)
            let contents = location.appendingPathComponent("Raymarch Cursor FX.app/Contents")
            try fm.createDirectory(at: contents.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
            let info = ["CFBundleIdentifier": id ?? CursorExtension.bundleID,
                        "CFBundleExecutable": "cursor", "CFBundlePackageType": "APPL"]
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: contents.appendingPathComponent("Info.plist"))
            if executable {
                try fm.createSymbolicLink(atPath: contents.appendingPathComponent("MacOS/cursor").path,
                                          withDestinationPath: "/usr/bin/true")
            }
            return location
        }
        let user = try folder("Applications"), brew = try folder("libexec")
        let broken = try folder("incomplete", executable: false), other = try folder("other", id: "example.other")
        func selected(_ places: [URL]) -> String? {
            CursorExtension.installed(in: places)?.deletingLastPathComponent().lastPathComponent
        }
        #expect(selected([user, brew]) == "Applications")
        #expect(selected([other, broken, brew]) == "libexec")
        #expect(selected([other, broken]) == nil)
    }

    @Test func directShortcutsMayToggleWhileMenuSelectionRemainsExplicit() throws {
        let app = AppDelegate()
        var actions: [String] = []
        let menu = ChoiceMenu(id: "cursor:effects", title: "cursor:effects", choices: ["Whip"],
                              symbol: "cursorarrow.rays", selected: { "Whip" }) { actions.append("pick " + $0) }
        let command = menu.command(app.extensionHost) { actions.append("toggle " + $0) }
        menu.mode(app.extensionHost).search("").first?.action()
        let shortcut = try #require(Command.hotkey("cursor:effects/Whip", in: [command])?.item)
        shortcut.action()
        shortcut.action()
        #expect(actions == ["pick Whip", "toggle Whip", "toggle Whip"])
    }

    @Test func nativeSubmenusHaveStableTargetsAndFollowReloads() throws {
        let app = AppDelegate()
        app.allExtensions = [app.raymarch]
        app.config = try Config.parse("""
        [link_groups.work]
        "Build / test" = "https://example.org/build"
        """)
        for id in ["raymarch:extensions/cursor", "raymarch:settings/extensions.cursor.enabled",
                   "raymarch:keybinds/hotkey", "work:search/Build / test"] {
            let item = try #require(Command.hotkey(id, in: app.commands)?.item)
            #expect(item.hotkeyTarget == .command(id))
        }
        #expect(Command.hotkey("work:search/Build", in: app.commands) == nil)
        app.config = Config.standard
        #expect(Command.hotkey("work:search/Build / test", in: app.commands) == nil)
        let script = try #require(try Config.parse("""
        [scripts.test]
        run = "true"
        choices = ["One", "Two"]
        """).scripts["test"])
        app.luaScripts = ["lua:theme": script]
        #expect(Command.hotkey("script:lua:theme/One", in: app.commands)?.item?.title == "One")
        app.luaScripts = [:]
        #expect(Command.hotkey("script:lua:theme/One", in: app.commands) == nil)
    }

    @Test func scriptShortcutStillAsksForConfirmation() throws {
        let app = AppDelegate()
        var shown: PanelMode?
        let host = ExtensionHost(
            present: { mode, _ in shown = mode }, show: { mode, _ in shown = mode }, root: { _ in },
            setQuery: { _ in }, refresh: { _ in }, paste: {}, symbol: { _, fallback in fallback },
            iconPoints: { 24 }, warming: { false }, catalog: { ([], [], [:]) }, uses: { _ in 0 },
            catalogRows: { _, _ in [] }, clearSecrets: {}, appearance: { app.config.appearance })
        let config = try Config.parse("""
        [scripts.pick]
        run = "true"
        choices = ["One", "Two"]
        confirm = true
        """)
        let script = try #require(config.scripts["pick"])
        let scripts = ScriptCommands(host: host, current: { config.scripts[$0] },
                                     dismiss: { Issue.record("Ran without confirmation") }, paste: { nil })
        let parent = scripts.command("pick", script)
        parent.withText?("Tw")
        #expect(shown?.search("Tw").first?.hotkeyTarget == .command("script:pick/Two"))
        let row = try #require(Command.hotkey("script:pick/Two", in: [parent])?.item)
        row.action()
        #expect(shown?.search("").first?.title == "Run pick → Two?")
        shown?.onClose?()
        #expect(shown?.search("").count == 2)
    }

    @Test func menuShowsKeysAndCanRecordRemoveAndCancel() throws {
        _ = NSApplication.shared
        let config = try Config.parse("""
        [hotkeys.commands]
        "cursor:effects/Whip" = "alt+shift+w w"
        """)
        let app = AppDelegate()
        let panel = LauncherPanel(config: config)
        let target = HotkeyTarget.command("cursor:effects/Whip")
        let menu = ChoiceMenu(id: "cursor:effects", title: "cursor:effects", choices: ["Whip"],
                              symbol: "cursorarrow.rays") { _ in }
        panel.hotkeyFor = { _ in config.commandHotkeys["cursor:effects/Whip"] }
        var recorded: KeyCombo?
        var removed: HotkeyTarget?
        panel.onSetHotkey = { item, key in
            #expect(item == target)
            recorded = key
            return ""
        }
        panel.onRemoveHotkey = { removed = $0; return "" }
        panel.prewarm(menu.mode(app.extensionHost))
        #expect(panel.rows.first?.content.keys == ["⌥", "⇧", "W", "W"])
        panel.openActions()
        try #require(panel.shownEntries.first { $0.title == "Remove Hotkey" }).run()
        #expect(removed == target)
        panel.recordHotkeyForSelected()
        let first = try KeyCombo(parsing: "alt+shift+o")
        panel.record(first, for: target)
        panel.record(try KeyCombo(parsing: "z"), for: target)
        #expect(panel.pendingRecording == nil && recorded == nil && panel.isRecordingHotkey)
        panel.record(first, for: target)
        panel.record(try KeyCombo(parsing: "escape"), for: target)
        #expect(panel.pendingRecording == nil && recorded == nil)
        panel.recordHotkeyForSelected()
        panel.record(first, for: target)
        panel.record(try KeyCombo(parsing: "return"), for: target)
        #expect(recorded == first)
        panel.recordHotkeyForSelected()
        let w = try KeyCombo(parsing: "alt+shift+w")
        panel.record(w, for: target)
        panel.record(try KeyCombo(parsing: "w"), for: target)
        #expect(recorded == w.doublePress)
        #expect(!panel.isRecordingHotkey && panel.pendingRecording == nil)
    }

    @Test func clickingKeysRecordsAndClickingTheRowRuns() throws {
        _ = NSApplication.shared
        let panel = LauncherPanel(config: Config.standard)
        var ran: [String] = []
        panel.prewarm(PanelMode(name: "test", placeholder: "") { _ in
            PanelResults(["One", "Two"].map { name in
                var item = PanelItem(title: name) { ran.append(name) }
                item.keepsOpen = true
                item.shortcut = ["⌥", "W"]
                item.hotkeyTarget = .app(name)
                return item
            })
        })
        func click(_ point: NSPoint, in row: RowView) throws {
            panel.mouseDown(with: try #require(NSEvent.mouseEvent(
                with: .leftMouseDown, location: row.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        let row = panel.rows[1], keys = try #require(row.keysFrame)
        try click(NSPoint(x: 40, y: row.bounds.midY), in: row)
        #expect(ran == ["Two"] && !panel.isRecordingHotkey)
        try click(NSPoint(x: keys.midX, y: keys.midY), in: row)
        #expect(ran == ["Two"])
        #expect(panel.overlay == .recording(.app("Two"), title: "Two"))
        panel.finishRecording("")
    }

    @Test func doublePressRequiresReleaseAndExpires() async throws {
        _ = NSApplication.shared
        var presses = 0, releases = 0
        let key = try KeyCombo(parsingHotkey: "alt+shift+w w")
        let hotkey = try #require(HotKey(combo: key, release: { releases += 1 }, register: false) { presses += 1 })
        hotkey.receive(pressed: true)
        hotkey.receive(pressed: true)
        #expect(presses == 0 && hotkey.bareKey == nil)
        hotkey.receive(pressed: false)
        #expect(releases == 0)
        hotkey.receive(pressed: true)
        hotkey.receive(pressed: true)
        hotkey.receive(pressed: false)
        #expect(presses == 1 && releases == 1 && hotkey.bareKey == nil)
        hotkey.receive(pressed: true)
        hotkey.receive(pressed: false)
        try #require(hotkey.bareKey != nil)
        hotkey.bareKey?.receive(pressed: true)
        hotkey.bareKey?.receive(pressed: false)
        #expect(presses == 2 && releases == 2 && hotkey.bareKey == nil)
        hotkey.receive(pressed: true)
        hotkey.receive(pressed: false)
        try await Task.sleep(for: .seconds(KeyCombo.doublePressInterval + 0.1))
        #expect(hotkey.bareKey == nil)
        hotkey.receive(pressed: true)
        hotkey.receive(pressed: false)
        #expect(presses == 2 && releases == 2)
    }

    /// Opt in with RAYMARCH_TEST_CURSOR_FX=1 and a temporary XDG_DATA_HOME. Registers
    /// real Carbon hotkeys and drives the installed companion through the app's event handler.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["RAYMARCH_TEST_CURSOR_FX"] == "1"))
    func installedCursorEffects() async throws {
        _ = NSApplication.shared
        try #require(!FileManager.default.fileExists(atPath: UsageStats.storeURL.path))
        try #require(ProcessInfo.processInfo.environment["XDG_DATA_HOME"]?.isEmpty == false)
        try #require(CursorExtension.application(in: .shared) != nil)
        let app = AppDelegate()
        app.allExtensions = [CursorExtension(host: app.extensionHost)]
        var config = try Config.parse("""
        [extensions.cursor]
        enabled = true
        [hotkeys.commands]
        "cursor:effects/Octopus" = "alt+shift+o"
        "cursor:effects/Whip" = "alt+shift+w"
        "cursor:effects/None" = "alt+shift+n"
        """)
        config.commandHotkeys = config.commandHotkeys.filter { $0.key.hasPrefix("cursor:effects/") }
        app.panel = LauncherPanel(config: config)
        app.config = config
        app.registerItemHotKeys()
        defer { app.unregisterHotKeys() }
        func binding(_ name: String) throws -> HotKey {
            try #require(app.itemHotKeys.first { $0.combo == config.commandHotkeys["cursor:effects/" + name] })
        }
        func tap(_ key: HotKey) {
            key.receive(pressed: true)
            key.receive(pressed: false)
        }
        func selected() -> String? {
            UserDefaults.standard.persistentDomain(forName: CursorExtension.bundleID)?["SelectedEffect"] as? String
        }
        func expectEffect(_ name: String) async throws {
            for _ in 0..<60 {
                if selected() == name { break }
                try await Task.sleep(for: .milliseconds(50))
            }
            try await Task.sleep(for: .milliseconds(170))
            try #require(selected() == name)
        }
        let octopus = try binding("Octopus"), whip = try binding("Whip"), none = try binding("None")
        tap(none)
        try await expectEffect("None")
        tap(octopus)
        try await expectEffect("Octopus")
        tap(octopus)
        try await expectEffect("None")
        tap(octopus)
        try await expectEffect("Octopus")
        tap(whip)
        try await expectEffect("Whip")
        tap(whip)
        try await expectEffect("None")
        tap(whip)
        try await expectEffect("Whip")
        tap(none)
        try await expectEffect("None")
        tap(none)
        try await expectEffect("None")
        #expect(app.usage.count("command:cursor:effects") == 9)
        // Two quick presses must work even before shared preferences catch up.
        tap(whip)
        tap(whip)
        try await Task.sleep(for: .seconds(1))
        #expect(selected() == "None")
        #expect(!app.panel.isVisible)
    }
}
