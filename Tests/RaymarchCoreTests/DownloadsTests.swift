import Foundation
import Testing
@testable import RaymarchCore

@Suite struct DownloadsTests {
    @Test func lastIsTheOneAddedLast() {
        let now = Date()
        let entries = [Downloads.Entry(path: "/d/b.zip", added: now), Downloads.Entry(path: "/d/old.pdf", added: now - 60),
                       Downloads.Entry(path: "/d/a.zip", added: now)]
        #expect(Downloads.last(entries)?.path == "/d/a.zip")
        #expect(Downloads.last([]) == nil)
    }

    @Test func entriesSkipHiddenAndPartial() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("raymarch-downloads-\(UUID().uuidString)").resolvingSymlinksInPath()
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root.appendingPathComponent("folder/inner"), withIntermediateDirectories: true)
        for name in ["a.zip", ".DS_Store", "b.zip.crdownload", "c.DOWNLOAD", "folder/inner/deep.txt"] {
            try Data().write(to: root.appendingPathComponent(name))
        }
        let names = Downloads.entries(in: root.path).map { ($0.path as NSString).lastPathComponent }.sorted()
        #expect(names == ["a.zip", "folder"])
        #expect(Downloads.entries(in: root.path + "/none").isEmpty)
        #expect(Config.standard.extensions["downloads"]?.enabled == false)
        #expect(try Config.standard.extensions["downloads"]?.string("path") == "~/Downloads")
    }
}
