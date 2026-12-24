import Testing
@testable import RaymarchCore

struct SelfModifyRequestTests {
    @Test func automaticKeepsContextAndLiteralTask() {
        let task = "Improve 'find' in staging:case:snake $(example)\nKeep --all"
        let request = SelfModifyRequest("   " + task + " ")
        #expect(request.target == .automatic)
        let args = request.arguments(context: "My instructions", source: "/my repo", config: "/my config")
        #expect(args.count == 3)
        #expect(args[0] == "--append-system-prompt")
        #expect(args[1].hasPrefix("My instructions\n"))
        #expect(args[1].contains("/my repo") && args[1].contains("/my config"))
        #expect(args[1].contains("existing setting") && args[1].contains("Lua plugin") && args[1].contains("Swift core"))
        #expect(!args[1].contains(task))
        #expect(args.last == task)
    }

    @Test func pluginScopeAndCommandIDs() {
        for id in ["staging:case:snake", "plugin:my_tools:format"] {
            let task = "\(id) handle tabs"
            for input in [task, " PLUGIN:  " + task] {
                let request = SelfModifyRequest(input)
                #expect(request.target == .plugin)
                #expect(request.text == task)
                let args = request.arguments(context: "", source: "/repo", config: "/config")
                #expect(args[1].contains("plugins/README.md"))
                #expect(args[1].contains("staging/<plugin>.lua") && args[1].contains("plugins/<plugin>.lua"))
                #expect(args.last == task)
            }
        }
    }

    @Test func coreWinsOverPluginIDAndTreatsFlagsAsText() {
        let request = SelfModifyRequest("core:\tstaging:case:snake needs a shared API")
        #expect(request.target == .core)
        let args = request.arguments(context: "", source: "/repo", config: "/config")
        #expect(args[1].contains("Sources/RaymarchCore"))
        #expect(args.last == "staging:case:snake needs a shared API")
        let flags = SelfModifyRequest("core: --help").arguments(context: "", source: "/repo", config: "/config")
        #expect(flags.suffix(2) == ["--", "--help"])
    }

    @Test func prefixesAlsoWorkWithoutASpace() {
        #expect(SelfModifyRequest("plugin:add a timer").text == "add a timer")
        #expect(SelfModifyRequest("core:reorganize tests").target == .core)
    }

    @Test func emptyRequestsNeedMoreInput() {
        for query in [" \n", "core:", "plugin:  "] { #expect(SelfModifyRequest(query).text.isEmpty) }
    }
}
