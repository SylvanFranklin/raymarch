import Testing
@testable import RaymarchCore

@Suite struct BloodSearchTests {
    @Test func catalogsPrepareOnceAndResultsRetainTheRightRows() {
        var projected = 0
        func prepare(_ names: [String]) -> SearchCatalog<String> {
            SearchCatalog(names) { projected += 1; return $0 }
        }
        var catalog = prepare(["Report draft", "Report", "Notes"])
        let first = catalog.search("rep")
        for _ in 0..<10 {
            for query in ["r", "re", "rep", "report", "rt", "draft report", ""] {
                #expect(!catalog.search(query).isEmpty)
            }
        }
        #expect(projected == 3)
        #expect(Array(catalog.search(" \t ")) == catalog.items)
        #expect(catalog.search(" \t ", trimBlank: false).isEmpty)
        #expect(Array(catalog.search("", trimBlank: false)) == catalog.items)
        catalog = prepare(["Notes", "New report", "Other"])
        #expect(Array(catalog.search("rep")) == ["New report"])
        #expect(Array(first) == ["Report", "Report draft"])
        #expect(projected == 6)
    }

    @Test func bothTieRulesMatchPlainSwiftIncludingCanonicalQueries() {
        let names = ["x; long", "x;", "x\u{37e}", "x;", "x\r\ny", "x👩‍💻y", "x y", "é", "e\u{301}", "x\u{1fef}", "x`"]
        let index = SearchIndex(names: names)
        for query in ["x", " X ", ";", "\u{37e}", "`", "\u{1fef}", "e\u{301}", "xy", "y x", "\r\n", "👩‍💻", "no"] {
            let short = Fuzzy.rank(query, Array(names.indices), limit: .max, name: { names[$0] })
            let scores = names.indices.compactMap { i in
                Fuzzy.score(query.trimmingCharacters(in: .whitespaces), names[i]).map { (i, $0) }
            }.sorted { $0.1 > $1.1 }.map(\.0)
            for backend in [SearchIndex.Backend.swift, .blood] {
                #expect(index.rank(query, boost: [], using: backend) == short)
                #expect(index.rankByScore(query, using: backend) == scores)
            }
        }
    }

    @Test func veryLongTextUsesFullUTF8LengthForTies() {
        let text = "transcript " + String(repeating: "x", count: 1 << 20)
        let index = SearchIndex(names: [text + "a", text, text])
        for backend in [SearchIndex.Backend.swift, .blood] {
            #expect(index.rank("transcript", boost: [], using: backend) == [1, 2, 0])
            #expect(index.rankByScore("transcript", using: backend) == [0, 1, 2])
        }
    }

    @Test func largeSubsequenceBonusesDoNotTurnIntoLengthTies() {
        let query = String(repeating: "a", count: 10_000)
        let tail = String(repeating: "-a", count: 9_998)
        let names = ["aa" + tail, "a-a" + tail]
        let index = SearchIndex(names: names)
        let expected = Fuzzy.rank(query, [0, 1], limit: 2, name: { names[$0] })
        #expect(expected == [1, 0])
        for backend in [SearchIndex.Backend.swift, .blood] {
            #expect(index.rank(query, boost: [], using: backend) == expected)
        }
    }

    @Test func unpackableQueriesAndEmptyIndexesStayInSwift() {
        let index = SearchIndex(names: ["Café", "a👩‍💻b", "a\r\nb"])
        for query in ["missing 🐋", "\r\n", " \t "] {
            let backend = index.matches(query, using: .blood) { _, _ in }
            #expect(backend == .swift)
        }
        let empty = SearchIndex(names: []).matches("a", using: .blood) { _, _ in Issue.record("Unexpected hit") }
        #expect(empty == .swift)
        #if !RAYMARCH_BLOOD
        #expect(SearchIndex.Backend.preferred == .swift)
        let backend = index.matches("caf", using: .blood) { _, _ in }
        #expect(backend == .swift)
        #endif
    }

    #if RAYMARCH_BLOOD
    @Test func packedGraphemesKeepScoresAndCanonicalMatches() {
        let names = ["Café", "Cafe\u{301}", "cafe", "abc👩‍💻é", "a\r\n👩‍💻b", "季報/研究", "研究 - 季報",
                     "📜-👩‍💻", "Ångström", "👩‍💻 report", "a\u{37e}é", "A;É", "a\r\nÉ", "Γειά", "한글"]
        let index = SearchIndex(names: names)
        for query in [" café ", "CAFE\u{301}", "é", "👩‍💻", "a👩‍💻b", "👩‍💻 📜", "研究", "季報 研究",
                      "研季", "Ång", "Åö", "a;é", "a\u{37e}é", "\né", "Γειά", "한"] {
            let expected = names.indices.compactMap { i in
                Fuzzy.score(query.trimmingCharacters(in: .whitespaces), names[i]).map { (i, $0) }
            }
            var hits: [(Int, Int)] = []
            let actual = index.matches(query, using: .blood) { hits.append(($0, $1)) }
            #expect(actual == .blood, "query \(query)")
            #expect(hits.elementsEqual(expected, by: ==), "query \(query)")
            #expect(index.rank(query, boost: [], using: .blood) == index.rank(query, boost: [], using: .swift))
        }
    }

    @Test func moreGraphemesThanCodesUseTheCharacterFallbackWithoutAliasing() {
        let names = (0..<256).map { "report " + String(UnicodeScalar(0x4E00 + $0)!) }
        let index = SearchIndex(names: names)
        for i in [0, 64, 126, 127, 128, 255] {
            let query = String(names[i].suffix(1))
            var hits: [Int] = []
            let actual = index.matches(query, using: .blood) { j, _ in hits.append(j) }
            #expect(actual == (i < 127 ? .blood : .swift))
            #expect(hits == [i])
        }
    }

    @Test func scoresAndOrderMatchSwift() {
        // Reproducible mixed queries, including spaces, separators and bytes with colliding masks.
        var seed: UInt64 = 4466223
        func pick(_ count: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1
            return Int(seed >> 32) % count
        }
        let alphabet = Array("a!bcdDeFghi rSt :-_. /\t".utf8)
        func text(_ length: Int) -> String {
            String(decoding: (0..<pick(length)).map { _ in alphabet[pick(alphabet.count)] }, as: UTF8.self)
        }
        var names = ["", "System Settings", "Settings", "Settings", "Activity Monitor", "Import Photos",
                     "a👩‍💻b", "a\r\n🍐b", "aé/b", "cafe\u{301}", "a\0b", "passwords:import",
                     "a" + String(repeating: "x", count: 200) + "b"]
        names += CommandDescriptions.all.keys.sorted()
        names += (0..<128).map { _ in text(48) }
        let index = SearchIndex(names: names)
        let boosts = names.indices.map { ($0 * 37) % 200 }
        var queries = ["S", "a", " set ", "sys set", "actmon", "import  p", "p import", "spot play", "a b", "b a",
                       "ab", "a\0b", "caf", "zzzz", "raymarch restart", "\tset", String(repeating: "a", count: 1024)]
        let letters = Array("abc!defghiRst")
        queries += (0..<1000).map { _ in String(letters[pick(letters.count)]) + text(13) }
        for query in queries {
            var swift: [(Int, Int)] = [], blood: [(Int, Int)] = []
            index.matches(query, using: .swift) { swift.append(($0, $1)) }
            let backend = index.matches(query, using: .blood) { blood.append(($0, $1)) }
            #expect(backend == .blood)
            #expect(blood.elementsEqual(swift, by: ==), "query \(query.debugDescription)")
            #expect(index.rank(query, boost: boosts, using: .blood) == index.rank(query, boost: boosts, using: .swift))
        }
    }

    @Test func failedBatchDoesNotDeliverPartialResults() {
        // The first entry matches. An invalid second range must discard the whole batch.
        var seen = 0
        let ok = BloodSearch.matches([97], in: [97, 98], starts: [0, 1, 3, 2], masks: [.max, .max, .max],
                                     required: 0, anyWordOrder: true) { _, _ in seen += 1 }
        #expect(!ok)
        #expect(seen == 0)
    }

    @Test func parallelCallsKeepSeparateResults() async {
        let index = SearchIndex(names: ["Activity Monitor", "Safari", "App Store", "Terminal"])
        await withTaskGroup(of: Bool.self) { group in
            for i in 0..<64 {
                group.addTask {
                    let target = i % 4
                    let query = ["actmon", "saf", "app", "term"][target]
                    var found: [Int] = []
                    let backend = index.matches(query, using: .blood) { j, _ in found.append(j) }
                    return backend == .blood && found == [target]
                }
            }
            for await ok in group { #expect(ok) }
        }
    }
    #endif
}
