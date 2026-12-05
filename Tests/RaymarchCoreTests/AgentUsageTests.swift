import Foundation
import Testing
@testable import RaymarchCore

@Suite struct AgentUsageTests {
    @Test func readsCodexSessionLines() throws {
        let line: Substring = #"{"timestamp":"2026-12-05T17:02:25.622Z","type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":12.0,"window_minutes":300,"resets_at":1796504481},"secondary":{"used_percent":4.0,"window_minutes":10080,"resets_at":1796913007}}}}"#
        let r = try #require(AgentUsage.codex(line: line))
        #expect(r.windows.map(\.name) == ["5-hour", "weekly"] && r.windows.map(\.usedPercent) == [12, 4])
        #expect(r.windows[0].resetsAt == Date(timeIntervalSince1970: 1796504481) && r.at != nil)
        #expect(AgentUsage.codex(line: #"{"payload":{"type":"token_count","rate_limits":null}}"#) == nil)
    }

    @Test func readsCodexSessionFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        let day = dir + "/2026/12/05"
        try FileManager.default.createDirectory(atPath: day, withIntermediateDirectories: true)
        let line = #"{"payload":{"rate_limits":{"primary":{"used_percent":50,"window_minutes":300,"resets_at":1}}}}"#
        try (line + "\n" + #"{"payload":{"type":"other"}}"# + "\n").write(toFile: day + "/a.jsonl", atomically: true, encoding: .utf8)
        #expect(AgentUsage.codex(sessions: dir)?.windows.first?.usedPercent == 50)
        #expect(AgentUsage.codex(sessions: dir + "/none") == nil)
    }

    @Test func readsClaudeStatusLineLimits() throws {
        let data = Data(#"{"rate_limits":{"five_hour":{"used_percentage":23.5,"resets_at":1796504481},"seven_day":{"used_percentage":40,"resets_at":"2026-12-08T09:00:00Z"}},"at":1796490000}"#.utf8)
        let r = try #require(AgentUsage.claude(data))
        #expect(r.windows.map(\.name) == ["5-hour", "weekly"] && r.windows[0].usedPercent == 23.5)
        #expect(r.windows[1].resetsAt != nil && r.at == Date(timeIntervalSince1970: 1796490000))
        #expect(AgentUsage.claude(Data(#"{"rate_limits":null}"#.utf8)) == nil)
    }

    @Test func showsBarsAndSpans() {
        #expect(AgentUsage.bar(50, width: 4) == "██··" && AgentUsage.bar(0, width: 2) == "··" && AgentUsage.bar(100, width: 2) == "██")
        let now = Date(timeIntervalSince1970: 0)
        #expect(AgentUsage.span(from: now, to: now.addingTimeInterval(7800)) == "2h 10m")
        #expect(AgentUsage.span(from: now, to: now.addingTimeInterval(3 * 86400 + 3600)) == "3d 1h")
        let w = AgentUsage.Window(name: "5-hour", usedPercent: 30, resetsAt: now)
        #expect(w.used(at: now) == 0 && w.used(at: now.addingTimeInterval(-1)) == 30)
    }
}
