import Foundation
import Testing
@testable import RaymarchCore

@Suite struct FileSearchTests {
    @Test func queries() {
        #expect(FileSearch.query(for: "  ") == nil)
        #expect(FileSearch.query(for: "inv 2024") ==
            "(kMDItemFSName == \"inv*\"cdw || kMDItemFSName == \"2024*\"cdw) && kMDItemContentType != \"com.apple.application-bundle\"")
        #expect(FileSearch.escape("a\"b*c") == "a\\\"b\\*c")
    }

    @Test func noise() {
        let ex: Set = ["Library", "node_modules"]
        #expect(FileSearch.isNoise("/Users/me/Library/Caches/x.txt", excluded: ex))
        #expect(FileSearch.isNoise("/Users/me/p/.build/x.o", excluded: ex))
        #expect(FileSearch.isNoise("/Users/me/p/node_modules/a/README.md", excluded: ex))
        #expect(!FileSearch.isNoise("/Users/me/Documents/README.md", excluded: ex))
    }

    @Test func ranking() {
        let old = Date(timeIntervalSince1970: 0), new = Date()
        let hits = [FileSearch.Hit(path: "/a/my-report.pdf", lastUsed: new, modified: new),
                    FileSearch.Hit(path: "/a/report-old.pdf", lastUsed: old, modified: old),
                    FileSearch.Hit(path: "/a/report.pdf", lastUsed: old, modified: old)]
        #expect(FileSearch.rank(hits, for: "rep").map(\.name) == ["report.pdf", "report-old.pdf", "my-report.pdf"])
    }

    /// One note in three places, as a vault, a website's copy of it and a backup.
    @Test func copies() {
        let paths = ["/Users/me/Lab/site/content/Perturbation.md", "/Users/me/Backup/Perturbation.md", "/Users/me/Vault/Perturbation.md"]
        let hits = paths.map { FileSearch.Hit(path: $0, lastUsed: nil, modified: nil) }
        #expect(FileSearch.rank(hits, for: "pert", prefer: ["/Users/me/Vault", "/Users/me/Lab"]).map(\.path) == [paths[2], paths[0], paths[1]])
        // A folder that only starts with a preferred one's name is not under it.
        #expect(FileSearch.rank(hits, for: "pert", prefer: ["/Users/me/Back"]).map(\.path) == paths)
        // The copy opened from the launcher leads, wherever it is.
        #expect(FileSearch.rank(hits, for: "pert", prefer: ["/Users/me/Vault"]) { $0 == paths[1] ? 1 : 0 }.first?.path == paths[1])
    }

    @Test func nameWordsOutrankFolderWords() {
        let hits = [FileSearch.Hit(path: "/Users/me/projects/homelab", lastUsed: Date(), modified: Date()),
                    FileSearch.Hit(path: "/Users/me/home-project.md", lastUsed: nil, modified: nil)]
        #expect(FileSearch.rank(hits, for: "proj home").map(\.name) == ["home-project.md", "homelab"])
    }

    @Test func wordStarts() {
        let home = "/Users/me"
        func matches(_ path: String, _ text: String) -> Bool { FileSearch.matches(home + "/" + path, text, home: home) }
        #expect(matches("Invoice-2024.pdf", "inv 2024"))
        #expect(matches("my-report.pdf", "rep"))
        #expect(matches("Résumé/Café.pdf", "resume cafe"))
        #expect(matches("Cafe.pdf", "café"))
        #expect(matches("ScreenshotExtension.swift", "screen"))
        #expect(matches("ScreenshotExtension.swift", "ext"))
        #expect(!matches("prepare.txt", "rep"))
        // Words may be in folders, in any order, but one must be in the name.
        #expect(matches("Lab/projects/homelab", "proj home"))
        #expect(matches("Lab/projects/homelab/README.md", "read home proj"))
        #expect(!matches("Lab/projects/homelab/README.md", "proj home"))
        #expect(!matches("Lab/projects/homelab", "proj home xyz"))
        #expect(!matches("Lab/reprojects/homelab", "proj home"))
        #expect(FileSearch.folders(above: "/Users/me/Lab/projects/a.md", home: home) == ["/Users/me/Lab/projects", "/Users/me/Lab"])
        #expect(FileSearch.folders(above: "/tmp/a.md", home: home) == [])
        // The home folder's own path is not searched.
        #expect(!matches("notes.txt", "users notes"))
        #expect(FileSearch.folder(of: "/Users/me/Documents/a.txt", home: "/Users/me") == "~/Documents")
        #expect(FileSearch.folder(of: "/tmp/a.txt", home: "/Users/me") == "/tmp")
    }
}
