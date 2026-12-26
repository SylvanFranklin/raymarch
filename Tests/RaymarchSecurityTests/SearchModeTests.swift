import Foundation
import RaymarchCore
import Testing
@testable import Raymarch

@MainActor
private final class SearchHost {
    var mode: PanelMode? { willSet { mode?.onLeave?() } }
    var refreshes: [String] = []
    lazy var host = ExtensionHost(
        present: { [unowned self] new, _ in mode = new },
        show: { [unowned self] new, _ in mode = new },
        root: { [unowned self] _ in mode = nil },
        setQuery: { _ in }, refresh: { [unowned self] in refreshes.append($0) },
        paste: {}, symbol: { _, fallback in fallback }, iconPoints: { 24 }, warming: { false },
        catalog: { ([], [], [:]) }, uses: { _ in 0 }, catalogRows: { _, _ in [] },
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
