import Foundation

public struct AppEntry: Hashable {
    public let name: String
    public let path: String
    public init(name: String, path: String) { self.name = name; self.path = path }
}

public enum AppIndex {
    /// Finds .app bundles under the given directories, not descending into bundles themselves.
    public static func scan(paths: [String], maxDepth: Int) -> [AppEntry] {
        let fm = FileManager.default
        var seen = Set<String>()
        var out: [AppEntry] = []

        // The directory listing already carries each entry's type, so plain folders need no extra stat.
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        func walk(_ dir: String, _ depth: Int) {
            guard let items = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: dir, isDirectory: true),
                                                         includingPropertiesForKeys: keys,
                                                         options: []) else { return }
            for url in items {
                let item = url.lastPathComponent
                guard !item.hasPrefix(".") else { continue }
                let path = (dir as NSString).appendingPathComponent(item)
                let values = try? url.resourceValues(forKeys: Set(keys))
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

        for p in paths { walk((p as NSString).expandingTildeInPath, 0) }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func search(_ query: String, in entries: [AppEntry], limit: Int) -> [AppEntry] {
        Fuzzy.rank(query, entries, limit: limit, name: \.name)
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

    /// Higher is better; nil means no match. Prefix > word start > substring > subsequence.
    public static func score(_ query: String, _ candidate: String) -> Int? {
        score(lowercased: query.lowercased(), candidate.lowercased())
    }

    /// `score` for a query and candidate that are already lowercased, so a search lowercases its query once.
    static func score(lowercased q: String, _ c: String) -> Int? {
        if q.isEmpty { return 0 }
        if c.hasPrefix(q) { return 3000 }
        if let r = c.range(of: q) {
            let before = c[..<r.lowerBound].last
            return before.map { $0 == " " || $0 == "-" || $0 == "_" || $0 == "." } == true ? 2000 : 1000
        }
        // Subsequence: reward word-start hits, penalize gaps.
        let cs = Array(c)
        var qi = q.startIndex, score = 500, last = -1
        for (idx, ch) in cs.enumerated() where qi < q.endIndex && ch == q[qi] {
            if last >= 0 { score -= (idx - last - 1) * 3 }
            if idx == 0 || cs[idx - 1] == " " { score += 10 }
            last = idx
            qi = q.index(after: qi)
        }
        return qi == q.endIndex ? max(score, 1) : nil
    }
}
