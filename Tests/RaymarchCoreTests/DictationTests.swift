import Foundation
import Testing
@testable import RaymarchCore

@Suite struct DictationTests {
    private static func entry(_ text: String, at seconds: TimeInterval, app: String = "Rex") -> Dictation {
        Dictation(date: Date(timeIntervalSince1970: seconds), text: text, app: app, audioSeconds: 4.8449,
                  decodeMilliseconds: 31.96, pasteMilliseconds: 1.24)
    }

    @Test func logAppendsLinesAndReadsThemNewestFirst() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("raymarch-\(UUID().uuidString)/dictation.jsonl")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(DictationLog.load(from: url).isEmpty) // no file yet
        try DictationLog.append(Self.entry("the older\none", at: 1_796_700_000), to: url)
        try DictationLog.append(Self.entry("the newer one", at: 1_796_700_060, app: "Helium"), to: url)

        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines[0] == #"{"app":"Rex","audio_s":4.84,"decode_ms":32,"paste_ms":1.2,"text":"the older\none","ts":"2026-12-08T03:20:00Z"}"#)
        #expect(try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o600)

        try "not json\n".data(using: .utf8)!.append(to: url)
        let found = DictationLog.load(from: url)
        #expect(found.map(\.text) == ["the newer one", "the older\none"])
        #expect(found[1].preview == "the older one" && found[0].app == "Helium")
        #expect(found[1].date == Date(timeIntervalSince1970: 1_796_700_000) && found[1].decodeMilliseconds == 32)
    }

    @Test func searches() {
        let all = [Self.entry("send the invoice", at: 2, app: "Mail"), Self.entry("meeting notes", at: 1)]
        #expect(DictationLog.search(all, " ") == all)
        #expect(DictationLog.search(all, "Notes").map(\.text) == ["meeting notes"])
        #expect(DictationLog.search(all, "zzz").isEmpty)
    }

    @Test func holdingAndReleasingTheKey() {
        var hold = DictationHold()
        #expect(hold.handle(.keyUp(after: 1)) == nil && hold.state == .idle)
        #expect(hold.handle(.keyDown) == .startRecording && hold.state == .recording)
        #expect(hold.handle(.keyDown) == nil && hold.state == .recording) // the key repeating
        #expect(hold.handle(.keyUp(after: 1)) == .stopAndTranscribe && hold.state == .transcribing)
        // Until the text is out, the key does nothing.
        #expect(hold.handle(.keyDown) == nil && hold.handle(.keyUp(after: 1)) == nil && hold.handle(.otherKey) == nil)
        #expect(hold.state == .transcribing)
        #expect(hold.handle(.finished) == nil && hold.state == .idle)
        #expect(hold.handle(.keyDown) == .startRecording)
    }

    @Test func anotherKeyDuringTheHoldMakesItAModifier() {
        var hold = DictationHold()
        #expect(hold.handle(.otherKey) == nil && hold.state == .idle) // ordinary typing
        _ = hold.handle(.keyDown)
        #expect(hold.handle(.otherKey) == .discardRecording && hold.state == .idle)
        #expect(hold.handle(.keyUp(after: 1)) == nil && hold.state == .idle) // the release that follows pastes nothing
    }

    @Test func aTapKeepsRecordingUntilTheNextPressWhenTapIsOn() {
        var hold = DictationHold()
        // Off: a tap is a very short hold, which ends the recording.
        _ = hold.handle(.keyDown)
        #expect(hold.handle(.keyUp(after: 0.1)) == .stopAndTranscribe)
        _ = hold.handle(.finished)

        hold.tapLatches = true
        #expect(hold.handle(.keyDown) == .startRecording)
        #expect(hold.handle(.keyUp(after: 0.1)) == nil && hold.state == .latched)
        // Hands free: other keys and their releases leave the recording alone.
        #expect(hold.handle(.otherKey) == nil && hold.handle(.keyUp(after: 5)) == nil && hold.state == .latched)
        #expect(hold.handle(.keyDown) == .stopAndTranscribe && hold.state == .transcribing)
        #expect(hold.handle(.keyUp(after: 0.1)) == nil && hold.handle(.finished) == nil && hold.state == .idle)
        // Holding still works with tap on.
        _ = hold.handle(.keyDown)
        #expect(hold.handle(.keyUp(after: DictationHold.tap)) == .stopAndTranscribe)
    }

    @Test func holdKeysAndDefaults() throws {
        #expect(HoldKey(rawValue: "right_option")?.keyCode == 61 && HoldKey.rightOption.downMask == 0x40)
        #expect(HoldKey(rawValue: "space") == nil)
        #expect(Set(HoldKey.allCases.map(\.keyCode)).count == HoldKey.allCases.count)
        let d = try #require(Config.standard.extensions["dictation"])
        #expect(!d.enabled)
        #expect(try !d.bool("tap"))
        #expect(try HoldKey(rawValue: d.string("key")) == .rightOption)
        #expect(try d.path("model").hasSuffix("/FluidAudio/Models/parakeet-tdt-0.6b-v2-coreml"))
        #expect(Config.standard.commandSymbols["dictation:history"] == "waveform")
    }
}

private extension Data {
    func append(to url: URL) throws {
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        try file.seekToEnd()
        try file.write(contentsOf: self)
    }
}
