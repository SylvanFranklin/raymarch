import AppKit
import RaymarchCore

/// How a coding agent from Rex or Herdr is shown as a row: what it is doing as the title, its harness's
/// logo as the icon, and Herdr's working look while it works.
@MainActor
enum AgentRows {
    static let herdrID = "dev.herdr.app"
    /// The mode name of the root search, refreshed when agents change while it shows them.
    static let rootMode = "apps"

    static func item(title: String, harness: String, status: String, action: @escaping () -> Void) -> PanelItem {
        var item = PanelItem(title: title, iconPath: nil, symbol: symbol(status), image: HarnessLogo.image(for: harness),
                             kind: ItemKind(label: status), keepsOpen: true, action: action)
        item.working = status == "working" || status == "running"
        return item
    }

    private static func symbol(_ status: String) -> String {
        switch status {
        case "blocked": "exclamationmark.bubble"
        case "working", "running": "ellipsis.circle"
        case "done": "checkmark.circle"
        default: "pause.circle"
        }
    }

    /// The agents matching what is typed in the root search; before anything is typed, only the working ones.
    static func matching<A>(_ q: String, _ agents: [A], title: (A) -> String, status: (A) -> String) -> [A] {
        q.trimmingCharacters(in: .whitespaces).isEmpty
            ? agents.filter { ["working", "running"].contains(status($0)) }
            : Fuzzy.rank(q, agents, limit: .max, name: title)
    }
}
