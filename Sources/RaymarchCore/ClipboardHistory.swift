import Foundation

public struct ClipEntry: Codable, Hashable, Sendable {
    public let text: String
    public var date: Date
    /// A single-line version of the text for display and matching; made once, not on every search.
    public let preview: String
    /// `preview` lowercased, for matching.
    let matchText: String

    public init(text: String, date: Date) {
        self.text = text
        self.date = date
        let collapsed = text.prefix(1000).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        preview = String(collapsed.prefix(300))
        matchText = preview.lowercased()
    }

    private enum CodingKeys: String, CodingKey { case text, date }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(text: try c.decode(String.self, forKey: .text), date: try c.decode(Date.self, forKey: .date))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(text, forKey: .text)
        try c.encode(date, forKey: .date)
    }
}

/// Copied text, newest first, without duplicates.
public struct ClipboardHistory: Sendable {
    public private(set) var entries: [ClipEntry]
    public var limit: Int { didSet { trim() } }

    /// Larger copies (a whole file, a huge log) are skipped rather than stored.
    public static let maxLength = 100_000

    public init(limit: Int, entries: [ClipEntry] = []) {
        self.limit = max(1, limit)
        self.entries = entries
        trim()
    }

    /// Records a copy, moving an existing identical entry to the front. Returns whether anything changed.
    @discardableResult
    public mutating func add(_ text: String, at date: Date = Date()) -> Bool {
        // Counting characters walks the whole text, so a huge copy is ruled out without reading past the limit.
        let fits = text.utf8.count <= Self.maxLength
            || text.index(text.startIndex, offsetBy: Self.maxLength + 1, limitedBy: text.endIndex) == nil
        guard fits, !text.allSatisfy(\.isWhitespace) else { return false }
        if entries.first?.text == text { return false }
        entries.removeAll { $0.text == text }
        entries.insert(ClipEntry(text: text, date: date), at: 0)
        trim()
        return true
    }

    public mutating func remove(_ entry: ClipEntry) { entries.removeAll { $0.text == entry.text } }

    public mutating func clear() { entries = [] }

    /// An empty query lists the most recent entries; otherwise fuzzy matches, best first, ties by recency.
    public func search(_ query: String, limit: Int) -> [ClipEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return Array(entries.prefix(limit)) }
        let lower = q.lowercased()
        return entries.enumerated()
            .compactMap { i, e in Fuzzy.score(lowercased: lower, e.matchText).map { (e, $0, i) } }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.2 < $1.2 }
            .prefix(limit)
            .map(\.0)
    }

    private mutating func trim() {
        if entries.count > limit { entries.removeLast(entries.count - limit) }
    }

    // MARK: Persistence

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(entries).write(to: url, options: [.atomic])
        // Clipboard contents can be sensitive; keep the file private to the user.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public static func load(from url: URL, limit: Int) throws -> ClipboardHistory {
        guard FileManager.default.fileExists(atPath: url.path) else { return ClipboardHistory(limit: limit) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return ClipboardHistory(limit: limit, entries: try decoder.decode([ClipEntry].self, from: Data(contentsOf: url)))
    }

    /// `$XDG_DATA_HOME/raymarch/clipboard.json`, defaulting to `~/.local/share`.
    public static var storeURL: URL {
        let env = ProcessInfo.processInfo.environment
        let base = env["XDG_DATA_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share")
        return base.appendingPathComponent("raymarch/clipboard.json")
    }
}

/// [extensions.clipboard], read by the clipboard extension.
public struct ClipboardSettings: Equatable {
    public var maxItems: Int
    public var persist: Bool
    public var paste: Bool
    public var placeholder: String

    public init(_ s: ExtensionSettings) throws {
        maxItems = max(1, try s.int("max_items"))
        persist = try s.bool("persist")
        paste = try s.bool("paste")
        placeholder = try s.string("placeholder")
    }
}
