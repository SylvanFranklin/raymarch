import AppKit
import RaymarchCore

/// How a coding agent from Rex or Herdr is shown as a row: what it is doing as the title, the app it runs
/// in and its harness's logo side by side, and Herdr's working look while it works.
@MainActor
enum AgentRows {
    static let rexID = "com.superlogical.rex"
    static let herdrID = "dev.herdr.app"
    /// The mode name of the root search, refreshed when agents change while it shows them.
    static let rootMode = "apps"

    static func item(title: String, harness: String, status: String, host bundleID: String,
                     action: @escaping () -> Void) -> PanelItem {
        var item = PanelItem(title: title, iconPath: nil, symbol: symbol(status), image: HarnessLogo.image(for: harness),
                             kind: ItemKind(label: status), keepsOpen: true, action: action)
        item.sourceIconPath = appPath(bundleID)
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

    private static var paths: [String: String?] = [:]

    /// Where an app is installed, looked up once.
    static func appPath(_ bundleID: String) -> String? {
        if let hit = paths[bundleID] { return hit }
        let path = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?.path
        paths[bundleID] = path
        return path
    }

    /// The agents matching what is typed in the root search; all of them before anything is typed.
    static func matching<A>(_ q: String, _ agents: [A], title: (A) -> String) -> [A] {
        q.trimmingCharacters(in: .whitespaces).isEmpty ? agents : Fuzzy.rank(q, agents, limit: .max, name: title)
    }
}
