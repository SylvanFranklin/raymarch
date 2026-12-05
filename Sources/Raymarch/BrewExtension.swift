import AppKit
import RaymarchCore

/// brew:install and brew:uninstall open the launcher on "brew install " / "brew uninstall "; typing a
/// name shows an entry that runs it in place and shows its progress. Started jobs stay listed at the
/// top of the empty search until the launcher closes. brew:upgrade upgrades every outdated formula
/// and cask at once and shows its progress the same way.
@MainActor
final class BrewExtension: LauncherExtension {
    static let id = "brew"
    private let host: ExtensionHost
    private let brew = BrewInstaller()

    init(host: ExtensionHost) {
        self.host = host
        brew.onChange = { host.refresh("apps") }
    }

    var commands: [Command] {
        [Command(id: "install", title: "install", keepsOpen: true) { [unowned self] in host.root("brew install ") },
         Command(id: "uninstall", title: "uninstall", keepsOpen: true) { [unowned self] in host.root("brew uninstall ") },
         Command(id: "upgrade", title: "upgrade all", keepsOpen: true) { [unowned self] in
             brew.run(.upgrade, [])
             host.root("")
         }]
    }

    func lead(for query: String) -> [PanelItem] {
        if let (action, args) = Brew.command(fromQuery: query) { return [item(action, args)] }
        guard query.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        return brew.recent.map { item($0.action, $0.args) }
    }

    func panelDidClose() { brew.clearFinished() }

    private func item(_ action: Brew.Action, _ args: [String]) -> PanelItem {
        let name = args.isEmpty ? "everything" : args.joined(separator: " ")
        let run = { [unowned self] in
            brew.run(action, args)
            host.setQuery("")
        }
        switch brew.state(for: action, args) {
        case nil:
            return PanelItem(title: "\(action.verb) \(name)", iconPath: nil,
                             symbol: host.symbol(Self.qualified(action.rawValue), "shippingbox"),
                             kind: ItemKind(label: "Homebrew"), keepsOpen: true, action: run)
        case .running(let status):
            return PanelItem(title: "\(action.ongoing) \(name)", iconPath: nil, kind: ItemKind(label: status, standalone: true),
                             keepsOpen: true, busy: true) {}
        case .done(let status):
            return PanelItem(title: "\(action.past) \(name)", iconPath: nil, symbol: "checkmark.circle",
                             kind: ItemKind(label: status, standalone: true), keepsOpen: true, action: run)
        case .failed(let status):
            return PanelItem(title: "Couldn't \(action.rawValue) \(name)", iconPath: nil, symbol: "xmark.octagon",
                             kind: ItemKind(label: status, standalone: true), keepsOpen: true, action: run)
        }
    }
}
