import Foundation

/// Discovery reads only headers. Config files never enter the embedded VM, even for validation.
public struct LuaCommands: Sendable {
    public private(set) var scripts: [String: ScriptCommand] = [:]
    public private(set) var errors: [String] = []

    /// Keep the exact source that was approved, even if a file changes while a prompt is open.
    struct Module: Equatable, Sendable {
        let id: String
        let file: URL
        let source: Data
    }

    static let resources: URL = {
        if Bundle.main.bundleURL.pathExtension == "app" {
            return Bundle.main.bundleURL.appendingPathComponent("Contents/Resources")
        }
        return URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }()
    static let runner = resources.appendingPathComponent("lua/runner.lua")

    /// In a checkout the development build can reload edited plugins directly.
    /// Installed applications watch only the user's config directory.
    public static var developmentDirectories: [String] {
        guard Bundle.main.bundleURL.pathExtension != "app" else { return [] }
        return ["plugins", "staging"].map { resources.appendingPathComponent($0).path }
    }

    public init(configURL: URL) {
        self.init(configURL: configURL, bundled: Self.resources)
    }

    init(configURL: URL, bundled: URL?) {
        let root = configURL.deletingLastPathComponent()
        for file in files(in: root.appendingPathComponent("commands")) {
            load(file, as: .standalone)
        }

        // A local file shadows the entire packaged plugin. Deleting a command
        // while iterating must not bring back the packaged version of that command.
        for (folder, scope) in [("plugins", "plugin"), ("staging", "staging")] {
            let local = files(in: root.appendingPathComponent(folder))
            let names = Set(local.map(\.lastPathComponent))
            if let bundled {
                for file in files(in: bundled.appendingPathComponent(folder), required: true)
                        where !names.contains(file.lastPathComponent) {
                    load(file, as: .plugin(scope))
                }
            }
            for file in local { load(file, as: .plugin(scope)) }
        }

        // Nested overrides only replace existing, enabled native commands.
        let plugins = root.appendingPathComponent("plugins")
        if FileManager.default.fileExists(atPath: plugins.path) {
            for id in LuaPlugin.ids {
                let path = id.replacingOccurrences(of: ":", with: "/") + ".lua"
                let file = plugins.appendingPathComponent(path)
                if (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                    load(file, as: .override(id))
                }
            }
        }
    }

    private mutating func files(in folder: URL, required: Bool = false) -> [URL] {
        do {
            let entries = try FileManager.default.contentsOfDirectory(at: folder,
                includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles)
            return entries.filter { file in
                guard file.pathExtension == "lua" else { return false }
                do { return try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true }
                catch { errors.append("\(file.path): \(error.localizedDescription)"); return false }
            }.sorted { $0.path < $1.path }
        } catch CocoaError.fileReadNoSuchFile where !required { }
        catch { errors.append("\(folder.path): \(error.localizedDescription)") }
        return []
    }

    private mutating func load(_ file: URL, as kind: LuaCommandFile.Kind) {
        do {
            let parsed = try LuaCommandFile(file: file).commands(kind)
            scripts.merge(parsed) { _, new in new }
        } catch { errors.append("\(file.path): \(error)") }
    }

    /// Compile each file once without running commands or loading their dependencies.
    public func validate() throws {
        var problems = errors
        var checked = Set<URL>()
        for (_, script) in scripts.sorted(by: { $0.key < $1.key }) {
            guard let file = script.lua?.file, checked.insert(file).inserted else { continue }
            if case .failure(let error) = ScriptRunner.execute(script, query: "", shell: "/bin/sh",
                    home: FileManager.default.homeDirectoryForCurrentUser, checkLua: true) {
                problems.append("\(file.path): \(error.message) \(error.stderr)")
            }
        }
        if !problems.isEmpty { throw ConfigError(problems.joined(separator: "\n")) }
    }

    static var interpreter: String? { interpreter(for: nil) }

    static func interpreter(for file: URL?) -> String? {
        let bundled = Bundle.main.bundleURL.pathExtension == "app"
            ? Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/lua").path
            : resources.appendingPathComponent(".build/lua").path
        // Shipped plugins target our pinned Lua. Personal modules may depend on
        // libraries installed with a particular system interpreter.
        let system = ["/opt/homebrew/bin/lua", "/usr/local/bin/lua", "/opt/local/bin/lua"]
        let shipped = file?.path.hasPrefix(resources.path + "/") == true
        let paths = shipped ? [bundled] + system : system + [bundled]
        return paths.first(where: FileManager.default.isExecutableFile)
    }
}

extension LuaCommands {
    /// Run the same snapshot and decoder as the launcher. The CLI prints the result
    /// instead of dispatching UI, clipboard or paste actions. Lua itself still runs.
    public func tryPlugin(_ id: String, query: String, config: Config) throws -> String {
        guard id.hasPrefix("staging:") || id.hasPrefix("plugin:"), let script = scripts[id] else {
            throw ConfigError((["Unknown plugin command \(id)"] + errors).joined(separator: "\n"))
        }
        guard config.commandEnabled(id) else { throw ConfigError("\(id) is disabled") }
        guard !script.confirm else { throw ConfigError("Run \(id) in Raymarch to confirm this command") }
        switch ScriptRunner.execute(script, query: query, shell: "/bin/sh", home: FileManager.default.homeDirectoryForCurrentUser) {
        case .failure(let error):
            throw ConfigError("\(id): \(error.message) \(error.stderr)")
        case .success(let output):
            if script.isList { _ = try ScriptItem.decode(output) }
            return output
        }
    }
}
