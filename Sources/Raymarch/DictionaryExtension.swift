import AppKit
import RaymarchCore

/// words:dictionary looks up what you type (or the selected word) in the macOS dictionaries. The list
/// has the definitions, then the synonyms from a thesaurus, then the origin, each with its part of
/// speech at the right; the pane beside it has the whole text of the selected one, with its examples.
/// Choosing a row copies its text.
@MainActor
final class DictionaryExtension: LauncherExtension {
    static let id = "dictionary"
    private let host: ExtensionHost
    private let dictionary = Dictionary()
    private var definitions = "", thesaurus = "", placeholder = ""
    private var useTyped = true
    private var keepOpen = true
    /// Whether the launcher is open, so the selected word is only copied out of another app.
    private let launcherVisible: () -> Bool

    private let defaults: UserDefaults
    init(host: ExtensionHost, defaults: UserDefaults = .standard, launcherVisible: @escaping () -> Bool) {
        self.defaults = defaults
        recent = defaults.stringArray(forKey: "dictionaryRecent") ?? []
        self.host = host
        self.launcherVisible = launcherVisible
    }

    func apply(_ s: ExtensionSettings) throws {
        definitions = try s.string("definitions")
        thesaurus = try s.string("thesaurus")
        placeholder = try s.string("placeholder")
        useTyped = try s.bool("use_typed")
        keepOpen = try s.bool("keep_open")
    }

    var commands: [Command] {
        var list = [Command(id: "dictionary",
                            withText: useTyped ? { [unowned self] in host.show(searchMode, $0) } : nil, scope: "words") { [unowned self] in
            host.present(searchMode, SelectedText.word(allowCopy: !launcherVisible()))
        }]
        list.append(Command(id: "synonym_search",
                            withText: useTyped ? { [unowned self] in host.show(synonymMode, $0) } : nil, scope: "words") { [unowned self] in
            host.present(synonymMode, SelectedText.word(allowCopy: !launcherVisible()))
        })
        return list
    }

    // MARK: Search

    var searchMode: PanelMode {
        PanelMode(name: "dictionary", placeholder: placeholder, search: { [unowned self] q in
            let word = q.trimmingCharacters(in: .whitespacesAndNewlines)
            if word.isEmpty {
                track(nil)
                return PanelResults(recentRows())
            }
            return PanelResults(rows(for: word))
        }, onClose: host.backToRoot, showsDetail: true, staysOpen: keepOpen, onLeave: { [weak self] in self?.savePending() })
    }

    private var recent: [String] {
        didSet { defaults.set(recent, forKey: "dictionaryRecent") }
    }
    private var pending: String?
    private var delay: Task<Void, Never>?

    // Save the last successful lookup on exit, or once typing settles.
    private func track(_ word: String?) {
        guard pending != word, !host.warming() else { return }
        delay?.cancel()
        pending = word
        guard word != nil else { return }
        delay = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(850)) } catch { return }
            self?.savePending()
        }
    }

    private func savePending() {
        delay?.cancel()
        if let pending, recent.first != pending {
            recent = DictionaryText.recording(pending, in: recent)
        }
        pending = nil
    }

    private func recentRows() -> [PanelItem] {
        guard !recent.isEmpty else {
            return [PanelItem(title: "Look up a word", symbol: "book", keepsOpen: true,
                              detail: { PanelDetail(id: "dictionary-start",
                                  preview: .text("Type a word to see definitions, examples and synonyms. Your recent lookups will appear here."),
                                  headline: "Dictionary", wrapsWords: true) },
                              launchTitle: "Back to Search", action: host.backToRoot)]
        }
        return recent.map(recentRow)
    }

    private func recentRow(_ word: String) -> PanelItem {
        PanelItem(title: word, symbol: "clock", kind: ItemKind(label: "Recent"), keepsOpen: true,
                  detail: { [unowned self] in
            let entry = dictionary.entry(word, definitions: definitions, thesaurus: thesaurus)
            let summary = outline(entry)
            return PanelDetail(id: "recent:" + word,
                               preview: .text(summary.isEmpty ? entry.synonyms.map(\.text).joined(separator: "\n") : summary),
                               headline: word, wrapsWords: true)
        }, launchTitle: "Look Up", extraActions: [
            PanelAction(title: "Remove from History", shortcut: nil) { [unowned self] in
                recent.removeAll { $0 == word }
                host.refresh("dictionary")
            },
            PanelAction(title: "Clear Lookup History", shortcut: nil) { [unowned self] in
                recent = []
                host.refresh("dictionary")
            }
        ], action: { [host] in host.setQuery(word) })
    }

    private func tint(_ part: String?, archaic: Bool = false) -> NSColor? {
        let bg = host.appearance().background
        let dark = bg.r * 0.299 + bg.g * 0.587 + bg.b * 0.114 < 0.5
        if archaic {
            return dark ? NSColor(srgbRed: 1, green: 0.83, blue: 0.42, alpha: 1)
                        : NSColor(srgbRed: 0.48, green: 0.25, blue: 0.01, alpha: 1)
        }
        let hue: CGFloat
        switch part {
        case "noun": hue = 0.58
        case "verb": hue = 0.36
        case "adjective": hue = 0.76
        case "adverb": hue = 0.06
        case "pronoun": hue = 0.49
        case "preposition": hue = 0.92
        case "conjunction": hue = 0.13
        case nil: return nil
        default: hue = 0.65
        }
        return NSColor(hue: hue, saturation: dark ? 0.46 : 0.85, brightness: dark ? 1 : 0.54, alpha: 1)
    }

    private func copy(_ text: String) -> () -> Void {
        { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
    }

    private var lastSuggestions: (word: String, candidates: [String])?

    /// Ask macOS only on a miss. A repeated panel refresh can reuse the spell checker's answer.
    private func suggestions(for word: String) -> [String] {
        guard (2...64).contains(word.utf16.count), word.allSatisfy(\.isLetter) else { return [] }
        if let lastSuggestions, lastSuggestions.word == word { return lastSuggestions.candidates }
        let checker = NSSpellChecker.shared
        let range = NSRange(location: 0, length: word.utf16.count)
        let guesses = word.count < 3 ? [] : checker.guesses(forWordRange: range, in: word, language: nil, inSpellDocumentWithTag: 0)
        let completions = checker.completions(forPartialWordRange: range, in: word, language: nil, inSpellDocumentWithTag: 0)
        let candidates = DictionaryText.suggestions(for: word, guesses: guesses ?? [], completions: completions ?? [])
        lastSuggestions = (word, candidates)
        return candidates
    }

    /// Only offer spellings that open a real entry in the configured dictionaries.
    private func suggestionRows(for word: String) -> [PanelItem] {
        var rows: [PanelItem] = []
        for candidate in suggestions(for: word) {
            let entry = dictionary.entry(candidate, definitions: definitions, thesaurus: thesaurus)
            let definition = outline(entry)
            let preview = definition.isEmpty ? entry.synonyms.map(\.text).joined(separator: "\n") : definition
            guard !preview.isEmpty else { continue }
            rows.append(PanelItem(title: candidate, iconPath: nil, kind: ItemKind(label: "Suggestion"), keepsOpen: true,
                                  detail: { PanelDetail(id: word + "\u{1}suggest:" + candidate, preview: .text(preview),
                                                        headline: candidate, wrapsWords: true) },
                                  launchTitle: "Look Up", action: { [host] in host.setQuery(candidate) }))
            if rows.count == 5 { break }
        }
        return rows
    }

    /// The whole entry as text: the definitions under their parts of speech, then the origin.
    private func outline(_ entry: Dictionary.Entry) -> String {
        var text = DictionaryText.outline(entry.senses)
        if let origin = entry.origin { text += (text.isEmpty ? "" : "\n\n") + "origin\n" + origin }
        return text
    }

    /// A row for each definition, list of synonyms and the origin. The part of speech is not in the
    /// title: it is short at the right ("adj."), and in full in the pane.
    private func rows(for word: String) -> [PanelItem] {
        let entry = dictionary.entry(word, definitions: definitions, thesaurus: thesaurus)
        func row(_ text: String, label: String, id: String, preview: String, kind: String,
                 partOfSpeech: String?, archaic: Bool = false) -> PanelItem {
            let color = tint(partOfSpeech, archaic: archaic)
            let heading = [word, kind == "Definition" ? nil : kind, partOfSpeech, archaic ? "archaic" : nil].compactMap { $0 }.joined(separator: "  ·  ")
            return PanelItem(title: text, kind: ItemKind(label: label, tint: color, glow: archaic),
                             detail: { PanelDetail(id: word + "\u{1}" + id, preview: .text(preview),
                                                   headline: heading, headlineColor: color, wrapsWords: true) },
                             copy: ("Copy Word", copy(word)), launchTitle: "Copy " + kind, action: copy(text))
        }
        var items: [PanelItem] = []
        for (i, s) in entry.senses.enumerated() {
            let examples = s.examples.map { "“\($0)”" }.joined(separator: "\n")
            items.append(row(s.text, label: DictionaryText.label(s.partOfSpeech) ?? "def.", id: "d\(i)",
                             preview: examples.isEmpty ? s.text : s.text + "\n\n" + examples, kind: "Definition",
                             partOfSpeech: s.partOfSpeech, archaic: s.isArchaic))
        }
        for (i, s) in entry.synonyms.enumerated() {
            items.append(row(s.text, label: "syn.", id: "s\(i)", preview: s.text, kind: "Synonyms", partOfSpeech: s.partOfSpeech))
        }
        if let origin = entry.origin {
            items.append(row(origin, label: "origin", id: "o", preview: origin, kind: "Origin", partOfSpeech: nil))
        }
        track(items.isEmpty ? nil : word)
        if !items.isEmpty { return items }
        let prefix = word.lowercased()
        let matches = recent.filter { $0.lowercased().hasPrefix(prefix) }.prefix(5)
        let suggestions = suggestionRows(for: word).filter { !matches.contains($0.title) }
        if !matches.isEmpty || !suggestions.isEmpty {
            return matches.map(recentRow) + suggestions
        }
        return [PanelItem(title: "No matching entry", symbol: "magnifyingglass", keepsOpen: true,
                          detail: { PanelDetail(id: "miss:" + word,
                              preview: .text("Keep typing or try a different spelling. Press Return to clear the search."),
                              headline: word, wrapsWords: true) },
                          launchTitle: "Clear Search", action: { [host] in host.setQuery("") })]
    }

    // MARK: Synonyms

    var synonymMode: PanelMode {
        PanelMode(name: "synonym-search", placeholder: "find synonyms for a word", search: { [unowned self] q in
            let word = q.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty else { return .empty }
            let entry = dictionary.entry(word, definitions: definitions, thesaurus: thesaurus)
            let matches = SynonymSearch.choices(entry.synonyms, excluding: word)
            guard !matches.isEmpty else {
                return PanelResults([PanelItem(title: "No synonyms found for “\(word)”", keepsOpen: true) {}])
            }
            return PanelResults(count: matches.count) { [unowned self] i in
                let match = matches[i]
                return PanelItem(title: match.text,
                                 kind: ItemKind(label: DictionaryText.label(match.partOfSpeech) ?? "syn.", tint: tint(match.partOfSpeech)),
                                 detail: { [unowned self] in
                    let definition = outline(dictionary.entry(match.text, definitions: definitions, thesaurus: thesaurus))
                    return PanelDetail(id: word + "\u{1}" + match.text,
                                       preview: .text(definition.isEmpty ? match.text : definition), wrapsWords: true,
                                       information: [("Synonym of", word, nil)])
                }, action: copy(match.text))
            }
        }, onClose: host.backToRoot, showsDetail: true, staysOpen: keepOpen)
    }
}
