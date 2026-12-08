import AppKit
import RaymarchCore
import UniformTypeIdentifiers
import VaultKit

/// Raymarch's own password manager (the Vault submodule): entries sealed on disk with a key that the
/// master password opens, and synced between your devices inside the tailnet. passwords:search lists the
/// entries; Enter pastes the password, as keepassxc:search does. passwords:username pastes the user name.
/// The vault's key lives in the keychain, so the master password is asked for once on each device.
/// The browser extension (passwords:browser_setup) asks this app for the logins of a page through a socket
/// that only this user can open; passwords:sites lists the pages where it filled one.
@MainActor
final class PasswordsExtension: LauncherExtension {
    static let id = "passwords"
    private static let searchName = "passwords", statusName = "passwords-status", sitesName = "passwords-sites"
    private static let keychainService = "Raymarch Vault"

    private let host: ExtensionHost
    private var directory = Vault.defaultDirectory
    private var paste = true
    private var clearAfter = 30.0
    private var placeholder = ""
    private var syncs = true
    private var port = Sync.defaultPort
    private var interval = 300.0
    private var keepassxcDatabase = "", keepassxcKeyFile = ""
    private var browser = true

    private var vault: Vault?
    /// The vault's entries that are not deleted, by title.
    private var entries: [Entry] = []

    init(host: ExtensionHost) { self.host = host }

    func apply(_ s: ExtensionSettings) throws {
        let dir = try s.path("dir")
        let url = dir.isEmpty ? Vault.defaultDirectory : URL(fileURLWithPath: dir)
        let p = try s.int("port")
        guard (1024...65535).contains(p) else { throw ConfigError("'extensions.passwords.port' must be from 1024 to 65535") }
        let on = try s.bool("sync")
        let every = try s.double("sync_interval")
        if url != directory || UInt16(p) != port || on != syncs || every != interval { close() }
        directory = url
        port = UInt16(p)
        syncs = on
        interval = every
        paste = try s.bool("paste")
        clearAfter = try s.double("clear_after")
        placeholder = try s.string("placeholder")
        keepassxcDatabase = try s.path("keepassxc_database")
        keepassxcKeyFile = try s.path("keepassxc_key_file")
        browser = try s.bool("browser")
        if browser { startBridge() } else { stopBridge() }
        // With the key in the keychain the vault opens with no question, so it syncs from the start.
        _ = unlock(asking: false)
    }

    func disable() {
        close()
        stopBridge()
    }

    var commands: [Command] {
        [Command(id: "search", title: "search") { [unowned self] in open(.password) },
         Command(id: "username", title: "username") { [unowned self] in open(.username) },
         Command(id: "add", title: "add", keepsOpen: true) { [unowned self] in add() },
         Command(id: "sync", title: "sync", keepsOpen: true) { [unowned self] in showSync() },
         Command(id: "import_keepassxc", title: "import_keepassxc", keepsOpen: true) { [unowned self] in importKeePassXC() },
         Command(id: "import_proton_pass", title: "import_proton_pass", keepsOpen: true) { [unowned self] in importProtonPass() },
         Command(id: "import_apple_passwords", title: "import_apple_passwords", keepsOpen: true) { [unowned self] in importApplePasswords() },
         Command(id: "browser_setup", title: "browser_setup", keepsOpen: true) { [unowned self] in browserSetup() },
         Command(id: "sites", title: "sites", keepsOpen: true) { [unowned self] in showSites() },
         Command(id: "lock", title: "lock", keepsOpen: true) { [unowned self] in lock() }]
    }

    // MARK: Search

    private enum Field { case password, username }
    private var field = Field.password

    private func open(_ f: Field) {
        guard ready() else { return }
        field = f
        host.present(searchMode, "")
        if let last = lastSync, Date().timeIntervalSince(last) < 30 {} else { sync() }
    }

    private var searchMode: PanelMode {
        PanelMode(name: Self.searchName, placeholder: placeholder) { [unowned self] q in
            guard vault != nil else {
                return PanelResults([PanelItem(title: "The vault is locked", iconPath: nil, symbol: "lock",
                                               kind: ItemKind(label: "Unlock", standalone: true), keepsOpen: true) { [unowned self] in
                    if unlock(asking: true) { host.refresh(Self.searchName) }
                }])
            }
            if entries.isEmpty {
                return PanelResults([
                    PanelItem(title: "The vault is empty", iconPath: nil, symbol: "tray", keepsOpen: true) {},
                    PanelItem(title: "Import from KeePassXC", iconPath: nil, symbol: "square.and.arrow.down", keepsOpen: true) { [unowned self] in importKeePassXC() },
                    PanelItem(title: "Import from Proton Pass", iconPath: nil, symbol: "square.and.arrow.down.on.square", keepsOpen: true) { [unowned self] in importProtonPass() },
                    PanelItem(title: "Import from Apple Passwords", iconPath: nil, symbol: "apple.logo", keepsOpen: true) { [unowned self] in importApplePasswords() },
                ])
            }
            let shown = q.trimmingCharacters(in: .whitespaces).isEmpty ? entries
                : Fuzzy.rank(q, entries, limit: .max, name: { $0.title + " " + $0.username })
            let wanted = field
            // A row shows what Enter pastes.
            let symbol = wanted == .password ? "key" : "person"
            return PanelResults(count: shown.count) { [unowned self] i in
                let e = shown[i]
                let title = !e.title.isEmpty ? e.title : !e.url.isEmpty ? e.url : e.username
                return PanelItem(title: title, iconPath: nil, symbol: symbol,
                                 kind: e.username.isEmpty || e.username == title ? .password : ItemKind(label: e.username, standalone: true)) { [unowned self] in
                    fill(wanted == .password ? e.password : e.username)
                }
            }
        } onClose: { [unowned self] in
            host.root("")
        }
    }

    private func fill(_ text: String) {
        guard !text.isEmpty else { return }
        SecretClipboard.copy(text, clearAfter: clearAfter)
        if paste { host.paste() }
    }

    private func reload() {
        entries = vault?.entries ?? []
        host.refresh(Self.searchName)
    }

    // MARK: Unlocking

    /// Whether the vault is open. A locked one asks for the master password; with no vault on this
    /// device, the setup starts and this is false.
    private func ready() -> Bool {
        if unlock(asking: true) { return true }
        if Vault.header(at: directory) == nil { setUp() }
        return false
    }

    private func unlock(asking: Bool) -> Bool {
        if vault != nil { return true }
        guard let header = Vault.header(at: directory) else { return false }
        if let saved = Keychain.read(service: Self.keychainService, account: header.id.uuidString),
           let key = Data(base64Encoded: saved), let v = try? Vault.open(at: directory, key: key) {
            use(v)
            return true
        }
        guard asking else { return false }
        var info = "Raymarch keeps the vault's key in your keychain, so this is asked once."
        while let typed = Prompt.ask("Unlock the vault", info, [.secret("Master password")], button: "Unlock")?.first {
            do {
                use(try Vault.unlock(at: directory, password: typed), remember: true)
                return true
            } catch VaultError.wrongPassword {
                info = "Wrong master password. Try again."
            } catch {
                Prompt.tell("The vault did not open", "\(error)")
                return false
            }
        }
        return false
    }

    private func use(_ v: Vault, remember: Bool = false) {
        if remember { Keychain.save(v.keyData.base64EncodedString(), service: Self.keychainService, account: v.header.id.uuidString) }
        if v.damaged > 0 { NSLog("raymarch: passwords: \(v.damaged) entry files did not open") }
        vault = v
        shared.set(v)
        entries = v.entries
        startSyncing()
    }

    /// Stops the sync and forgets the open vault; the key stays in the keychain.
    private func close() {
        timer?.cancel()
        timer = nil
        server?.stop()
        server = nil
        serverAddress = ""
        vault = nil
        shared.set(nil)
        entries = []
        lastSync = nil
        results = []
    }

    private func lock() {
        if let header = Vault.header(at: directory) { Keychain.delete(service: Self.keychainService, account: header.id.uuidString) }
        close()
        show([Row(title: "The vault is locked: the next use asks for the master password", symbol: "lock")])
    }

    private var settingUp = false

    /// No vault on this device: joins the one another device has, or makes a new one.
    private func setUp() {
        guard !settingUp else { return }
        settingUp = true
        show([Row(title: "Looking for a vault on your other devices…", busy: true)])
        let port = port
        Task {
            let found = await Task.detached(priority: .userInitiated) { () -> (Tailnet.Device, VaultHeader)? in
                guard let status = Tailnet.status() else { return nil }
                return await withTaskGroup(of: (Tailnet.Device, VaultHeader)?.self) { group in
                    for d in status.peers where d.online {
                        group.addTask { (try? await SyncClient.header(host: d.address, port: port, timeout: 3)).map { (d, $0) } }
                    }
                    for await hit in group { if let hit { group.cancelAll(); return hit } }
                    return nil
                }
            }.value
            settingUp = false
            guard vault == nil, Vault.header(at: directory) == nil else { return }
            if let (device, header) = found { join(header, of: device) } else { create() }
        }
    }

    private func join(_ header: VaultHeader, of device: Tailnet.Device) {
        var info = "\(device.name) has a vault. Type its master password to use it on this device too."
        while let typed = Prompt.ask("Join the vault of \(device.name)", info, [.secret("Master password")], button: "Join")?.first {
            do {
                use(try Vault.adopt(header, at: directory, password: typed), remember: true)
                host.show(searchMode, "")
                sync()
                return
            } catch VaultError.wrongPassword {
                info = "Wrong master password. Try again."
            } catch {
                show([Row(title: "\(error)", symbol: "xmark.octagon")])
                return
            }
        }
        show([Row(title: "No vault on this device", symbol: "lock", label: "Set up") { [unowned self] in setUp() }])
    }

    private func create() {
        var info = "None of your other devices that are on now has a vault. This makes a new one. If another device has one, cancel, wake that device and try again.\n\nChoose a master password. It can't be recovered."
        while let typed = Prompt.ask("Make a new vault", info, [.secret("Master password"), .secret("Again")], button: "Make") {
            guard !typed[0].isEmpty, typed[0] == typed[1] else {
                info = typed[0].isEmpty ? "The master password can't be empty." : "The two did not match. Try again."
                continue
            }
            do {
                use(try Vault.create(at: directory, password: typed[0]), remember: true)
                host.show(searchMode, "")
            } catch {
                show([Row(title: "\(error)", symbol: "xmark.octagon")])
            }
            return
        }
        show([Row(title: "No vault on this device", symbol: "lock", label: "Set up") { [unowned self] in setUp() }])
    }

    // MARK: Adding

    private func add() {
        guard ready(), let vault else { return }
        guard let typed = Prompt.ask("New vault entry", "The password is a new random one; type over it to use another.",
                                     [.text("Title"), .text("User name"), .text("Address (optional)"), .text("Password", PasswordGenerator.make())],
                                     button: "Add") else { return }
        guard !typed[0].isEmpty || !typed[1].isEmpty else { return }
        do {
            let e = try vault.save(Entry(title: typed[0], username: typed[1], password: typed[3], url: typed[2]))
            reload()
            SecretClipboard.copy(e.password, clearAfter: clearAfter)
            show([Row(title: "Added \(e.title); its password is on the clipboard", symbol: "checkmark.circle")])
            sync()
        } catch {
            show([Row(title: "\(error)", symbol: "xmark.octagon")])
        }
    }

    // MARK: Importing

    private func importKeePassXC() {
        guard ready() else { return }
        let database: String
        if !keepassxcDatabase.isEmpty { database = keepassxcDatabase }
        else if let url = Prompt.file("Choose the KeePassXC database (.kdbx)", types: ["kdbx"]) { database = url.path }
        else { return }
        let name = (database as NSString).lastPathComponent
        // The password keepassxc:search saved, else asked for.
        let saved = Keychain.read(service: KeePassXCExtension.keychainService, account: database)
        guard let password = saved ?? Prompt.ask("Unlock \(name)", "Its entries are copied into the vault. The database stays as it is.",
                                                 [.secret("Master password of \(name)")], button: "Import")?.first else { return }
        let keyFile = keepassxcKeyFile
        take("Reading \(name)…", from: name) { try Importer.keepassxc(database: database, keyFile: keyFile, password: password) }
    }

    private func importProtonPass() {
        guard ready() else { return }
        guard let url = Prompt.file("Choose the Proton Pass export: in Proton Pass, Settings › Export, with no passphrase",
                                    types: ["zip", "json", "csv"]) else { return }
        take("Reading \(url.lastPathComponent)…", from: "Proton Pass", plainFile: url) { try Importer.protonPass(file: url) }
    }

    private func importApplePasswords() {
        guard ready() else { return }
        guard let url = Prompt.file("Choose the Passwords export: in Passwords, File › Export All Passwords to File", types: ["csv"]) else { return }
        take("Reading \(url.lastPathComponent)…", from: "Apple Passwords", plainFile: url) { try Importer.applePasswords(file: url) }
    }

    /// Reads another password manager off the main thread and adds what the vault does not have.
    private func take(_ doing: String, from source: String, plainFile: URL? = nil, read: @escaping @Sendable () throws -> Importer.Result) {
        show([Row(title: doing, busy: true)])
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { Result { try read() } }.value
            guard let vault else { return }
            do {
                let found = try outcome.get()
                let r = try vault.importEntries(found.entries)
                reload()
                var rows = [Row(title: "Imported \(r.added) from \(source)", symbol: "checkmark.circle",
                                label: Self.counts(present: r.present, skipped: found.skipped))]
                if let plainFile {
                    rows.append(Row(title: "\(plainFile.lastPathComponent) holds your passwords in the clear", symbol: "exclamationmark.triangle",
                                    label: "Move to Trash") {
                        try? FileManager.default.trashItem(at: plainFile, resultingItemURL: nil)
                        self.show([rows[0], Row(title: "Moved to the Trash; empty it to finish", symbol: "trash")])
                    })
                }
                show(rows)
                if r.added > 0 { sync() }
            } catch {
                show([Row(title: "\(error)", symbol: "xmark.octagon")])
            }
        }
    }

    private static func counts(present: Int, skipped: Int) -> String {
        var parts: [String] = []
        if present > 0 { parts.append("\(present) were here already") }
        if skipped > 0 { parts.append("\(skipped) left out") }
        return parts.joined(separator: ", ")
    }

    // MARK: Browser

    /// The open vault, for the browser extension's requests; they come on other threads.
    private let shared = VaultBox()
    private var bridge: BrowserServer?

    /// Answers the browser extension. A locked vault answers too: it says that it is locked.
    private func startBridge() {
        guard bridge == nil else { return }
        let shared = shared
        let b = BrowserServer { shared.get() }
        do {
            try b.start()
            bridge = b
        } catch {
            NSLog("raymarch: passwords: browser: \(error)")
        }
        // An installed extension gets the files of this version; the browser loads them at its next start.
        if Bundle.main.bundlePath.hasSuffix(".app"), FileManager.default.fileExists(atPath: ChromeExtension.defaultDirectory.path) {
            _ = try? ChromeExtension.write()
            _ = try? ChromeExtension.installHost(binary: Self.hostBinary)
        }
    }

    private func stopBridge() {
        bridge?.stop()
        bridge = nil
    }

    /// The browser starts this same program as the extension's host; main.swift sees the extension's origin.
    private static var hostBinary: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }

    private func browserSetup() {
        guard browser else { show([Row(title: "The browser extension is off (extensions.passwords.browser)", symbol: "xmark.octagon")]); return }
        do {
            let dir = try ChromeExtension.write()
            let browsers = try ChromeExtension.installHost(binary: Self.hostBinary)
            startBridge()
            let reveal = { NSWorkspace.shared.activateFileViewerSelecting([dir]) }
            reveal()
            show([Row(title: "1. In the browser, open chrome://extensions and turn on Developer mode", symbol: "1.circle", label: "Copy address") {
                      NSPasteboard.general.clearContents()
                      NSPasteboard.general.setString("chrome://extensions", forType: .string)
                  },
                  Row(title: "2. Click Load unpacked and choose the chrome-extension folder that Finder shows", symbol: "2.circle", label: "Show folder", action: reveal),
                  Row(title: "Raymarch answers the extension in \(browsers.joined(separator: ", "))", symbol: "checkmark.circle")])
        } catch {
            show([Row(title: "\(error)", symbol: "xmark.octagon")])
        }
    }

    /// The pages where the extension filled a login, the last used first. Enter opens the page.
    private func showSites() {
        guard ready(), let vault else { return }
        let byID = Swift.Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var rows: [(visit: Visit, entry: Entry)] = []
        for (id, visits) in vault.allHistory {
            guard let e = byID[id] else { continue }
            for v in visits where !v.removed { rows.append((v, e)) }
        }
        rows.sort { a, b in a.visit.last != b.visit.last ? a.visit.last > b.visit.last : a.visit.url < b.visit.url }
        let dates = RelativeDateTimeFormatter()
        host.show(PanelMode(name: Self.sitesName, placeholder: "sites where a password was filled") { q in
            var shown = rows
            if !q.trimmingCharacters(in: .whitespaces).isEmpty {
                shown = Fuzzy.rank(q, rows, limit: .max, name: { "\($0.visit.url) \($0.entry.title) \($0.entry.username)" })
            }
            if shown.isEmpty {
                return PanelResults([PanelItem(title: rows.isEmpty ? "The browser extension filled no login yet" : "No site matches",
                                               iconPath: nil, symbol: "link", keepsOpen: true) {}])
            }
            return PanelResults(count: shown.count) { i in
                let (v, e) = shown[i]
                let name = !e.title.isEmpty ? e.title : e.username
                let when = dates.localizedString(for: Date(timeIntervalSince1970: Double(v.last) / 1000), relativeTo: Date())
                var title = v.url
                for prefix in ["https://", "http://"] where title.hasPrefix(prefix) { title.removeFirst(prefix.count) }
                if title.hasSuffix("/") { title.removeLast() }
                return PanelItem(title: title, iconPath: nil, symbol: "link", kind: ItemKind(label: "\(name) · \(when)", standalone: true),
                                 restoresFocus: false) {
                    if let url = URL(string: v.url) { NSWorkspace.shared.open(url) }
                }
            }
        } onClose: { [unowned self] in
            host.root("")
        }, "")
    }

    // MARK: Sync

    private var server: SyncServer?
    private var serverAddress = ""
    private let allowed = AllowList()
    private var timer: Task<Void, Never>?
    private var syncing = false
    private var lastSync: Date?
    /// What the last sync did with each device.
    private var results: [(device: Tailnet.Device, outcome: String, ok: Bool)] = []
    private var syncProblem: String?

    private func startSyncing() {
        timer?.cancel()
        guard syncs else { return }
        let every = interval
        timer = Task { [weak self] in
            while !Task.isCancelled {
                self?.sync()
                guard every > 0 else { return }
                try? await Task.sleep(nanoseconds: UInt64(every * 1_000_000_000))
            }
        }
    }

    /// Syncs with every device of yours that is on, and keeps the listener for their syncs running.
    private func sync() {
        guard syncs, let vault, !syncing else { return }
        syncing = true
        host.refresh(Self.statusName)
        let port = port
        Task {
            defer {
                syncing = false
                lastSync = Date()
                host.refresh(Self.statusName)
            }
            guard let status = await Task.detached(priority: .utility, operation: { Tailnet.status() }).value else {
                syncProblem = "Tailscale is not running, so the vault does not sync"
                return
            }
            syncProblem = nil
            allowed.set(Set(status.peers.map(\.address)))
            await listen(vault, on: status.address)
            let done = await withTaskGroup(of: (Tailnet.Device, String, Bool, Int).self) { group in
                for d in status.peers where d.online {
                    group.addTask {
                        do {
                            let n = try await SyncClient.sync(vault, host: d.address, port: port)
                            return (d, n == 0 ? "In sync" : "\(n) changed here", true, n)
                        } catch {
                            return (d, "\(error)", false, 0)
                        }
                    }
                }
                var all: [(Tailnet.Device, String, Bool, Int)] = []
                for await r in group { all.append(r) }
                return all
            }
            guard self.vault === vault else { return }
            results = (done.map { ($0.0, $0.1, $0.2) } + status.peers.filter { !$0.online }.map { ($0, "Offline", false) })
                .sorted { ($0.2 ? 0 : 1, $0.0.name) < ($1.2 ? 0 : 1, $1.0.name) }
            if done.contains(where: { $0.3 > 0 }) { reload() }
        }
    }

    /// Listens on this device's tailnet address only, and only for your own devices.
    private func listen(_ vault: Vault, on address: String) async {
        if server != nil, serverAddress == address { return }
        server?.stop()
        server = nil
        do {
            let allowed = allowed
            let s = try SyncServer(vault: vault, address: address, port: port, allow: { allowed.contains($0) }) { [weak self] _ in
                Task { @MainActor in self?.reload() }
            }
            try await s.start()
            guard self.vault === vault else { s.stop(); return }
            server = s
            serverAddress = address
        } catch {
            NSLog("raymarch: passwords: \(error)")
        }
    }

    private func showSync() {
        guard ready() else { return }
        guard syncs else { show([Row(title: "Sync is off (extensions.passwords.sync)", symbol: "xmark.octagon")]); return }
        results = []
        sync()
        host.show(PanelMode(name: Self.statusName, placeholder: "passwords sync") { [unowned self] _ in
            if let syncProblem { return PanelResults([PanelItem(title: syncProblem, iconPath: nil, symbol: "xmark.octagon", keepsOpen: true) {}]) }
            if syncing && results.isEmpty {
                return PanelResults([PanelItem(title: "Syncing…", iconPath: nil, keepsOpen: true, busy: true) {}])
            }
            if results.isEmpty {
                return PanelResults([PanelItem(title: "No other device of yours is in the tailnet", iconPath: nil, symbol: "xmark.octagon", keepsOpen: true) {}])
            }
            return PanelResults(results.map { r in
                PanelItem(title: r.device.name, iconPath: nil, symbol: r.ok ? "checkmark.circle" : r.device.online ? "xmark.circle" : "moon.zzz",
                          kind: ItemKind(label: r.outcome, standalone: true), keepsOpen: true) { [unowned self] in sync() }
            })
        } onClose: { [unowned self] in
            host.root("")
        }, "")
    }

    // MARK: Messages

    private struct Row {
        var title: String
        var symbol: String? = nil
        var label = ""
        var busy = false
        var action: (() -> Void)? = nil
    }

    /// Shows rows that say what happened; Enter on one with an action runs it.
    private func show(_ rows: [Row]) {
        host.show(PanelMode(name: Self.statusName, placeholder: "passwords") { _ in
            PanelResults(rows.map { r in
                PanelItem(title: r.title, iconPath: nil, symbol: r.symbol,
                          kind: r.label.isEmpty ? nil : ItemKind(label: r.label, standalone: true), keepsOpen: true, busy: r.busy) { r.action?() }
            })
        } onClose: { [unowned self] in
            host.root("")
        }, "")
    }
}

/// The open vault, read from the browser extension's threads.
private final class VaultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var vault: Vault?
    func set(_ new: Vault?) { lock.withLock { vault = new } }
    func get() -> Vault? { lock.withLock { vault } }
}

/// The tailnet addresses that may sync, read from the listener's thread.
private final class AllowList: @unchecked Sendable {
    private let lock = NSLock()
    private var addresses: Set<String> = []
    func set(_ new: Set<String>) { lock.withLock { addresses = new } }
    func contains(_ address: String) -> Bool { lock.withLock { addresses.contains(address) } }
}

/// Small modal questions.
@MainActor
enum Prompt {
    enum Field {
        case text(String, String = "")
        case secret(String)
    }

    /// Asks for the fields in an alert; nil when cancelled. Focus goes back to the app that had it.
    static func ask(_ title: String, _ info: String, _ fields: [Field], button: String) -> [String]? {
        let front = NSWorkspace.shared.frontmostApplication
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = info
        let height = CGFloat(fields.count) * 24 + CGFloat(fields.count - 1) * 8
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: height))
        var views: [NSTextField] = []
        for (i, f) in fields.enumerated() {
            let frame = NSRect(x: 0, y: height - CGFloat(i + 1) * 24 - CGFloat(i) * 8, width: 300, height: 24)
            let view: NSTextField
            switch f {
            case .text(let name, let value):
                view = NSTextField(frame: frame)
                view.placeholderString = name
                view.stringValue = value
            case .secret(let name):
                view = NSSecureTextField(frame: frame)
                view.placeholderString = name
            }
            box.addSubview(view)
            views.append(view)
        }
        for (a, b) in zip(views, views.dropFirst()) { a.nextKeyView = b }
        alert.accessoryView = box
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = views.first
        NSApp.activate(ignoringOtherApps: true)
        let ok = alert.runModal() == .alertFirstButtonReturn
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { front?.activate(options: []) }
        return ok ? views.map(\.stringValue) : nil
    }

    static func tell(_ title: String, _ info: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = info
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    static func file(_ message: String, types: [String]) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = types.compactMap { UTType(filenameExtension: $0) }
        panel.message = message
        panel.prompt = "Import"
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }
}
