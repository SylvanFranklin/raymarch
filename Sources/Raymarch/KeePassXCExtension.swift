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

    private enum State {
        case idle
        case loading
        case loaded(SearchCatalog<String>)
        case failed(String)
    }
    private var state = State.idle
    private var listing: Task<Void, Never>?
    private var enabled = false

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws {
        let db = try s.path("database")
        guard !db.isEmpty else { throw ConfigError("set extensions.keepassxc.database to your .kdbx file") }
        let key = try s.path("key_file")
        if db != database || key != keyFile { clearListing() }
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
        guard Self.cli != nil else { state = .failed("keepassxc-cli not found: brew install --cask keepassxc"); host.present(mode, ""); return }
        guard saved != nil else { askForPassword(); return }
        host.present(mode, "")
    }

    func disable() {
        enabled = false
        clearListing()
    }

    /// The decrypted listing and the search index have the same lifetime as the open picker.
    private func clearListing() {
        listing?.cancel()
        listing = nil
        state = .idle
    }

    private var mode: PanelMode {
        var closed = false
        return PanelMode(name: Self.modeName, placeholder: placeholder, search: { [unowned self] q in
            guard enabled, !closed else { return .empty }
            if case .idle = state { load() }
            switch state {
            case .idle, .loading:
                return PanelResults([PanelItem(title: "Unlocking \(name)…", keepsOpen: true, busy: true) {}])
            case .failed(let message):
                return PanelResults([PanelItem(title: message, symbol: "xmark.octagon",
                                               kind: ItemKind(label: "Retry", standalone: true), keepsOpen: true) { [unowned self] in
                    state = .idle
                    open()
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
            closed = true
            self?.clearListing()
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

    private func load() {
        guard let password = saved else { state = .failed("Unlock \(name)"); return }
        state = .loading
        listing = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            let r = await run("ls", ["-R", "-f", database], password: password)
            guard !Task.isCancelled else { return }
            listing = nil
            if r.code == 0 {
                state = .loaded(SearchCatalog(KeePassXC.entries(fromListing: r.stdout)) { $0 })
            } else {
                state = .failed(failure(r))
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
            state = .idle
            host.show(mode, "")
        }
    }
}
