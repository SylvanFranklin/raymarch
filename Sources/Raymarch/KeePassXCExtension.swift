import AppKit
import RaymarchCore

/// "Search Passwords": the entries of a KeePassXC database, read with keepassxc-cli. Choosing one
/// copies its password (marked concealed, so clipboard history skips it), pastes it and clears it later.
/// The copy keybind (⌘C) copies it and does not paste. ⌘↩ (open_in_app) pastes the user name (paste_other).
/// The master password lives in the keychain and reaches keepassxc-cli on stdin, never in its arguments.
@MainActor
final class KeePassXCExtension: LauncherExtension {
    static let id = "keepassxc"
    private static let modeName = "keepassxc"
    /// The passwords extension reads the master password from here too, for its import.
    static let keychainService = "Raymarch KeePassXC"

    private let host: ExtensionHost
    private var database = "", keyFile = "", placeholder = ""
    private var paste = true
    private var pasteOther = true
    private var clearAfter = 30.0

    /// Only the open picker owns its decrypted listing and the index prepared from it.
    private final class Listing {
        enum State { case idle, loading, loaded(SearchCatalog<String>), failed(String), closed }
        var state = State.idle
        var task: Task<Void, Never>?

        func reset(_ next: State) {
            task?.cancel()
            task = nil
            state = next
        }
    }
    private weak var listing: Listing?
    private var enabled = false

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws {
        let db = try s.path("database")
        guard !db.isEmpty else { throw ConfigError("set extensions.keepassxc.database to your .kdbx file") }
        let key = try s.path("key_file")
        if db != database || key != keyFile { listing?.reset(.idle) }
        database = db
        keyFile = key
        paste = try s.bool("paste")
        pasteOther = try s.bool("paste_other")
        clearAfter = try s.double("clear_after")
        placeholder = try s.string("placeholder")
        enabled = true
    }

    var commands: [Command] {
        [Command(id: "search") { [unowned self] in open() }]
    }

    private var name: String { (database as NSString).lastPathComponent }

    private func open() {
        if Self.cli != nil, saved == nil { askForPassword(); return }
        host.present(mode, "")
    }

    func disable() {
        enabled = false
        listing?.reset(.closed)
        listing = nil
    }

    private var mode: PanelMode {
        listingMode { [unowned self] in
            guard Self.cli != nil else {
                return Subprocess.Output(code: -1, stdout: "", stderr: "keepassxc-cli not found: brew install --cask keepassxc")
            }
            guard let password = saved else { return nil }
            return await run("ls", ["-R", "-f", database], password: password)
        }
    }

    /// Read at presentation time so toggling the picker closed never starts a new listing.
    func listingMode(_ read: @escaping @MainActor () async -> Subprocess.Output?) -> PanelMode {
        let list = Listing()
        return PanelMode(name: Self.modeName, placeholder: placeholder, search: { [unowned self] q in
            guard enabled else { return .empty }
            if case .idle = list.state {
                listing = list
                load(list, read)
            }
            switch list.state {
            case .closed: return .empty
            case .idle, .loading:
                return PanelResults([PanelItem(title: "Unlocking \(name)…", keepsOpen: true, busy: true) {}])
            case .failed(let message):
                return PanelResults([PanelItem(title: message, symbol: "xmark.octagon",
                                               kind: ItemKind(label: "Retry", standalone: true), keepsOpen: true) { [unowned self] in
                    guard list === listing, case .failed = list.state else { return }
                    list.reset(.idle)
                    host.refresh(Self.modeName)
                }])
            case .loaded(let entries):
                let shown = entries.search(q)
                let symbol = host.symbol(Self.qualified("search"), "key")
                return PanelResults(count: shown.count) { [unowned self] i in
                    let entry = shown[i]
                    var item = PanelItem(title: entry, symbol: symbol, kind: .password) { [unowned self] in fill(entry, paste: paste) }
                    item.copy = ("Copy Password", { [unowned self] in fill(entry, paste: false) })
                    if pasteOther {
                        item.openInApp = (paste ? "Paste User Name" : "Copy User Name", { [unowned self] in fill(entry, paste: paste, attribute: "UserName") })
                    }
                    return item
                }
            }
        }, onClose: host.backToRoot, onLeave: { [weak self] in
            list.reset(.closed)
            if self?.listing === list { self?.listing = nil }
        })
    }

    // MARK: keepassxc-cli

    private static var cli: String? {
        ["/opt/homebrew/bin/keepassxc-cli", "/usr/local/bin/keepassxc-cli",
         "/Applications/KeePassXC.app/Contents/MacOS/keepassxc-cli"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs keepassxc-cli off the main thread, the master password on stdin.
    private func run(_ command: String, _ args: [String], password: String) async -> Subprocess.Output {
        guard let cli = Self.cli else { return Subprocess.Output(code: -1, stdout: "", stderr: "keepassxc-cli not found") }
        let key = keyFile.isEmpty ? [] : ["-k", keyFile]
        return await Subprocess.capture(cli, [command] + key + args, input: Data((password + "\n").utf8))
    }

    private func load(_ list: Listing, _ read: @escaping @MainActor () async -> Subprocess.Output?) {
        list.state = .loading
        list.task = Task { [weak self, weak list] in
            guard let self, !Task.isCancelled else { return }
            let reply = await read()
            guard !Task.isCancelled, let list, list === listing else { return }
            list.task = nil
            guard let r = reply else { askForPassword(); return }
            if r.code == 0 {
                list.state = .loaded(SearchCatalog(KeePassXC.entries(fromListing: r.stdout)) { $0 })
            } else {
                list.state = .failed(failure(r))
                // A wrong master password asks again at once, so the next typing goes into the password field.
                if KeePassXC.isWrongPassword(r.stderr) { askForPassword("Wrong master password. Try again."); return }
            }
            host.refresh(Self.modeName)
        }
    }

    private func fill(_ entry: String, paste: Bool, attribute: String = "Password") {
        guard let password = saved else { return }
        Task { [weak self] in
            guard let self else { return }
            let r = await run("show", ["-s", "-a", attribute, database, entry], password: password)
            guard r.code == 0 else { NSLog("raymarch: keepassxc: \(failure(r))"); return }
            let text = KeePassXC.attribute(fromShow: r.stdout)
            guard !text.isEmpty else { return }
            SecretClipboard.copy(text, clearAfter: clearAfter)
            if paste { host.paste() }
        }
    }

    /// The message for a failed command; a wrong master password is forgotten so the next try asks again.
    private func failure(_ r: Subprocess.Output) -> String {
        if KeePassXC.isWrongPassword(r.stderr) {
            Keychain.delete(service: Self.keychainService, account: database)
            return "Wrong master password for \(name)"
        }
        let line = r.stderr.split(separator: "\n").first { !$0.hasPrefix("Enter password") }
        return line.map(String.init) ?? "keepassxc-cli exited with status \(r.code)"
    }

    // MARK: Master password

    /// The master password from the keychain.
    private var saved: String? { Keychain.read(service: Self.keychainService, account: database) }

    /// Asks for the master password in the launcher, saves it and lists the database.
    private func askForPassword(_ info: String = "Raymarch keeps the master password in your keychain.") {
        PanelPrompt(host: host).ask("Unlock \(name)", info,
                                    [.secret("Master password")], button: "Unlock") { [unowned self] typed in
            Keychain.save(typed[0], service: Self.keychainService, account: database)
            host.show(mode, "")
        }
    }
}
