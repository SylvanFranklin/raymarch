import AppKit
import RaymarchCore

/// agents:usage shows how much of their 5-hour and weekly limits Claude Code and Codex have used,
/// as each last reported it, and when each window resets.
@MainActor
final class AgentsExtension: LauncherExtension {
    static let id = "agents"
    private let host: ExtensionHost
    private var claudeFile = "", codexSessions = "", placeholder = ""

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws {
        claudeFile = try s.path("claude_file")
        codexSessions = try s.path("codex_sessions")
        placeholder = try s.string("placeholder")
    }

    var commands: [Command] {
        [Command(id: "usage", title: "usage") { [unowned self] in host.present(mode, "") }]
    }

    private var mode: PanelMode {
        PanelMode(name: "agents:usage", placeholder: placeholder) { [unowned self] q in
            let now = Date()
            let claude = FileManager.default.contents(atPath: claudeFile).flatMap(AgentUsage.claude)
            let codex = AgentUsage.codex(sessions: codexSessions)
            let rows = self.rows("Claude", "claude", claude, now: now,
                                 missing: "Claude: no usage yet; its status line saves it to \(claudeFile)")
                + self.rows("Codex", "codex", codex, now: now, missing: "Codex: no usage in \(codexSessions) yet")
            let words = q.lowercased().split(separator: " ")
            return PanelResults(rows.filter { r in words.allSatisfy { r.title.lowercased().contains($0) } })
        } onClose: { [unowned self] in
            host.root("")
        }
    }

    private func rows(_ name: String, _ harness: String, _ report: AgentUsage.Report?, now: Date, missing: String) -> [PanelItem] {
        let kind = ItemKind(label: name)
        let refresh: () -> Void = { [unowned self] in host.refresh("agents:usage") }
        guard let report else {
            return [PanelItem(title: missing, iconPath: nil, image: HarnessLogo.image(for: harness), kind: kind,
                              keepsOpen: true, action: refresh)]
        }
        // An old report says so, since the windows may have moved since.
        let age = report.at.map { now.timeIntervalSince($0) } ?? 0
        let stale = age > 300 ? " · as of \(AgentUsage.span(from: report.at!, to: now)) ago" : ""
        return report.windows.map { w in
            let used = w.used(at: now)
            let pct = String(format: "%3.0f%%", used)
            let resets = w.resetsAt.map { $0 <= now ? " · reset" : " · resets in \(AgentUsage.span(from: now, to: $0))" } ?? ""
            let label = w.name.padding(toLength: 7, withPad: " ", startingAt: 0)
            return PanelItem(title: "\(name) \(label) \(AgentUsage.bar(used)) \(pct)\(resets)\(stale)", iconPath: nil,
                             image: HarnessLogo.image(for: harness), kind: kind, keepsOpen: true, action: refresh)
        }
    }
}
