import Accelerate
import Foundation

/// The words of a dictionary by what they mean: one vector for each word, made from its definitions by
/// an embedding model, in one file. The words closest to the vector of a typed meaning are the answer,
/// so "fear of small spaces" finds claustrophobia.
public struct WordIndex: Sendable {
    /// What the index was made from. Another model, vector length, word list or dictionary needs a new one.
    public struct Stamp: Codable, Equatable, Sendable {
        public var model: String
        /// The vector length asked for; 0 = the model's own.
        public var dimensions: Int
        /// The word list and the dictionary.
        public var source: String

        public init(model: String, dimensions: Int, source: String) {
            self.model = model
            self.dimensions = dimensions
            self.source = source
        }
    }

    public let stamp: Stamp
    public let words: [String]
    /// The numbers of each vector.
    public let width: Int
    /// The file: the head, then `words.count` vectors of `width` 32-bit floats in the order of the words.
    private let data: Data
    private let offset: Int

    public static let storeURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Caches/dev.raymarch.Raymarch/words.index")

    private static let magic = Data("RMWORDS1".utf8)

    private struct Head: Codable {
        let stamp: Stamp
        let width: Int
        let words: [String]
    }

    /// `vectors` holds the vectors one after the other, each `width` long and of length 1.
    public init(stamp: Stamp, words: [String], width: Int, vectors: [Float]) throws {
        guard width > 0, vectors.count == words.count * width else {
            throw ConfigError("the word index has \(vectors.count) numbers for \(words.count) words of \(width)")
        }
        self.stamp = stamp
        self.words = words
        self.width = width
        data = vectors.withUnsafeBufferPointer { Data(buffer: $0) }
        offset = 0
    }

    private init(stamp: Stamp, words: [String], width: Int, data: Data, offset: Int) {
        self.stamp = stamp
        self.words = words
        self.width = width
        self.data = data
        self.offset = offset
    }

    /// The file is mapped, not read: a search touches all of it, and macOS can drop it from memory after.
    public static func load(from url: URL) throws -> WordIndex {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        guard data.count >= magic.count + 4, data.prefix(magic.count) == magic else { throw ConfigError("not a word index: \(url.path)") }
        let length = data.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: magic.count, as: UInt32.self))) }
        let start = magic.count + 4
        guard length > 0, data.count >= start + length else { throw ConfigError("the word index is cut short: \(url.path)") }
        let head = try JSONDecoder().decode(Head.self, from: data.subdata(in: start..<start + length))
        // The vectors start at a multiple of 4 bytes, where a float can be read in place.
        let offset = (start + length + 3) / 4 * 4
        guard head.width > 0, data.count == offset + head.words.count * head.width * 4 else {
            throw ConfigError("the word index is cut short: \(url.path)")
        }
        return WordIndex(stamp: head.stamp, words: head.words, width: head.width, data: data, offset: offset)
    }

    public func save(to url: URL) throws {
        let head = try JSONEncoder().encode(Head(stamp: stamp, width: width, words: words))
        var out = Self.magic
        withUnsafeBytes(of: UInt32(head.count).littleEndian) { out.append(contentsOf: $0) }
        out.append(head)
        while out.count % 4 != 0 { out.append(0) }
        out.append(data.subdata(in: offset..<data.count))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try out.write(to: url, options: .atomic)
    }

    /// The words closest to `query` (of length 1), closest first, `limit` at most, each with its cosine
    /// similarity. One pass of Accelerate over all the vectors.
    public func nearest(_ query: [Float], limit: Int) -> [(word: String, score: Float)] {
        guard limit > 0, query.count == width, !words.isEmpty else { return [] }
        var scores = [Float](repeating: 0, count: words.count)
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            let vectors = (base + offset).assumingMemoryBound(to: Float.self)
            vDSP_mmul(vectors, 1, query, 1, &scores, 1, vDSP_Length(words.count), 1, vDSP_Length(width))
        }
        // The best few, kept in order while the scores go by: cheaper than sorting them all.
        var best: [Int] = []
        best.reserveCapacity(limit + 1)
        for (i, s) in scores.enumerated() {
            if best.count == limit, let last = best.last, s <= scores[last] { continue }
            var at = best.count
            while at > 0, scores[best[at - 1]] < s { at -= 1 }
            best.insert(i, at: at)
            if best.count > limit { best.removeLast() }
        }
        return best.map { (words[$0], scores[$0]) }
    }

    /// The vector of a word of the index; one spelled with other capitals when that is all there is.
    public func vector(of word: String) -> [Float]? {
        guard let i = words.firstIndex(of: word) ?? words.firstIndex(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) else { return nil }
        return data.withUnsafeBytes { raw in
            Array(UnsafeRawBufferPointer(rebasing: raw[offset + i * width * 4..<offset + (i + 1) * width * 4]).bindMemory(to: Float.self))
        }
    }

    /// The words between `vectors` (each of length 1): the ones closest to their middle, closest first,
    /// `limit` at most. The words of `not`, the ones the vectors are of, are left out: each is close to
    /// the middle, and is no answer.
    public func between(_ vectors: [[Float]], limit: Int, not: [String] = []) -> [(word: String, score: Float)] {
        guard let middle = Self.middle(vectors) else { return [] }
        let out = Set(not.map { $0.lowercased() })
        return Array(nearest(middle, limit: limit + out.count).filter { !out.contains($0.word.lowercased()) }.prefix(limit))
    }

    /// The vector in the middle of `vectors`, of length 1. nil without two of one length, or when they
    /// cancel each other.
    public static func middle(_ vectors: [[Float]]) -> [Float]? {
        guard vectors.count >= 2, let width = vectors.first?.count, width > 0, vectors.allSatisfy({ $0.count == width }) else { return nil }
        var sum = [Float](repeating: 0, count: width)
        for v in vectors { vDSP_vadd(sum, 1, v, 1, &sum, 1, vDSP_Length(width)) }
        guard sum.contains(where: { abs($0) > 1e-6 }) else { return nil }
        return Embeddings.normalized(sum)
    }

    /// The words typed for dictionary:word: the texts between the commas, without the empty ones.
    public static func parts(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

/// The texts an embedding model reads for the word index.
public enum WordDocuments {
    /// Whether a dictionary's text for a looked-up word is the entry of that very word. A dictionary
    /// answers "stomachful" with the entry of "stomach", which is listed under its own word already.
    /// The entry starts with its word, then a number when words are spelled alike ("bank1").
    public static func isEntry(_ text: String, of word: String) -> Bool {
        guard !word.isEmpty, text.count > word.count,
              text.prefix(word.count).caseInsensitiveCompare(word) == .orderedSame else { return false }
        let rest = text.dropFirst(word.count).drop { $0.isNumber }
        return rest.first == " "
    }

    /// The text embedded for a word: its definitions, the first ones, as one line. nil without any.
    /// EmbeddingGemma wants the title and the text marked.
    public static func document(word: String, senses: [Sense], model: String) -> String? {
        var text = ""
        for sense in senses.prefix(8) {
            let next = text.isEmpty ? sense.text : text + "; " + sense.text
            if next.count > 500, !text.isEmpty { break }
            text = next
        }
        guard !text.isEmpty else { return nil }
        if text.count > 500 { text = String(text.prefix(500)) }
        return Embeddings.isGemma(model) ? "title: \(word) | text: \(text)" : "\(word): \(text)"
    }
}
