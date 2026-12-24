import Foundation
import Testing
@testable import RaymarchCore

@Suite struct LuaCommandFileTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var configURL: URL { root.appendingPathComponent("config.toml") }
    private func load() -> LuaCommands { LuaCommands(configURL: configURL, bundled: nil) }
    private func clean() { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    private func write(_ file: String, _ text: String) throws -> URL {
        let url = root.appendingPathComponent(file)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private let demo = """
    --[[raymarch
    symbol = "number"
    argument = "Input"
    output = "copy"
    [commands.echo]
    description = "Echo a value"
    [commands.list]
    output = "items"
    name = "Show items"
    ]]
    return {
        echo = function(q, api) return api.id .. "/" .. api.plugin .. "/" .. api.command .. "/" .. q end,
        list = function() return {{title = raymarch.query, actions = {{title = "Copy", copy = "ok"}}}} end
    }
    """

    @Test func namespacesAndDefaults() throws {
        defer { clean() }
        for dir in ["plugins", "staging"] { try write(dir + "/math.lua", demo) }
        let loaded = load()
        #expect(loaded.errors.isEmpty)
        #expect(loaded.scripts.count == 4)
        for scope in ["staging", "plugin"] {
            let id = "\(scope):math:echo"
            let echo = try #require(loaded.scripts[id])
            #expect(echo.name == id && ScriptCommand.commandID(id) == id)
            #expect(echo.argument == "Input" && echo.symbol == "number" && echo.output == .copy)
            #expect(echo.semanticDescription.contains("Echo a value"))
            let list = try #require(loaded.scripts["\(scope):math:list"])
            #expect(list.name == "Show items" && list.output == .items)
        }
    }

    @Test func shadowWholePluginUntilFileRemoved() throws {
        defer { clean() }
        try write("bundle/staging/math.lua", demo)
        try write("bundle/plugins/other.lua", demo)
        let local = try write("staging/math.lua", "--[[raymarch\n[commands.new]\n]]\nerror('must not run')")
        func commands() -> LuaCommands { LuaCommands(configURL: configURL, bundled: root.appendingPathComponent("bundle")) }
        #expect(commands().errors.isEmpty)
        #expect(commands().scripts.keys.sorted() == ["plugin:other:echo", "plugin:other:list", "staging:math:new"])
        try write("staging/math.lua", "--[[raymarch\n[commands.broken]\nrun='no'\n]]")
        #expect(commands().errors.count == 1)
        #expect(commands().scripts["staging:math:echo"] == nil)
        try FileManager.default.removeItem(at: local)
        #expect(commands().scripts["staging:math:echo"] != nil)
        try FileManager.default.createDirectory(at: local, withIntermediateDirectories: true)
        #expect(commands().scripts["staging:math:echo"] != nil)
    }

    @Test func isolatesMalformedPlugins() throws {
        defer { clean() }
        try write("staging/good.lua", demo)
        try write("staging/bad name.lua", demo)
        try write("staging/missing.lua", "error('no header')")
        for (index, bad) in ["[commands.\"x:y\"]", "[commands.b]\noutput = 'invalid'",
                             "x = 1", "[commands.b]\nrun = 'no'"].enumerated() {
            try write("staging/test\(index).lua", "--[[raymarch\n[commands.a]\n" + bad + "\n]]")
        }
        let loaded = load()
        #expect(loaded.errors.count == 6)
        #expect(loaded.scripts.keys.sorted() == ["staging:good:echo", "staging:good:list"])
    }

    @Test func switchesAndLegacyIDs() throws {
        let off = try Config.parse("[extensions.staging]\nenabled = false")
        #expect(!off.commandEnabled("staging:math:echo"))
        #expect(off.commandEnabled("plugin:math:echo"))
        let partial = try Config.parse("[extensions.staging]\ndisabled = ['math']\n[commands]\ndisabled = ['staging:case:snake']")
        #expect(!partial.commandEnabled("staging:math:echo"))
        #expect(!partial.commandEnabled("staging:case:snake"))
        #expect(partial.commandEnabled("staging:case:camel"))
        #expect(ScriptCommand.commandID("lua:math") == "script:lua:math")
        #expect(ScriptCommand.commandID("math") == "script:math")
    }

    @Test(.enabled(if: LuaCommands.interpreter != nil))
    func dispatchFromSnapshot() throws {
        defer { clean() }
        try write("staging/math.lua", demo)
        let before = load()
        try write("staging/math.lua", "--[[raymarch\n[commands.echo]\n]]\nreturn {}")
        let query = "two\n'🍋' \"$HOME\""
        let config = Config.standard
        let text = try before.tryPlugin("staging:math:echo", query: query, config: config)
        #expect(text == "staging:math:echo/math/echo/" + query)
        let list = try before.tryPlugin("staging:math:list", query: query, config: config)
        #expect(try ScriptItem.decode(list).first?.title == query)
        #expect(throws: ConfigError.self) { try load().tryPlugin("staging:math:echo", query: "", config: config) }
        let off = try Config.parse("[extensions.staging]\nenabled = false")
        #expect(throws: ConfigError.self) { try before.tryPlugin("staging:math:echo", query: "", config: off) }
    }

    @Test(.enabled(if: LuaCommands.interpreter != nil))
    func validationOnlyCompilesAndCLINeverSkipsConfirmation() throws {
        defer { clean() }
        try write("plugins/demo.lua", "--[[raymarch\n[commands.one]\nconfirm = true\n]]\nerror('must not run')")
        let loaded = load()
        try loaded.validate()
        do {
            _ = try loaded.tryPlugin("plugin:demo:one", query: "", config: .standard)
            Issue.record("ran without confirmation")
        } catch { #expect(String(describing: error).contains("confirm")) }
        try write("plugins/demo.lua", demo + "\ninvalid !")
        #expect(throws: ConfigError.self) { try load().validate() }
    }
}
