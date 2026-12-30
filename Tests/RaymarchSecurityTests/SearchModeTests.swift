import Foundation
@testable import RaymarchCore
import Testing
@testable import Raymarch

@MainActor
private final class SearchHost {
    var mode: PanelMode? { willSet { mode?.onLeave?() } }
    var refreshes: [String] = []
    var keys: [String] = []
    var names: [String] = []
    var counts: [String: Int] = [:]
    lazy var host = ExtensionHost(
        present: { [unowned self] new, _ in mode = new },
        show: { [unowned self] new, _ in mode = new },
        root: { [unowned self] _ in mode = nil },
        setQuery: { _ in }, refresh: { [unowned self] in refreshes.append($0) },
        paste: {}, symbol: { _, fallback in fallback }, iconPoints: { 24 }, warming: { false },
        catalog: { [unowned self] in (keys, names, [:]) }, uses: { [unowned self] in counts[$0] ?? 0 },
        catalogRows: { _, _ in [] },
        clearSecrets: {}, appearance: { Config.standard.appearance })

    func waitForRefresh(_ name: String) async throws {
        for _ in 0..<200 {
            if refreshes.contains(name) { refreshes = []; return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("No refresh for \(name)")
    }
}

@Suite @MainActor struct SearchModeTests {
    @Test func dictionaryKeepsBothPanesUseful() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let h = SearchHost()
        let ext = DictionaryExtension(host: h.host, defaults: defaults) { true }
        let mode = ext.searchMode
        #expect(mode.search("").first?.detail?() != nil)
        let miss = try #require(mode.search("zzzzz----zzzzz").first)
        #expect(miss.keepsOpen && miss.detail?() != nil)
        mode.onLeave?()
        #expect(defaults.stringArray(forKey: "dictionaryRecent") == nil)

        // Exercise the installed dictionary when its English entries are available.
        if Raymarch.Dictionary.text("hither", in: nil)?.contains("adverb archaic") == true {
            let row = try #require(mode.search("hither").first)
            #expect(row.kind?.glow == true)
            #expect(row.kind?.tint != nil)
            mode.onLeave?()
            #expect(mode.search("").first?.title == "hither")
        }
        defaults.set(["elm", "oak"], forKey: "dictionaryRecent")
        let reopened = DictionaryExtension(host: h.host, defaults: defaults) { true }
        let first = try #require(reopened.searchMode.search("").first)
        #expect(first.title == "elm")
        first.extraActions.first?.run()
        #expect(reopened.searchMode.search("").first?.title == "oak")
        first.extraActions.last?.run()
        #expect(defaults.stringArray(forKey: "dictionaryRecent") == [])
    }


    @Test func menusKeepCurrentActionsAndCorrectTieRules() {
        let search = ModeSearch()
        let actions = ["Copy Username", "Copy", "Copy Password"]
        #expect(ActionSearch.matching("copy", in: search.prepare(actions)) == [0, 1, 2])
        #expect(ActionSearch.matching("copy", in: search.prepare(["Edit", "Copy", "Remove"])) == [1])
        var invoked = 0
        for value in [1, 2] {
            let rows = [PanelItem(title: "Open") { invoked = value }]
            search.filter("op", rows, name: \.title).first?.action()
            #expect(invoked == value)
        }
        // Swift strings compare canonically, but a different spelling changes the length tie.
        #expect(search.prepare(["Café", "Café"]).rank("caf") == [0, 1])
        #expect(search.prepare(["Cafe\u{301}", "Café"]).rank("caf") == [1, 0])
        search.clear()
        #expect(search.prepare([]).rank("copy").isEmpty)
    }

    @Test func fixedChoicesKeepExactEmptyAndCurrentSelection() {
        let h = SearchHost()
        var selected = "New project"
        let mode = ChoiceMenu(id: "demo", title: "Demo", choices: ["New project", "Project", "Café"],
                              symbol: "text", selected: { selected }) { _ in }.mode(h.host)
        #expect(mode.search("").first?.symbol == "checkmark")
        #expect(mode.search(" \t ").isEmpty)
        #expect(mode.search("proj").first?.title == "Project")
        selected = "Project"
        #expect(mode.search("proj").first?.symbol == "checkmark")
        #expect(mode.search("cafe\u{301}").first?.hotkeyTarget == .command("demo/Café"))
    }

    @Test func usageReflectsCountAndCatalogChangesWhileOpen() {
        let h = SearchHost()
        h.keys = ["command:old", "app:other", "command:next"]
        h.names = ["Run A", "Run B", "Run C"]
        h.counts["command:next"] = 1
        let ext = RaymarchExtension(host: h.host, reload: {})
        let mode = ext.usageMode
        #expect(mode.search("").count == 2)
        #expect(mode.search("run").first?.title == "Run C")
        h.counts["command:old"] = 2
        #expect(mode.search("run").first?.title == "Run A")
        #expect(mode.search("run").first?.kind?.label == "2 uses")
        h.names[0] = "New title"
        #expect(mode.search("run").count == 1)
        #expect(mode.search("title").first?.title == "New title")
        h.keys[2] = "app:next"
        #expect(mode.search("run").isEmpty)
        h.keys = ["command:first", "command:last"]
        h.names = ["Café", "Café"]
        #expect(mode.search("caf")[0].title.utf8.count == 5)
        h.names[0] = "Cafe\u{301}"
        #expect(mode.search("caf")[0].title.utf8.count == 5)
        #expect(mode.search("caf")[1].title.utf8.count == 6)
    }

    @Test func settingsIndexAndValuesFollowFileEdits() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("config.toml")
        func write(_ command: String, _ key: String, _ stamp: TimeInterval) throws {
            let text = "[hotkeys.commands]\n\"fixture:\(command)\" = \"cmd+shift+\(key)\""
            try Data(text.utf8).write(to: file, options: .atomic)
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: stamp)], ofItemAtPath: file.path)
        }
        let h = SearchHost()
        let ext = RaymarchExtension(host: h.host, reload: {})
        try write("zzoldzz", "a", 100)
        let keys = ext.listMode(.keybinds, at: file)
        #expect(keys.search("zzoldzz").first?.title == "hotkeys.commands.fixture:zzoldzz")
        #expect(keys.search("zznewzz").isEmpty)
        try write("zznewzz", "b", 200)
        #expect(keys.search("zzoldzz").isEmpty)
        let previous = try #require(keys.search("zznewzz").first?.kind?.label)
        try write("zznewzz", "c", 300)
        #expect(keys.search("zznewzz").first?.kind?.label != previous)
        let extensions = ext.listMode(.extensions, at: file)
        #expect(extensions.search("pdf").first?.title == "pdf")
    }

    @Test(.enabled(if: LuaCommands.interpreter != nil))
    func staticScriptsSearchTitlesAndURLsWhileLiveScriptsKeepTheirOrder() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let dir = root.appendingPathComponent("commands")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for output in ["items", "search"] {
            try """
            --[[raymarch
            output = "\(output)"
            ]]
            return {
              {title="Notes long", label="hiddenLabel", detail="hiddenDetail",
               actions={{title="Other action",copy="hiddenCopy"}}},
              {title="Notes", url="https://example.org/guide"},
              {title="Café"}
            }
            """.write(to: dir.appendingPathComponent("\(output).lua"), atomically: true, encoding: .utf8)
        }
        let scripts = LuaCommands(configURL: root.appendingPathComponent("config.toml"), bundled: nil).scripts
        let h = SearchHost()
        let commands = ScriptCommands(host: h.host, current: { scripts[$0] }, dismiss: {}, paste: { nil })
        for output in ["items", "search"] {
            let id = "lua:" + output
            let script = try #require(scripts[id])
            commands.command(id, script).run()
            let mode = try #require(h.mode)
            let query = output == "search" ? "absent" : ""
            #expect(mode.search(query).first?.busy == true)
            try await h.waitForRefresh(mode.name)
            #expect(mode.search(query).count == 3)
            #expect(mode.search(query).first?.title == "Notes long")
            if output == "items" {
                // The URL counts toward the length tie-break, so "Notes long " is the shorter projection.
                #expect(mode.search("notes").first?.title == "Notes long")
                #expect(mode.search("notes guide").first?.title == "Notes")
                #expect(mode.search("guide").first?.title == "Notes")
                #expect(mode.search("cafe\u{301}").first?.title == "Café")
                for excluded in ["  ", "hiddenLabel", "hiddenDetail", "hiddenCopy"] {
                    #expect(mode.search(excluded).first?.title == "No matches")
                }
            } else {
                #expect(mode.search("").isEmpty)
            }
            h.mode = nil
        }
    }

    @Test func pdfReloadsReplaceTheIndexWithTheListing() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let h = SearchHost()
        let pdf = PDFExtension(host: h.host)
        defer { pdf.disable() }
        func load(_ folder: String, _ files: [String]) throws {
            let dir = root.appendingPathComponent(folder)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for file in files { try Data().write(to: dir.appendingPathComponent(file)) }
            let settings = try Config.parse("[extensions.pdf]\npaths = [\"\(dir.path)\"]")
            try pdf.apply(try #require(settings.extensions["pdf"]))
        }
        try load("first", ["Old.pdf", "Other.pdf"])
        try #require(pdf.commands.first).run()
        let mode = try #require(h.mode)
        #expect(mode.search("").first?.busy == true)
        try await h.waitForRefresh(mode.name)
        let old = mode.search("old")
        #expect(old.count == 1)
        try load("retired", ["Retired.pdf"])
        try load("final", ["New Book.PDF", "Notes.pdf"])
        try await h.waitForRefresh(mode.name)
        #expect(mode.search("new").first?.title == "New Book")
        #expect(mode.search("old").isEmpty)
        #expect(mode.search("retired").isEmpty)
        #expect(old.first?.title == "Old")
        try load("empty", [])
        try await h.waitForRefresh(mode.name)
        #expect(mode.search("").first?.title.hasPrefix("No PDFs in ") == true)
    }

    @Test func keePassListingsFollowTheOpenDatabaseAndPicker() async throws {
        let h = SearchHost()
        let ext = KeePassXCExtension(host: h.host)
        func configure(_ file: String, key: String = "") throws {
            let text = "[extensions.keepassxc]\ndatabase = \"\(file)\"\nkey_file = \"\(key)\""
            try ext.apply(try #require(Config.parse(text).extensions["keepassxc"]))
        }
        try configure("/fixture/first.kdbx")
        var reads = 0
        let mode = ext.listingMode {
            reads += 1
            let rows = ["Mail long\nMail\nWeb/\nWeb/Café\nRecycle Bin/Old", "Calendar", "Current"]
            guard reads <= rows.count else { return Subprocess.Output(code: 1, stdout: "", stderr: "Unexpected read") }
            return Subprocess.Output(code: 0, stdout: rows[reads - 1], stderr: "Ignored diagnostic")
        }
        h.mode = mode
        #expect(mode.search("").first?.busy == true)
        try await h.waitForRefresh(mode.name)
        #expect(mode.search("  ").count == 3)
        #expect(mode.search("mail").first?.title == "Mail")
        #expect(mode.search("cafe\u{301}").first?.title == "Web/Café")
        #expect(mode.search("old").isEmpty)
        #expect(mode.search("diagnostic").isEmpty)
        try configure("/fixture/first.kdbx")
        #expect(mode.search("mail").count == 2)
        #expect(reads == 1)
        try configure("/fixture/second.kdbx")
        #expect(mode.search("mail").first?.busy == true)
        try await h.waitForRefresh(mode.name)
        #expect(mode.search("mail").isEmpty)
        #expect(mode.search("cal").first?.title == "Calendar")
        try configure("/fixture/second.kdbx", key: "/fixture/alternate.key")
        #expect(mode.search("cal").first?.busy == true)
        try await h.waitForRefresh(mode.name)
        #expect(mode.search("cal").isEmpty)
        #expect(mode.search("cur").first?.title == "Current")
        #expect(reads == 3)
        ext.disable()
        #expect(mode.search("").isEmpty)
        try configure("/fixture/third.kdbx")
        #expect(mode.search("").isEmpty)
        #expect(reads == 3)
    }

    @Test func keePassDiscardsLateListingsAndRetriesInPlace() async throws {
        let h = SearchHost()
        let ext = KeePassXCExtension(host: h.host)
        defer { ext.disable() }
        let config = try Config.parse("[extensions.keepassxc]\ndatabase = \"/fixture/test.kdbx\"")
        try ext.apply(try #require(config.extensions["keepassxc"]))
        var delayed: CheckedContinuation<Void, Never>?
        let old = ext.listingMode {
            await withCheckedContinuation { delayed = $0; h.refreshes.append("started") }
            return Subprocess.Output(code: 0, stdout: "Stale", stderr: "")
        }
        h.mode = old
        #expect(old.search("").first?.busy == true)
        try await h.waitForRefresh("started")
        var reads = 0
        let current = ext.listingMode {
            reads += 1
            if reads == 1 { return Subprocess.Output(code: 1, stdout: "", stderr: "Unavailable") }
            return Subprocess.Output(code: 0, stdout: "Fresh", stderr: "")
        }
        h.mode = current
        #expect(current.search("").first?.busy == true)
        delayed?.resume()
        try await h.waitForRefresh(current.name)
        #expect(old.search("").isEmpty)
        let retry = try #require(current.search("").first)
        #expect(retry.title == "Unavailable")
        retry.action()
        try await h.waitForRefresh(current.name)
        #expect(current.search("").first?.busy == true)
        try await h.waitForRefresh(current.name)
        #expect(current.search("fresh").first?.title == "Fresh")
        #expect(current.search("stale").isEmpty)
        h.mode = nil
        #expect(current.search("").isEmpty)
        #expect(reads == 2)
    }

    @Test func historyLivesOnlyInTheOpenMode() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let exe = root.appendingPathComponent("synthetic-history")
        let fixture = #"[{"date":"2026-12-05T18:10:45Z","duration":4.2,"id":"a","text":"Test\nnotes"},{"date":"2026-12-04T09:00:00Z","duration":6,"id":"b","text":"Café"}]"#
        try Data("""
        #!/bin/sh
        [ "$1" = history ] && [ "$2" = --json ] || exit 1
        printf '%s' '\(fixture)'
        """.utf8).write(to: exe)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: exe.path)
        let h = SearchHost()
        let transcribe = TranscribeExtension(host: h.host)
        let first = transcribe.historyMode(exe.path)
        h.mode = first
        #expect(first.search("").first?.busy == true)
        h.mode = nil
        let next = transcribe.historyMode(exe.path)
        h.mode = next
        #expect(next.search("test").first?.busy == true)
        try await h.waitForRefresh(next.name)
        try fm.removeItem(at: exe)
        #expect(first.search("").isEmpty)
        #expect(next.search("").count == 2)
        #expect(next.search("notes test").first?.title == "Test notes")
        #expect(next.search("cafe\u{301}").first?.detail?().id == "b")
        #expect(next.search("missing").isEmpty)
        h.mode = nil
        #expect(next.search("").isEmpty)
        let missing = transcribe.historyMode(nil)
        h.mode = missing
        _ = missing.search("")
        try await h.waitForRefresh(missing.name)
        #expect(missing.search("").first?.title.hasPrefix("raymarch-transcribe not found") == true)
    }
}
