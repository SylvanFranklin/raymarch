/// The search field of the actions menu.
public enum ActionSearch {
    /// Indexes of the titles that match the text, best match first; every index, in order, for no text.
    public static func matching(_ query: String, in titles: [String]) -> [Int] {
        matching(query, in: SearchIndex(names: titles))
    }

    package static func matching(_ query: String, in index: SearchIndex) -> [Int] {
        query.trimmingCharacters(in: .whitespaces).isEmpty ? Array(0..<index.count) : index.rankByScore(query)
    }
}
