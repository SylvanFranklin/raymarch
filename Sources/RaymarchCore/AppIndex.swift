import Foundation

public struct AppEntry: Hashable {
    public let name: String
    public let path: String
    public init(name: String, path: String) {
        // Names and paths come from Foundation as bridged strings, which are slow to hash and compare;
        // they are looked up on every redraw, so they are kept as native ones.
        var name = name, path = path
        name.makeContiguousUTF8()
        path.makeContiguousUTF8()
        self.name = name
        self.path = path
    }
}

public enum AppIndex {
    /// Finds .app bundles under the given directories, not descending into bundles themselves.
    /// A path that is itself a .app bundle (e.g. Finder, which lives in CoreServices) is listed as it is.
    public static func scan(paths: [String], maxDepth: Int) -> [AppEntry] {
        let fm = FileManager.default
        var seen = Set<String>()
        var out: [AppEntry] = []

        // The directory listing already carries each entry's type, so plain folders need no extra stat.
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        let resourceKeys = Set(keys)
        func walk(_ dir: String, _ depth: Int) {
            guard let items = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: dir, isDirectory: true),
                                                         includingPropertiesForKeys: keys,
                                                         options: []) else { return }
            for url in items {
                let item = url.lastPathComponent
                guard !item.hasPrefix(".") else { continue }
                let path = (dir as NSString).appendingPathComponent(item)
                let values = try? url.resourceValues(forKeys: resourceKeys)
                if item.hasSuffix(".app") {
                    let real = values?.isSymbolicLink == true ? (path as NSString).resolvingSymlinksInPath : path
                    if seen.insert(real).inserted {
                        out.append(AppEntry(name: String(item.dropLast(4)), path: path))
                    }
                } else if depth < maxDepth {
                    if values?.isSymbolicLink == true {
                        var isDir: ObjCBool = false
                        if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue { walk(path, depth + 1) }
                    } else if values?.isDirectory == true {
                        walk(path, depth + 1)
                    }
                }
            }
        }

        for p in paths {
            let path = (p as NSString).expandingTildeInPath
            if path.hasSuffix(".app") {
                let real = (path as NSString).resolvingSymlinksInPath
                if fm.fileExists(atPath: real), seen.insert(real).inserted {
                    out.append(AppEntry(name: String((path as NSString).lastPathComponent.dropLast(4)), path: path))
                }
            } else {
                walk(path, 0)
            }
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func search(_ query: String, in entries: [AppEntry], limit: Int) -> [AppEntry] {
        let index = SearchIndex(names: entries.map(\.name))
        return index.rank(query).prefix(limit).map { entries[$0] }
    }
}

public enum Fuzzy {
    /// Items matching the query, best first; ties go to the shorter name. An empty query matches nothing.
    /// `boost` adds to an item's match score, e.g. for launch frequency.
    public static func rank<T>(_ query: String, _ items: [T], limit: Int, name: (T) -> String,
                               boost: (T) -> Int = { _ in 0 }) -> [T] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        var hits: [(item: T, score: Int, length: Int)] = []
        hits.reserveCapacity(items.count)
        for item in items {
            let n = name(item)
            if let s = score(lowercased: q, n.lowercased()) { hits.append((item, s + boost(item), n.utf8.count)) }
        }
        hits.sort { $0.score != $1.score ? $0.score > $1.score : $0.length < $1.length }
        return hits.prefix(limit).map(\.item)
    }

    /// search.any_word_order: a query of two or more words that doesn't match as written matches a name
    /// that each of its words matches, in any order.
    public static var anyWordOrder = true

    /// Higher is better; nil means no match. Prefix > word start > substring > subsequence > words in
    /// any order. A space in the query also matches a separator (: - _ . /), so "raymarch restart" finds
    /// "raymarch:restart", and the subsequence step skips the query's spaces. With `anyWordOrder`,
    /// "import p" finds "passwords:import": 1 to 301, a tenth of the worst word's score.
    public static func score(_ query: String, _ candidate: String) -> Int? {
        score(lowercased: query.lowercased(), candidate.lowercased())
    }

    /// `score` for a query and candidate that are already lowercased, so a search lowercases its query once.
    static func score(lowercased q: String, _ c: String) -> Int? {
        // Nearly every name and query is ASCII, where bytes are characters and nothing needs allocating.
        let fast: Int?? = q.utf8.withContiguousStorageIfAvailable { qb in
            c.utf8.withContiguousStorageIfAvailable { cb -> Int?? in
                isASCII(qb) && isASCII(cb) ? .some(score(ascii: qb, cb)) : nil
            } ?? nil
        } ?? nil
        if let fast { return fast }
        return score(characters: q, c)
    }

    /// Characters between words in a name: space - _ . : /
    @inline(__always)
    static func isSeparator(_ b: UInt8) -> Bool { b == 0x20 || b == 0x2D || b == 0x5F || b == 0x2E || b == 0x3A || b == 0x2F }

    @inline(__always)
    static func same(_ q: UInt8, _ c: UInt8) -> Bool { q == c || (q == 0x20 && isSeparator(c)) }

    static func isSeparator(_ ch: Character) -> Bool { ch == " " || ch == "-" || ch == "_" || ch == "." || ch == ":" || ch == "/" }

    @inline(__always)
    static func isASCII(_ b: UnsafeBufferPointer<UInt8>) -> Bool {
        var or: UInt8 = 0
        for x in b { or |= x }
        return or < 0x80
    }

    /// Spaces can stand for separators or be skipped altogether. A missing bit for
    /// anything else rules out both ordered matching and the any-word-order fallback.
    static func requiredBytes(_ query: [UInt8]) -> UInt64 {
        query.reduce(0) { $1 == 32 ? $0 : $0 | (1 &<< $1) }
    }

    /// The score for lowercased ASCII bytes; the same rules as `score(characters:)`.
    @inline(__always)
    static func score(ascii q: UnsafeBufferPointer<UInt8>, _ c: UnsafeBufferPointer<UInt8>) -> Int? {
        if let s = ordered(ascii: q, c) { return s }
        guard anyWordOrder, q.contains(0x20) else { return nil }
        var worst = Int.max, words = 0, i = 0
        let n = q.count
        while i < n {
            if q[i] == 0x20 { i += 1; continue }
            var j = i
            while j < n && q[j] != 0x20 { j += 1 }
            guard let s = ordered(ascii: UnsafeBufferPointer(rebasing: q[i..<j]), c) else { return nil }
            worst = min(worst, s)
            words += 1
            i = j
        }
        return words > 1 ? 1 + worst / 10 : nil
    }

    /// The score of the query as written.
    @inline(__always)
    static func ordered(ascii q: UnsafeBufferPointer<UInt8>, _ c: UnsafeBufferPointer<UInt8>) -> Int? {
        let n = q.count, m = c.count
        if n == 0 { return 0 }
        if n > m { return nil }
        // First occurrence as a substring: at the start, after a separator, or anywhere.
        let first = q[0], lastStart = m - n
        var i = 0
        while i <= lastStart {
            if same(first, c[i]) {
                var j = 1
                while j < n && same(q[j], c[i + j]) { j += 1 }
                if j == n {
                    if i == 0 { return 3000 }
                    return isSeparator(c[i - 1]) ? 2000 : 1000
                }
            }
            i += 1
        }
        // Subsequence: reward word-start hits, penalize gaps.
        var qi = 0, score = 500, last = -1, idx = 0
        while idx < m && qi < n {
            if q[qi] == 0x20 { qi += 1; continue }
            if c[idx] == q[qi] {
                if last >= 0 { score -= (idx - last - 1) * 3 }
                if idx == 0 || isSeparator(c[idx - 1]) { score += 10 }
                last = idx
                qi += 1
            }
            idx += 1
        }
        while qi < n && q[qi] == 0x20 { qi += 1 }
        return qi == n ? max(score, 1) : nil
    }

    static func score(characters q: String, _ c: String) -> Int? {
        if let s = ordered(characters: q, c) { return s }
        guard anyWordOrder else { return nil }
        let words = q.split(separator: " ")
        guard words.count > 1 else { return nil }
        var worst = Int.max
        for w in words {
            guard let s = ordered(characters: String(w), c) else { return nil }
            worst = min(worst, s)
        }
        return 1 + worst / 10
    }

    static func ordered(characters q: String, _ c: String) -> Int? {
        if q.isEmpty { return 0 }
        let qs = Array(q), cs = Array(c)
        if qs.count > cs.count { return nil }
        do {
            for i in 0...(cs.count - qs.count) {
                var j = 0
                while j < qs.count && (qs[j] == cs[i + j] || (qs[j] == " " && isSeparator(cs[i + j]))) { j += 1 }
                if j == qs.count { return i == 0 ? 3000 : isSeparator(cs[i - 1]) ? 2000 : 1000 }
            }
        }
        // Subsequence: reward word-start hits, penalize gaps.
        let wanted = qs.filter { $0 != " " }
        var qi = 0, score = 500, last = -1
        for (idx, ch) in cs.enumerated() where qi < wanted.count && ch == wanted[qi] {
            if last >= 0 { score -= (idx - last - 1) * 3 }
            if idx == 0 || isSeparator(cs[idx - 1]) { score += 10 }
            last = idx
            qi += 1
        }
        return qi == wanted.count ? max(score, 1) : nil
    }
}

/// A fixed list of names prepared for searching on every keystroke, lowercased once into one byte buffer.
public struct SearchIndex: Sendable {
    package enum Backend: String {
        case swift = "Swift", blood = "Blood"

        #if RAYMARCH_BLOOD
        package static let preferred: Backend = ProcessInfo.processInfo.environment["RAYMARCH_SEARCH"] == "swift" ? .swift : .blood
        #else
        package static let preferred: Backend = .swift
        #endif
    }

    /// Preserve one byte per grapheme, so separators and gap penalties work unchanged in Blood.
    /// ASCII is literal. Each index assigns 0x80...0xFE to distinct characters, keeping 0xFF
    /// for gaps that may never compare equal to a query byte. If a query needs a character
    /// outside this alphabet, Swift can still compare the original strings without collisions.
    private struct Alphabet: Sendable {
        private var codes: [Character: UInt8] = [:]

        mutating func append(_ name: String, to bytes: inout [UInt8]) {
            for ch in name.precomposedStringWithCanonicalMapping {
                // CRLF is one grapheme and Swift reports its asciiValue as LF.
                if ch == "\r\n" { bytes.append(0xFF) }
                else if let ascii = ch.asciiValue { bytes.append(ascii) }
                else if let code = codes[ch] { bytes.append(code) }
                else if codes.count < 127 {
                    let code = UInt8(128 + codes.count)
                    codes[ch] = code
                    bytes.append(code)
                } else { bytes.append(0xFF) }
            }
        }

        func encode(_ text: String) -> [UInt8]? {
            var result: [UInt8] = []
            for ch in text.precomposedStringWithCanonicalMapping {
                guard let code = ch.asciiValue ?? codes[ch] else { return nil }
                result.append(code)
            }
            // A Unicode query may normalize entirely to ASCII. Preserve character-based
            // comparison with ASCII-only names (especially their CRLF graphemes).
            return result.contains { $0 >= 128 } ? result : nil
        }
    }

    private let alphabet: Alphabet
    public let count: Int
    /// One byte per character for indexed searches. Name i is bytes[starts[i]..<starts[i + 1]].
    private let bytes: [UInt8]
    private let starts: [UInt64]
    /// Length of each name as written, the tie-break between equal scores.
    private let lengths: [Int]
    private let fitsPackedKeys: Bool
    /// Non-ASCII names for the Swift fallback; "" for the rest.
    private let lowered: [String]
    /// A bit for each byte modulo 64. A missing bit rules out a match before fuzzy scoring.
    private let masks: [UInt64]

    public init(names: [String]) {
        count = names.count
        var bytes: [UInt8] = [], starts: [UInt64] = [0], lengths: [Int] = [], lowered: [String] = []
        var masks: [UInt64] = []
        var alphabet = Alphabet()
        for name in names {
            let low = name.lowercased()
            let isASCII = low.utf8.allSatisfy { $0 < 0x80 }
            let start = bytes.count
            if isASCII { bytes.append(contentsOf: low.utf8) }
            else { alphabet.append(low, to: &bytes) }
            starts.append(UInt64(bytes.count))
            lengths.append(name.utf8.count)
            lowered.append(isASCII ? "" : low)
            masks.append(bytes[start...].reduce(0) { $0 | (1 &<< $1) })
        }
        fitsPackedKeys = count <= 0x100_0000 && lengths.allSatisfy { $0 <= 0xFFFFF }
        self.masks = masks
        self.alphabet = alphabet
        (self.bytes, self.starts, self.lengths, self.lowered) = (bytes, starts, lengths, lowered)
    }

    /// Indices of the names matching the query, best first, exactly as `Fuzzy.rank` orders them (equal
    /// score and length keep the list's order). `boost` is empty or holds one bonus per name.
    public func rank(_ query: String, boost: [Int] = []) -> [Int] {
        rank(query, boost: boost, using: .preferred)
    }

    package func rank(_ query: String, boost: [Int], using backend: Backend) -> [Int] {
        // Transcripts have no length limit. Never truncate their tie-break or a large list's indices.
        guard fitsPackedKeys else { return sortedHits(query, boost: boost, shorterFirst: true, using: backend) }
        let boosted = boost.count == count
        // One sortable word per hit: inverted score, then length, then position in the list.
        var keys: [UInt64] = []
        var overflow = false
        keys.reserveCapacity(count)
        matches(query, using: backend) { i, s in
            let total = s + (boosted ? boost[i] : 0)
            guard (0...0xFFFF).contains(total) else { overflow = true; return }
            keys.append(UInt64(0xFFFF - total) << 44 | UInt64(lengths[i]) << 24 | UInt64(i))
        }
        // A long pasted query can collect thousands of word-start bonuses. Re-rank only that
        // exceptional batch at full width, preserving the original scores instead of clipping them.
        if overflow { return sortedHits(query, boost: boost, shorterFirst: true, using: backend) }
        keys.sort()
        return keys.map { Int($0 & 0xFF_FFFF) }
    }

    /// Actions and clipboard entries keep their original order for equal scores, regardless of length.
    package func rankByScore(_ query: String, using backend: Backend = .preferred) -> [Int] {
        sortedHits(query, boost: [], shorterFirst: false, using: backend)
    }

    private func sortedHits(_ query: String, boost: [Int], shorterFirst: Bool, using backend: Backend) -> [Int] {
        var hits: [(index: Int, score: Int)] = []
        hits.reserveCapacity(count)
        matches(query, using: backend) { i, score in
            hits.append((i, score + (boost.count == count ? boost[i] : 0)))
        }
        // Both matchers emit in input order and Swift's sort is stable.
        hits.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            return shorterFirst && lengths[a.index] < lengths[b.index]
        }
        return hits.map(\.index)
    }

    /// Calls `hit` in list order. Return the backend that ran so checks can distinguish a fallback.
    @discardableResult
    @inline(__always)
    package func matches(_ query: String, using backend: Backend = .preferred,
                         _ hit: (_ index: Int, _ score: Int) -> Void) -> Backend {
        // Trim and lowercase an ASCII query in place; anything else goes through Foundation.
        var q: [UInt8] = []
        var qASCII = query.utf8.allSatisfy { $0 < 0x80 }
        if qASCII {
            q.reserveCapacity(query.utf8.count)
            for b in query.utf8 { q.append(b >= 0x41 && b <= 0x5A ? b | 0x20 : b) }
            while let l = q.last, l == 0x20 || l == 0x09 { q.removeLast() }
            let lead = q.prefix { $0 == 0x20 || $0 == 0x09 }.count
            if lead > 0 { q.removeFirst(lead) }
        } else {
            q = Array(query.trimmingCharacters(in: .whitespaces).lowercased().utf8)
            qASCII = q.allSatisfy { $0 < 0x80 }
        }
        guard !q.isEmpty, count > 0 else { return .swift }
        let project = qASCII && !q.contains(13)
        let required = Fuzzy.requiredBytes(q)
        let text = project ? "" : String(decoding: q, as: UTF8.self)
        #if RAYMARCH_BLOOD
        if project, backend == .blood,
           BloodSearch.matches(q, in: bytes, starts: starts, masks: masks, required: required,
                               anyWordOrder: Fuzzy.anyWordOrder, hit) { return .blood }
        if !qASCII, backend == .blood, !q.contains(13), let encoded = alphabet.encode(text),
           BloodSearch.matches(encoded, in: bytes, starts: starts, masks: masks, required: Fuzzy.requiredBytes(encoded),
                               anyWordOrder: Fuzzy.anyWordOrder, hit) { return .blood }
        #endif
        // A non-ASCII query can still equal ASCII by canonical equivalence (e.g. U+037E and ";").
        let equivalentASCII = !qASCII && text.precomposedStringWithCanonicalMapping.utf8.allSatisfy { $0 < 128 }
        bytes.withUnsafeBufferPointer { all in
            q.withUnsafeBufferPointer { qb in
                for i in 0..<count {
                    let s: Int?
                    if project || (qASCII && lowered[i].isEmpty) {
                        if masks[i] & required != required { continue }
                        let range = Int(starts[i])..<Int(starts[i + 1])
                        s = Fuzzy.score(ascii: qb, UnsafeBufferPointer(rebasing: all[range]))
                    } else if lowered[i].isEmpty {
                        guard equivalentASCII else { continue }
                        let range = Int(starts[i])..<Int(starts[i + 1])
                        s = Fuzzy.score(characters: text, String(decoding: all[range], as: UTF8.self))
                    } else {
                        s = Fuzzy.score(characters: text, lowered[i])
                    }
                    if let s { hit(i, s) }
                }
            }
        }
        return .swift
    }
}

/// Lowercased texts end to end, so finding the ones that contain a substring is one pass over one buffer.
struct Corpus: Sendable {
    private let bytes: [UInt8]
    /// Text `i` is `bytes[ends[i - 1]..<ends[i]]`.
    private let ends: [Int]

    init(_ texts: [String]) {
        var bytes: [UInt8] = [], ends: [Int] = []
        for t in texts {
            bytes.append(contentsOf: t.utf8)
            ends.append(bytes.count)
        }
        (self.bytes, self.ends) = (bytes, ends)
    }

    /// Calls `found` with the position of each text containing `needle`, in order, once each.
    func each(containing needle: some StringProtocol, _ found: (Int) -> Void) {
        let needle = Array(needle.utf8)
        guard !needle.isEmpty, needle.count <= bytes.count else { return }
        bytes.withUnsafeBytes { hay in
            needle.withUnsafeBytes { pin in
                var from = 0, i = 0
                while let at = ByteSearch.first(pin, in: hay, from: from) {
                    while ends[i] <= at { i += 1 }
                    // A match running past the end of its text belongs to none.
                    if at + pin.count <= ends[i] { found(i); from = ends[i] } else { from = at + 1 }
                }
            }
        }
    }
}
