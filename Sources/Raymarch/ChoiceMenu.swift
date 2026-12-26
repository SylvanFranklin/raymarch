import RaymarchCore

/// Fixed choices share an action unless a shortcut has its own behavior, such as a toggle.
/// Only the parent belongs in the root catalog. A filter can never become a script argument.
@MainActor
struct ChoiceMenu {
    let id: String
    let title: String
    let choices: [String]
    let symbol: String
    var selected: () -> String? = { nil }
    var keepsOpen = false
    let select: (String) -> Void

    private func row(_ choice: String, checked: Bool, perform: ((String) -> Void)? = nil) -> PanelItem {
        PanelItem(title: choice, symbol: checked ? "checkmark" : symbol,
                  hotkeyTarget: .command(id + "/" + choice), keepsOpen: keepsOpen,
                  launchTitle: "Select") { (perform ?? select)(choice) }
    }

    func mode(_ host: ExtensionHost) -> PanelMode {
        let catalog = SearchCatalog(choices) { $0 }
        return PanelMode(name: "choices-" + id, placeholder: title, search: { query in
            let current = selected()
            let matches = catalog.search(query, trimBlank: false)
            return PanelResults(count: matches.count) { index in
                let name = matches[index]
                return row(name, checked: name == current)
            }
        }, onClose: host.backToRoot)
    }

    /// Extension commands receive their scope later, so the local name can differ from the full ID.
    func command(_ host: ExtensionHost, localID: String? = nil, shortcut: ((String) -> Void)? = nil) -> Command {
        let menu = mode(host)
        return Command(id: localID ?? id, customTitle: title, keepsOpen: true,
                       withText: { host.show(menu, $0) }, defaultSymbol: symbol,
                       submenu: { name in
            guard choices.contains(name) else { return nil }
            return row(name, checked: false, perform: shortcut)
        }) { host.present(menu, "") }
    }
}
