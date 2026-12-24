import Foundation

/// The panel, launcher hotkeys and search fallbacks all use the same targeting rules.
public struct SelfModifyRequest: Sendable {
    public enum Target: Sendable { case automatic, plugin, core }
    public let target: Target
    public let text: String

    public init(_ query: String) {
        let input = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = input.prefix { !$0.isWhitespace }.lowercased()
        if first.hasPrefix("core:") {
            target = .core
            text = input.dropFirst("core:".count).trimmingCharacters(in: .whitespacesAndNewlines)
        } else if first.hasPrefix("plugin:"), !first.dropFirst("plugin:".count).contains(":") {
            target = .plugin
            text = input.dropFirst("plugin:".count).trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            // A command ID is part of the request. Keep its namespace intact.
            target = first.hasPrefix("staging:") || first.hasPrefix("plugin:") ? .plugin : .automatic
            text = input
        }
    }

    /// Keep the task separate from the agent's instructions and CLI options.
    public func arguments(context: String, source: String, config: String) -> [String] {
        let scope: String
        switch target {
        case .automatic:
            scope = """
            Use an existing setting when it covers the request. Prefer a Lua plugin for command-specific behavior.
            Change the Swift core for shared behavior, launcher UI or native capabilities that Lua lacks.
            """
        case .plugin:
            scope = """
            The user chose a Lua plugin change. Keep it local to the plugin and its tests.
            If the API cannot support it, identify the missing capability before proposing a core change.
            """
        case .core:
            scope = """
            The user chose a core change. Work in Sources/Raymarch (AppKit) or Sources/RaymarchCore (shared logic).
            Preserve existing Lua commands and document and test any changes to the plugin API.
            """
        }
        let plugins = """
        Read plugins/README.md. Stage new commands as staging:<plugin>:<command> in staging/<plugin>.lua.
        Each [commands.<command>] header entry maps to a Lua function. No Swift registration or new setting is needed.
        Check for a matching staging/<plugin>.lua beside the config before editing a bundled copy.
        Stable plugins (plugin:<plugin>:<command>) live in plugins/<plugin>.lua in the repo or beside the config.
        For built-in modules in plugins/<scope>/<command>.lua check the same path beside the config for an override.
        Run make test-lua and make check. For trusted plugins, try representative input with
        swift run raymarch --try-plugin <full-id> '<query>'. This runs the Lua code and prints its output.
        """
        let prompt = [context, "Raymarch's source is \(source). The user's config file is \(config).",
                      scope, target == .core ? "" : plugins].filter { !$0.isEmpty }.joined(separator: "\n")
        return ["--append-system-prompt", prompt] + (text.hasPrefix("-") ? ["--", text] : [text])
    }
}
