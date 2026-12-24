import Foundation

/// One file is one registration unit. A bad command rejects its plugin, never its neighbors.
struct LuaCommandFile {
    enum Kind {
        case standalone
        case override(String)
        case plugin(String)
    }

    let file: URL
    let source: Data
    let header: [String: TOMLValue]

    init(file: URL) throws {
        self.file = file
        source = try Data(contentsOf: file)
        guard let text = String(data: source, encoding: .utf8) else { throw ConfigError("expected UTF-8") }
        let marker = "--[[raymarch"
        guard text.hasPrefix(marker) else { header = [:]; return }
        let rest = text.dropFirst(marker.count)
        guard let end = rest.range(of: "]]") else { throw ConfigError("missing closing ]]") }
        header = try TOMLParser.parse(String(rest[..<end.lowerBound]))
    }

    func commands(_ kind: Kind) throws -> [String: ScriptCommand] {
        let stem = file.deletingPathExtension().lastPathComponent
        guard ScriptCommand.validID(stem) else {
            throw ConfigError("invalid filename, use letters, digits, '_' or '-'")
        }
        switch kind {
        case .standalone:
            let key = "lua:" + stem
            return [key: try script(stem, key: key, fields: header, defaultName: stem)]
        case .override(let id):
            return [id: try script(stem, key: id, fields: header, defaultName: id)]
        case .plugin(let scope):
            var defaults = header
            guard let entries = defaults.removeValue(forKey: "commands")?.table, !entries.isEmpty else {
                throw ConfigError("expected at least one [commands.<id>] table")
            }
            var results = [String: ScriptCommand]()
            for name in entries.keys.sorted() {
                guard let fields = entries[name]?.table else { throw ConfigError("expected a table for commands.\(name)") }
                let id = "\(scope):\(stem):\(name)"
                results[id] = try script(name, key: id, fields: defaults.merging(fields) { _, value in value },
                                         defaultName: id)
            }
            return results
        }
    }

    private func script(_ name: String, key: String, fields: [String: TOMLValue],
                        defaultName: String) throws -> ScriptCommand {
        guard fields["run"] == nil else { throw ConfigError("the Lua file supplies run") }
        var settings = fields
        settings["run"] = .string(file.path)
        if settings["name"] == nil { settings["name"] = .string(defaultName) }
        if settings["output"] == nil { settings["output"] = .string("show") }
        var command = try ScriptCommand.parseCommand(name, path: key, value: .table(settings))
        command.lua = LuaCommands.Module(id: ScriptCommand.commandID(key), file: file, source: source)
        return command
    }
}
