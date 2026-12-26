import Foundation
import Testing
@testable import RaymarchCore

/// Synthetic data only. Check full result order in every build. Opt in to larger release
/// measurements without introducing wall-clock pass/fail gates on shared builders.
@Suite struct SearchPerformanceTests {
    let measure = ProcessInfo.processInfo.environment["RAYMARCH_BENCH_SEARCH_MODES"] == "1"

    @Test func typingThroughPDFsAndHistory() throws {
        let stems = ["Quarterly Report", "Project-Archive", "Meeting_Notes", "Café proposals",
                     "Research.Updates", "2026/Line Items", "Annual Report", "Chapter 👋"]
        let docs = (0..<(measure ? 6_000 : 192)).map { i in
            PDFs.Doc(path: "/fixture/\(i % 7)/\(stems[i % stems.count]) \(i % 117).PDF",
                     modified: Date(timeIntervalSince1970: Double(i)))
        }
        let files = PDFs.catalog(docs)
        try check("PDFs", files, name: \.name, id: \.path,
                  queries: ["r", "re", "rep", "report", "q rep", "notes meet", "a", "ch", "caf", "proj arch", "zzz"])

        try check("PDFs Unicode", files, name: \.name, id: \.path,
                  queries: ["café", "CAFE\u{301}", "👋", "👋 chapter"])

        let lines = ["Review the project archive before Friday.", "Meeting notes\nand follow-up items",
                     "Plan the next quarterly report", "Ideas for the café 👩‍💻", "研究 progress and updates"]
        let transcripts = (0..<(measure ? 1_200 : 64)).map { i in
            Transcript(id: String(i), date: Date(timeIntervalSince1970: Double(i)), duration: 60,
                       text: String(repeating: lines[i % lines.count] + " ", count: 8) + "Item \(i)")
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let catalog = Transcripts.catalog(try encoder.encode(transcripts))
        try #require(catalog.items.count == transcripts.count)
        try check("Transcripts", catalog, name: \.text, id: \.id,
                  queries: ["m", "me", "meet", "meeting", "notes", "follow up", "a", "itm 12", "progress", "zzzz"])
        try check("Transcripts Unicode", catalog, name: \.text, id: \.id,
                  queries: ["café", "👩‍💻", "研", "研究", "究 up"])
    }

    private func check<Row: Equatable>(_ label: String, _ catalog: SearchCatalog<Row>,
                                       name: @escaping (Row) -> String, id: @escaping (Row) -> String,
                                       queries: [String]) throws {
        #if RAYMARCH_BLOOD
        let engines: [SearchIndex.Backend] = [.swift, .blood]
        #else
        let engines: [SearchIndex.Backend] = [.swift]
        #endif
        func original(_ query: String) -> [Row] {
            Fuzzy.rank(query, catalog.items, limit: .max, name: name)
        }
        for q in queries {
            let expected = original(q)
            for engine in engines {
                let actual = catalog.index.matches(q, using: engine) { _, _ in }
                try #require(actual == engine)
                let rows = catalog.search(q, using: engine)
                #expect(rows.elementsEqual(expected), "\(label), \(engine), query \(q)")
            }
        }
        guard measure else { return }

        // Consume the same part of each result the panel needs immediately. Rotate the order
        // after each batch of edits and discard the first two warmups.
        func consume<C: Collection>(_ rows: C) -> Int where C.Element == Row {
            rows.count &+ (rows.first.map { id($0).utf8.count } ?? 0)
        }
        var runs: [(String, (String) -> Int)] = [("Unprepared Swift", { consume(original($0)) })]
        for engine in engines {
            runs.append((engine.rawValue, { consume(catalog.search($0, using: engine)) }))
        }
        var times = [[Double]](repeating: [], count: runs.count)
        var checksums = [Int](repeating: 0, count: runs.count)
        for round in 0..<13 {
            for offset in runs.indices {
                let i = (round + offset) % runs.count
                let start = DispatchTime.now().uptimeNanoseconds
                for q in queries { checksums[i] &+= runs[i].1(q) }
                let elapsed = DispatchTime.now().uptimeNanoseconds - start
                if round >= 2 { times[i].append(Double(elapsed) / Double(queries.count) / 1000) }
            }
        }
        #expect(Set(checksums).count == 1)
        for i in runs.indices {
            print(String(format: "%@ (%d), %@ median %.1f µs/query", label, catalog.items.count,
                         runs[i].0, times[i].sorted()[times[i].count / 2]))
        }
    }
}
