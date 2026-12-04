import Foundation

/// One setting: a key with a plain value (not a table), where it lives, what it is now and what the
/// defaults say about it.
public struct Setting: Equatable {
    /// The tables it is in, e.g. ["extensions", "files"]; empty for a key at the top of the file.
    public let table: [String]
    public let key: String
    /// The value in effect: the user's, or the default.
    public let value: TOMLValue
    public let defaultValue: TOMLValue?
    /// Whether the user's config sets it.
    public let isSet: Bool
    /// The comments the default config has for it (and its table).
    public let doc: String

    /// "appearance.font", "hotkeys.commands.\"clipboard:history\"".
    public var path: String { (table + [key]).joined(separator: ".") }
    /// The table header it is written under, nil for the top of the file.
    public var header: String? { table.isEmpty ? nil : table.joined(separator: ".") }

    public var typeName: String {
        switch value {
        case .bool: "boolean"
        case .int: "whole number"
        case .double: "number"
        case .string: "text"
        case .array: "list"
        case .table: "table"
        }
    }
}

public enum SettingsCatalog {
    /// Every setting, in the order the default config documents them, then any the user added
    /// (e.g. app hotkeys) in name order.
    public static func list(user text: String) throws -> [Setting] {
        let defaults = try TOMLParser.parse(Config.defaultTOML)
        let user = try TOMLParser.parse(text)
        let merged = TOMLValue.merge(defaults, user)
        let docs = documentation(Config.defaultTOML)
        var out: [Setting] = []
        var seen = Set<[String]>()
        func add(_ path: [String]) {
            guard !seen.contains(path), let value = lookup(merged, path), value.table == nil else { return }
            seen.insert(path)
            out.append(Setting(table: Array(path.dropLast()), key: path.last!, value: value,
                               defaultValue: lookup(defaults, path), isSet: lookup(user, path) != nil,
                               doc: docs.byPath[path] ?? ""))
        }
        docs.order.forEach(add)
        leaves(merged).sorted { $0.joined(separator: ".") < $1.joined(separator: ".") }.forEach(add)
        return out
    }

    private static func lookup(_ t: [String: TOMLValue], _ path: [String]) -> TOMLValue? {
        var node: TOMLValue = .table(t)
        for p in path { guard let next = node[p] else { return nil }; node = next }
        return node
    }

    private static func leaves(_ t: [String: TOMLValue], _ prefix: [String] = []) -> [[String]] {
        t.flatMap { k, v -> [[String]] in
            if let sub = v.table { return leaves(sub, prefix + [k]) }
            return [prefix + [k]]
        }
    }

    /// The key paths in the order the text sets them, and each one's comments: the comment block
    /// above its table, the lines just above it and what follows it on its line.
    static func documentation(_ text: String) -> (order: [[String]], byPath: [[String]: String]) {
        var order: [[String]] = [], docs: [[String]: String] = [:]
        var table: [String] = [], tableDoc = "", pending: [String] = []
        var lines = text.components(separatedBy: "\n")[...]
        while let raw = lines.popFirst() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { pending = []; continue }
            if line.hasPrefix("#") {
                pending.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            if line.hasPrefix("[") {
                table = line.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")).split(separator: ".").map(String.init)
                tableDoc = pending.joined(separator: " ")
                pending = []
                continue
            }
            // A value spread over lines ends where it parses.
            var entry = raw, comment = ""
            while (try? TOMLParser.parse(entry)) == nil, let next = lines.popFirst() { entry += "\n" + next }
            guard let parsed = try? TOMLParser.parse(entry), let key = parsed.keys.first else { pending = []; continue }
            if let hash = commentStart(entry) { comment = String(entry[entry.index(after: hash)...]).trimmingCharacters(in: .whitespaces) }
            let path = table + [key]
            order.append(path)
            docs[path] = [tableDoc, pending.joined(separator: " "), comment].filter { !$0.isEmpty }.joined(separator: "\n\n")
            pending = []
        }
        return (order, docs)
    }

    /// Where a trailing comment starts on a key's line: the last "#" outside quotes.
    private static func commentStart(_ s: String) -> String.Index? {
        var inString: Character?, last: String.Index?
        for i in s.indices {
            let c = s[i]
            if let q = inString { if c == q { inString = nil } } else if c == "\"" || c == "'" { inString = c } else if c == "#" { last = i; break }
        }
        return last
    }

    /// A value as TOML, as written into the config.
    public static func literal(_ v: TOMLValue) -> String {
        switch v {
        case .string(let s): ConfigWriter.quote(s)
        case .int(let i): String(i)
        case .double(let d): d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : String(d)
        case .bool(let b): b ? "true" : "false"
        case .array(let a): "[" + a.map(literal).joined(separator: ", ") + "]"
        case .table(let t): "{ " + t.sorted { $0.key < $1.key }.map { "\($0.key) = \(literal($0.value))" }.joined(separator: ", ") + " }"
        }
    }

    /// A value as shown and as offered for editing: text without its quotes, everything else as TOML.
    public static func display(_ v: TOMLValue) -> String {
        if case .string(let s) = v { return s }
        return literal(v)
    }

    /// What typed text means for a setting that now holds `current`: text is taken as typed, other
    /// kinds are read as TOML. nil when it doesn't fit, e.g. "big" for a number.
    public static func parse(_ typed: String, like current: TOMLValue) -> TOMLValue? {
        if case .string = current { return .string(typed) }
        guard let parsed = try? TOMLParser.parse("v = " + typed)["v"] else { return nil }
        switch (current, parsed) {
        case (.bool, .bool), (.int, .int), (.double, .double), (.array, .array): return parsed
        case (.double, .int(let i)): return .double(Double(i))
        default: return nil
        }
    }
}
