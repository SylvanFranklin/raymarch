import Foundation

/// Reading herdr-core's terminal list (`hc ls --json`) to find the coding agents running in Herdr.
public enum HerdrAgents {
    public struct Agent: Equatable, Sendable {
        /// The terminal's address, e.g. "t1hh", or "mac-mini/t14" on another machine.
        public let address: String
        /// The agent's name, e.g. "claude-code".
        public let app: String
        /// What it reported: "working", "blocked", "idle", "done".
        public let status: String
        /// Where Herdr shows it, "<space> / <tab>".
        public let place: String
        public let cwd: String?
        /// The title it gave its terminal, cleaned for a row; nil until read with `title(get:)`.
        public var title: String? = nil

        /// The machine it runs on, or nil for this Mac.
        public var machine: String? {
            address.firstIndex(of: "/").map { String(address[..<$0]) }
        }
    }

    /// The live terminals that report an agent status, the ones that need you first.
    public static func agents(listing: Data) -> [Agent] {
        guard let v = try? JSONSerialization.jsonObject(with: listing) as? [String: Any] else { return [] }
        let found: [Agent] = (v["terminals"] as? [[String: Any]] ?? []).compactMap { t in
            guard let address = t["address"] as? String, t["state"] as? String ?? "live" == "live" else { return nil }
            let status = t["status"] as? String ?? (t["status"] as? [String: Any])?["state"] as? String
            guard let status else { return nil }
            return Agent(address: address, app: t["agent"] as? String ?? "agent", status: status,
                         place: t["where"] as? String ?? "", cwd: t["cwd"] as? String)
        }
        return found.sorted { (rank($0.status), $0.place, $0.address) < (rank($1.status), $1.place, $1.address) }
    }

    /// The terminal title in an `hc get --json` reply, cleaned for a row.
    /// For Claude Code with no useful title, its last prompt from the session files.
    public static func title(get: Data, app: String, sessions: ClaudeSessions = .shared) -> String? {
        let v = try? JSONSerialization.jsonObject(with: get) as? [String: Any]
        if let title = AgentTitle.clean(v?["title"] as? String, app: app) { return title }
        guard app.lowercased().contains("claude"),
              let pid = ((v?["foreground"] as? [String: Any])?["pid"] as? NSNumber)?.int32Value else { return nil }
        return sessions.title(pid: pid)
    }

    /// Ones that need you first, then finished ones, then busy ones, then the rest.
    public static func rank(_ status: String) -> Int {
        switch status {
        case "blocked": 0
        case "done": 1
        case "working": 2
        default: 3
        }
    }
}
