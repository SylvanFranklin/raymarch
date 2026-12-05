import Foundation

/// How much of their rate limits Claude Code and Codex have used, read from what they leave on disk:
/// Codex writes its limits into its session files, Claude Code gives them to its status line, which
/// saves them to a file (see Config.defaultTOML, [extensions.agents]).
public enum AgentUsage {
    public struct Window: Equatable, Sendable {
        /// "5-hour" or "weekly", or the length in minutes for any other window.
        public let name: String
        public let usedPercent: Double
        public let resetsAt: Date?

        /// The percentage now: none used once the window has reset.
        public func used(at now: Date) -> Double {
            if let r = resetsAt, r <= now { return 0 }
            return usedPercent
        }
    }

    public struct Report: Equatable, Sendable {
        public let windows: [Window]
        /// When the agent last reported it.
        public let at: Date?
    }

    static func name(minutes: Int) -> String {
        switch minutes {
        case 300: return "5-hour"
        case 10080: return "weekly"
        default: return minutes % 1440 == 0 ? "\(minutes / 1440)-day" : minutes % 60 == 0 ? "\(minutes / 60)-hour" : "\(minutes)-minute"
        }
    }

    static func date(_ v: Any?) -> Date? {
        if let n = v as? Double { return Date(timeIntervalSince1970: n > 1e12 ? n / 1000 : n) }
        if let n = v as? Int { return Date(timeIntervalSince1970: Double(n)) }
        if let s = v as? String {
            if let n = Double(s) { return date(n) }
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = f.date(from: s) { return d }
            f.formatOptions = [.withInternetDateTime]
            return f.date(from: s)
        }
        return nil
    }

    static func number(_ v: Any?) -> Double? {
        (v as? Double) ?? (v as? Int).map(Double.init) ?? (v as? String).flatMap(Double.init)
    }

    // MARK: Codex

    /// The limits in one line of a Codex session file: a token_count event with rate_limits.
    public static func codex(line: Substring) -> Report? {
        guard line.contains("\"rate_limits\""),
              let v = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return nil }
        let payload = v["payload"] as? [String: Any] ?? v
        guard let limits = payload["rate_limits"] as? [String: Any] else { return nil }
        let windows: [Window] = ["primary", "secondary"].compactMap { key in
            guard let w = limits[key] as? [String: Any], let used = number(w["used_percent"]) else { return nil }
            let minutes = (w["window_minutes"] as? Int) ?? Int(number(w["window_minutes"]) ?? 0)
            let resets = date(w["resets_at"])
                ?? number(w["resets_in_seconds"]).map { s in (date(v["timestamp"]) ?? Date()).addingTimeInterval(s) }
            return Window(name: name(minutes: minutes), usedPercent: used, resetsAt: resets)
        }
        return windows.isEmpty ? nil : Report(windows: windows, at: date(v["timestamp"]))
    }

    /// The latest limits in Codex's session files, ~/.codex/sessions/YYYY/MM/DD/*.jsonl, newest first.
    public static func codex(sessions dir: String) -> Report? {
        let fm = FileManager.default
        func children(_ p: String) -> [String] {
            ((try? fm.contentsOfDirectory(atPath: p)) ?? []).filter { !$0.hasPrefix(".") }.sorted(by: >).map { p + "/" + $0 }
        }
        var looked = 0
        for year in children(dir) { for month in children(year) { for day in children(month) {
            let files = children(day).filter { $0.hasSuffix(".jsonl") }.sorted {
                let a = (try? fm.attributesOfItem(atPath: $0)[.modificationDate] as? Date) ?? .distantPast
                let b = (try? fm.attributesOfItem(atPath: $1)[.modificationDate] as? Date) ?? .distantPast
                return a > b
            }
            for f in files {
                if let r = tail(f).split(separator: "\n").reversed().lazy.compactMap(codex(line:)).first { return r }
                looked += 1
                if looked >= 20 { return nil }
            }
        } } }
        return nil
    }

    /// The end of a file, from the first whole line in its last bytes.
    static func tail(_ path: String, bytes: UInt64 = 512 * 1024) -> String {
        guard let h = FileHandle(forReadingAtPath: path) else { return "" }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        let start = size > bytes ? size - bytes : 0
        try? h.seek(toOffset: start)
        let text = String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
        return start == 0 ? text : String(text.drop { $0 != "\n" })
    }

    // MARK: Claude Code

    /// The limits Claude Code gave its status line, saved as {"rate_limits": {...}, "at": <seconds>}.
    public static func claude(_ data: Data) -> Report? {
        guard let v = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let limits = (v["rate_limits"] as? [String: Any]) else { return nil }
        let windows: [Window] = [("five_hour", "5-hour"), ("seven_day", "weekly")].compactMap { key, name in
            guard let w = limits[key] as? [String: Any],
                  let used = number(w["used_percentage"]) ?? number(w["utilization"]) ?? number(w["used_percent"]) else { return nil }
            return Window(name: name, usedPercent: used, resetsAt: date(w["resets_at"]))
        }
        return windows.isEmpty ? nil : Report(windows: windows, at: date(v["at"]))
    }

    // MARK: Showing it

    /// A bar of `width` cells, filled in eighths.
    public static func bar(_ percent: Double, width: Int = 12) -> String {
        let eighths = Int((max(0, min(100, percent)) / 100 * Double(width * 8)).rounded())
        let partial = ["", "▏", "▎", "▍", "▌", "▋", "▊", "▉"]
        var s = String(repeating: "█", count: eighths / 8) + partial[eighths % 8]
        s += String(repeating: "·", count: max(0, width - s.count))
        return s
    }

    /// "2h 10m", "3d 4h" or "12m": how long until a time.
    public static func span(from now: Date, to then: Date) -> String {
        let m = max(0, Int(then.timeIntervalSince(now) / 60))
        if m >= 1440 { return "\(m / 1440)d \(m % 1440 / 60)h" }
        if m >= 60 { return "\(m / 60)h \(m % 60)m" }
        return "\(m)m"
    }
}
