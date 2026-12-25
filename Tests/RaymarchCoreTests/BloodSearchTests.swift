import Testing
@testable import RaymarchCore

@Suite struct BloodSearchTests {
    @Test func characterQueriesAndEmptyIndexesStayInSwift() {
        let index = SearchIndex(names: ["Café", "a👩‍💻b", "a\r\nb"])
        for query in ["café", "👩‍💻", "\r\n", " \t "] {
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
