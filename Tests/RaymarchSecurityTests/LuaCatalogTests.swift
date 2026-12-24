import AppKit
import RaymarchCore
import Testing
@testable import Raymarch

@MainActor
@Suite struct LuaCatalogTests {
    @Test func bundledCommandsReachTheLauncher() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let loaded = LuaCommands(configURL: directory.appendingPathComponent("config.toml"))
        #expect(loaded.errors.isEmpty)
        let app = AppDelegate()
        app.luaScripts = loaded.scripts
        let catalog = app.catalog(at: Date())
        let ids = loaded.scripts.keys.filter { $0.hasPrefix("staging:") }
        #expect(!ids.isEmpty)
        for id in ids {
            let index = try #require(catalog.indexByKey["command:" + id])
            #expect(catalog.names[index] == loaded.scripts[id]?.name)
            #expect(catalog.descriptions[id] == loaded.scripts[id]?.semanticDescription)
        }
        #expect(catalog.indexByKey["command:steam:games"] == nil)
        #expect(app.commands.filter { $0.id.hasPrefix("staging:") }.count == ids.count)
        let snake = try #require(app.commands.first { $0.id == "staging:case:snake" })
        #expect(snake.keepsOpen && snake.withText != nil)
        #expect(app.raymarch.extensionCommands("staging") == ids.sorted())
    }
}
