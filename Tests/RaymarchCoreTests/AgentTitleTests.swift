import Testing
@testable import RaymarchCore

@Suite struct AgentTitleTests {
    @Test func dropsMarksAndBareNames() {
        #expect(AgentTitle.clean("✳ Fix the login bug", app: "claude-code") == "Fix the login bug")
        #expect(AgentTitle.clean("⠐ Refactor parser", app: "claude-code") == "Refactor parser")
        #expect(AgentTitle.clean("can you try to resolve them…", app: "claude-code") == "can you try to resolve them…")
        #expect(AgentTitle.clean("✳ Claude Code", app: "claude-code") == nil)
        #expect(AgentTitle.clean("", app: "codex") == nil)
        #expect(AgentTitle.clean(nil, app: "codex") == nil)
    }
}
