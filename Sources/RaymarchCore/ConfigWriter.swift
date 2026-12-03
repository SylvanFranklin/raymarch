import Foundation

/// Small edits to the user's config file that keep everything else (comments, order, spacing) as written.
public enum ConfigWriter {
    /// Sets `key = "value"` in `[table]`, or removes the key when `value` is nil.
    /// A missing table is appended at the end of the file.
    public static func set(_ text: String, table: String, key: String, value: String?) -> String {
        var lines = text.components(separatedBy: "\n")
        let header = "[\(table)]"
        let line = value.map { "\(tomlKey(key)) = \(quote($0))" }
        guard let h = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == header }) else {
            guard let line else { return text }
            var out = text
            if !out.isEmpty && !out.hasSuffix("\n") { out += "\n" }
            return out + "\n\(header)\n\(line)\n"
        }
        var end = h + 1
        while end < lines.count, !lines[end].trimmingCharacters(in: .whitespaces).hasPrefix("[") { end += 1 }
        let section = (h + 1)..<end
        if let i = section.first(where: { keyOf(lines[$0]) == key }) {
            if let line { lines[i] = line } else { lines.remove(at: i) }
        } else if let line {
            // After the table's last key, so comments introducing the next table stay with it.
            let last = section.last(where: { keyOf(lines[$0]) != nil }) ?? h
            lines.insert(line, at: last + 1)
        }
        return lines.joined(separator: "\n")
    }

    /// The key a `key = value` line sets, or nil for comments, blanks and anything else.
    static func keyOf(_ line: String) -> String? {
        guard let parsed = try? TOMLParser.parse(line), parsed.count == 1, let (k, v) = parsed.first,
              v.table == nil else { return nil }
        return k
    }

    static func tomlKey(_ key: String) -> String {
        key.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil ? key : quote(key)
    }

    static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
