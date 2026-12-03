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

        func walk(_ dir: String, _ depth: Int) {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { return }
            for item in items where !item.hasPrefix(".") {
                let path = (dir as NSString).appendingPathComponent(item)
                if item.hasSuffix(".app") {
                    let real = (path as NSString).resolvingSymlinksInPath
                    if seen.insert(real).inserted {
                        out.append(AppEntry(name: String(item.dropLast(4)), path: path))
                    }
                } else if depth < maxDepth {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue { walk(path, depth + 1) }
                }
            }
        }

        for p in paths { walk((p as NSString).expandingTildeInPath, 0) }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public static func search(_ query: String, in entries: [AppEntry], limit: Int) -> [AppEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return entries
            .compactMap { e in Fuzzy.score(q, e.name).map { (e, $0) } }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name.count < $1.0.name.count }
            .prefix(limit)
            .map(\.0)
    }
}

public enum Fuzzy {
    /// Higher is better; nil means no match. Prefix > word start > substring > subsequence.
    public static func score(_ query: String, _ candidate: String) -> Int? {
        let q = query.lowercased(), c = candidate.lowercased()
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
