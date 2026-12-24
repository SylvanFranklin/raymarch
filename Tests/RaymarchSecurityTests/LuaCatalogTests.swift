import AppKit
import RaymarchCore
import Testing
@testable import Raymarch

@MainActor
@Suite struct LuaCatalogTests {
    @Test func localPluginAppearsAndDisappearsWithItsFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let staging = directory.appendingPathComponent("staging")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let file = staging.appendingPathComponent("fixture.lua")
        let config = directory.appendingPathComponent("config.toml")
        let id = "staging:fixture:echo"
        try """
        --[[raymarch
        [commands.echo]
        argument = "Text"
        description = "Echo the input"
        ]]
        return {echo = function(q) return q end}
        """.write(to: file, atomically: true, encoding: .utf8)
        let loaded = LuaCommands(configURL: config)
        #expect(loaded.errors.isEmpty)
        let app = AppDelegate()
        app.luaScripts = loaded.scripts
        let catalog = app.catalog(at: Date())
        let index = try #require(catalog.indexByKey["command:" + id])
        #expect(catalog.names[index] == id)
        #expect(catalog.descriptions[id] == loaded.scripts[id]?.semanticDescription)
        #expect(catalog.indexByKey["command:steam:games"] == nil)
        let echo = try #require(app.commands.first { $0.id == id })
        #expect(echo.keepsOpen && echo.withText != nil)
        #expect(app.raymarch.extensionCommands("staging").contains(id))

        try FileManager.default.removeItem(at: file)
        app.luaScripts = LuaCommands(configURL: config).scripts
        #expect(!app.commands.contains { $0.id == id })
        #expect(!app.raymarch.extensionCommands("staging").contains(id))
    }
}
