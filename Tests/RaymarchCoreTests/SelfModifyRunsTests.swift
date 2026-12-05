import Foundation
import Testing
@testable import RaymarchCore

struct SelfModifyRunsTests {
    @Test func finishesWhenIdleAfterWork() {
        var runs = SelfModifyRuns()
        runs.add(session: "s1", task: "make it blue")
        // Idle before it was seen at work: still starting.
        #expect(runs.update(["s1": "idle"]).isEmpty)
        #expect(runs.update(["s1": "working"]).isEmpty)
        #expect(runs.update(["s1": "blocked"]).isEmpty)
        let done = runs.update(["s1": "idle"])
        #expect(done.map(\.task) == ["make it blue"])
        #expect(runs.run("s1")?.finished == true && runs.watching.isEmpty)
        // Finished runs stay until removed, and finish only once.
        #expect(runs.update([:]).isEmpty && runs.run("s1") != nil)
        runs.remove("s1")
        #expect(runs.runs.isEmpty)
    }

    @Test func dropsClosedSessions() {
        var runs = SelfModifyRuns()
        runs.add(session: "s1", task: "a")
        #expect(runs.update([:]).isEmpty && runs.run("s1") != nil)
        _ = runs.update(["s1": "working"])
        _ = runs.update([:])
        #expect(runs.run("s1") == nil)
    }

    @Test func closeAllReturnsEverySessionStarted() throws {
        var runs = SelfModifyRuns()
        runs.add(session: "s1", task: "a")
        runs.add(session: "s2", task: "b")
        _ = runs.update(["s1": "working", "s2": "working"])
        _ = runs.update(["s1": "idle"])
        runs.remove("s1")
        #expect(runs.closeAll() == ["s1", "s2"])
        #expect(runs.runs.isEmpty && runs.sessions.isEmpty)
        // Saved before sessions were kept: taken from the runs.
        let old = Data(#"{"runs":[{"session":"s3","task":"c","started":true,"finished":false}]}"#.utf8)
        #expect(try JSONDecoder().decode(SelfModifyRuns.self, from: old).sessions == ["s3"])
    }

    @Test func survivesEncoding() throws {
        var runs = SelfModifyRuns()
        runs.add(session: "s1", task: "a")
        _ = runs.update(["s1": "working"])
        let back = try JSONDecoder().decode(SelfModifyRuns.self, from: JSONEncoder().encode(runs))
        #expect(back == runs)
    }
}
