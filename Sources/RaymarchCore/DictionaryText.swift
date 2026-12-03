import Foundation

/// One meaning from a dictionary or thesaurus entry.
public struct Sense: Equatable {
    public let partOfSpeech: String?
    public let text: String
    public init(partOfSpeech: String?, text: String) { self.partOfSpeech = partOfSpeech; self.text = text }
}

/// Turns the plain text macOS dictionaries return into short, one-line senses.
public enum DictionaryText {
    static let partsOfSpeech = ["noun", "verb", "adjective", "adverb", "pronoun", "preposition", "conjunction",
                                "exclamation", "determiner", "abbreviation", "prefix", "suffix", "interjection",
                                "article", "numeral"]
    static let sections = ["PHRASES", "PHRASAL VERBS", "DERIVATIVES", "ORIGIN", "USAGE"]

    /// Definitions: the gloss of each numbered sense and sub-sense, without examples.
    public static func definitions(_ text: String) -> [Sense] {
        blocks(body(text)).flatMap { pos, block in
            numbered(block).flatMap { sense in
                sense.components(separatedBy: " • ").compactMap { part -> Sense? in
                    let gloss = clean(String(part.split(separator: ":", maxSplits: 1).first ?? ""))
                    return gloss.isEmpty ? nil : Sense(partOfSpeech: pos, text: gloss)
                }
            }
        }
    }

    /// Synonyms: for each thesaurus sense, the list that follows its example sentence, antonyms dropped.
    public static func synonyms(_ text: String) -> [Sense] {
        blocks(body(text)).flatMap { pos, block in
            numbered(block).compactMap { sense -> Sense? in
                var s = sense
                if let r = s.range(of: " ANTONYMS") { s = String(s[..<r.lowerBound]) }
                // "<example sentence>. <synonym, synonym, …>"; senses without an example are all synonyms.
                if let r = s.range(of: ". "), !s[..<r.lowerBound].contains(",") { s = String(s[r.upperBound...]) }
                let list = clean(s)
                return list.isEmpty ? nil : Sense(partOfSpeech: pos, text: list)
            }
        }
    }

    /// The ORIGIN section, if any.
    public static func origin(_ text: String) -> String? {
        guard let r = text.range(of: " ORIGIN ") else { return nil }
        var rest = String(text[r.upperBound...])
        for s in sections where s != "ORIGIN" {
            if let e = rest.range(of: " \(s) ") { rest = String(rest[..<e.lowerBound]) }
        }
        let o = clean(rest)
        return o.isEmpty ? nil : o
    }

    /// The entry without trailing sections like PHRASES and ORIGIN.
    static func body(_ text: String) -> String {
        var t = text.replacingOccurrences(of: "\n", with: " ")
        for s in sections { if let r = t.range(of: " \(s) ") { t = String(t[..<r.lowerBound]) } }
        return t
    }

    /// Splits at parts of speech that start a block: at the very start of the entry's
    /// definitions, after the pronunciation ("| noun") or after a sentence ("… . verb").
    static func blocks(_ text: String) -> [(String?, String)] {
        let words = text.components(separatedBy: " ")
        var out: [(String?, [String])] = []
        for (i, w) in words.enumerated() {
            let prev = i > 0 ? words[i - 1] : ""
            let startsBlock = partsOfSpeech.contains(w)
                && (i <= 2 || prev == "|" || prev.hasSuffix(".") || prev.hasSuffix(")"))
            if startsBlock { out.append((w, [])) }
            else if !out.isEmpty { out[out.count - 1].1.append(w) }
        }
        if out.isEmpty { return [(nil, text)] }
        return out.map { ($0.0, $0.1.joined(separator: " ")) }
    }

    /// Splits a block at sense numbers ("1 …", "2 …"); drops inflection notes before the first.
    static func numbered(_ block: String) -> [String] {
        let words = block.components(separatedBy: " ")
        var senses: [[String]] = []
        var expect = 1
        for w in words {
            if w == String(expect) { senses.append([]); expect += 1; continue }
            if senses.isEmpty { senses.append([]) }
            senses[senses.count - 1].append(w)
        }
        var parts = senses.map { $0.joined(separator: " ") }
        // Text before "1" is the word's forms, e.g. "(happier | ˈhapēər |)"; skip it when numbered senses follow.
        if expect > 1, let first = parts.first, block.components(separatedBy: " ").first != "1" { _ = first; parts.removeFirst() }
        return parts
    }

    /// Trims spaces and a trailing period, and drops leading labels like "[attributive]".
    static func clean(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespaces)
        while t.hasPrefix("["), let close = t.firstIndex(of: "]") {
            t = String(t[t.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        }
        while t.hasSuffix(".") || t.hasSuffix(";") { t.removeLast() }
        return t.trimmingCharacters(in: .whitespaces)
    }
}
