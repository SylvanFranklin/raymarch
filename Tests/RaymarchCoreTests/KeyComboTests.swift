import RaymarchCore
import Testing

@Suite struct KeyComboTests {
    @Test func submenuHotkeysRoundTripAndKeepOrdinaryKeysSingle() throws {
        let id = "cursor:effects/Whip"
        let combo = try KeyCombo(parsingHotkey: "Option + SHIFT + W w")
        #expect(combo.isDoublePress)
        #expect(combo.configString == "alt+shift+w w")
        #expect(combo.symbols == ["⌥", "⇧", "W", "W"])
        #expect(combo.firstPress == (try KeyCombo(parsing: "alt+shift+w")))
        #expect(combo.firstPress != combo)
        #expect(try combo == KeyCombo(parsingHotkey: "alt+shift+w shift+alt+w"))
        #expect(try !combo.acceptsSecondPress(KeyCombo(parsing: "alt+w")))
        for invalid in ["w w", "alt+shift+w x", "alt+shift+w cmd+w", "alt+w w w", "cmd+"] {
            #expect(throws: ConfigError.self) { try KeyCombo(parsingHotkey: invalid) }
        }
        #expect(throws: ConfigError.self) { try KeyCombo(parsing: "alt+shift+w w") }
        let text = ConfigWriter.set("", table: "hotkeys.commands", key: id, value: combo.configString)
        #expect(try Config.parse(text).commandHotkeys[id] == combo)
        #expect(throws: ConfigError.self) { try Config.parse(text + "\n[hotkeys.apps]\nOther = 'alt+shift+w'") }
        #expect(throws: ConfigError.self) { try Config.parse("hotkey = 'alt+shift+w'\n" + text) }
        let removed = ConfigWriter.set(text, table: "hotkeys.commands", key: id, value: nil)
        #expect(try Config.parse(removed).commandHotkeys[id] == nil)
        #expect(throws: ConfigError.self) { try Config.parse("[hotkeys.launcher]\n'cursor:effects/Whip' = 'alt+w w'") }
    }

    @Test func parsingPreservesSpellingAndIgnoresCaseAndSpaces() throws {
        let spelling = " Super + OPT + Control + Shift + ENTER "
        let combo = try KeyCombo(parsing: spelling)
        #expect(combo.keyCode == 36)
        #expect(combo.modifiers == [.command, .option, .control, .shift])
        #expect(combo.description == spelling)
        #expect(combo.configString == "ctrl+alt+shift+cmd+return")
        #expect(combo.symbols == ["Hyper", "↩"])
    }

    @Test(arguments: ["cmd", "command", "super", "alt", "opt", "option", "ctrl", "control", "shift"])
    func modifierAliases(_ alias: String) throws {
        let expected: [String: Modifiers] = [
            "cmd": .command, "command": .command, "super": .command,
            "alt": .option, "opt": .option, "option": .option,
            "ctrl": .control, "control": .control, "shift": .shift,
        ]
        #expect(try KeyCombo(parsing: alias + "+a").modifiers == expected[alias])
    }

    @Test func equalityAndHashIgnoreSpelling() throws {
        let captured = KeyCombo(keyCode: 53, modifiers: [.option, .command])
        let parsed = try KeyCombo(parsing: "cmd+option+ESC")
        #expect(captured == parsed)
        #expect(Set([captured, parsed]).count == 1)
        #expect(captured.description == "keycode 53")
        #expect(captured.configString == "alt+cmd+escape")
        #expect(captured.symbols == ["⌥", "⌘", "⎋"])
        #expect(captured != KeyCombo(keyCode: 53, modifiers: .option))
        #expect(captured != KeyCombo(keyCode: 36, modifiers: [.option, .command]))
    }

    @Test func everyNamedKeyRoundTrips() throws {
        for (name, code) in KeyCombo.keyCodes {
            let parsed = try KeyCombo(parsing: name)
            #expect(parsed.keyCode == code)
            #expect(parsed.modifiers.isEmpty)
            let canonical = try #require(parsed.configString)
            #expect(try KeyCombo(parsing: canonical) == parsed)
        }
    }

    @Test(arguments: [("backspace", "delete", "⌫"), ("enter", "return", "↩"),
                      ("left", "left", "←"), ("pagedown", "pagedown", "⇟"), ("f12", "f12", "F12")])
    func canonicalNamesAndCaps(_ input: String, _ canonical: String, _ cap: String) throws {
        let combo = try KeyCombo(parsing: input)
        #expect(combo.configString == canonical)
        #expect(combo.symbols == [cap])
    }

    @Test func functionKeysAndUnnamedKeyCodes() throws {
        for number in 1...12 {
            #expect(try KeyCombo(parsing: "f\(number)").isFunctionKey)
        }
        #expect(try !KeyCombo(parsing: "f").isFunctionKey)
        let unknown = KeyCombo(keyCode: .max, modifiers: .control)
        #expect(unknown.configString == nil)
        #expect(unknown.symbols == ["⌃", "?"])
        #expect(!unknown.isFunctionKey)
    }

    @Test(arguments: [("", "unknown key"), ("f13", "unknown key"), ("cmd", "unknown key"),
                      ("fn+a", "unknown modifier 'fn'"), ("a+tab", "unknown modifier 'a'"),
                      ("+a", "unknown modifier ''"), ("cmd++a", "unknown modifier ''"),
                      ("cmd+a+", "unknown key"), ("cmd+ +a", "unknown modifier ''"), ("+", "unknown key")])
    func rejectsInvalidInput(_ input: String, _ problem: String) {
        do {
            _ = try KeyCombo(parsing: input)
            Issue.record("Expected an invalid shortcut")
        } catch let error as ConfigError {
            #expect(error.description == "\(problem) in '\(input)'")
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
