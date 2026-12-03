import AppKit
import RaymarchCore

let args = CommandLine.arguments.dropFirst()

if args.contains("--check") {
    do {
        let url = try ConfigLocation.ensureExists()
        let c = try Config.load(from: url)
        print("config ok: \(url.path)")
        print("hotkey: \(c.hotkey)")
        let apps = AppIndex.scan(paths: c.search.paths, maxDepth: c.search.maxDepth)
        print("apps indexed: \(apps.count)")
        exit(0)
    } catch {
        FileHandle.standardError.write("config error: \(error)\n".data(using: .utf8)!)
        exit(1)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
