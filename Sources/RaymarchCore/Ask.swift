import Foundation

/// A question typed after #: "# capital of france". A second # asks for more thought.
public enum Ask {
    public struct Request: Equatable {
        public let deep: Bool
        public let question: String
    }

    /// nil unless the query starts with #; the question is empty until something follows it.
    public static func request(fromQuery query: String) -> Request? {
        guard query.hasPrefix("#") else { return nil }
        let deep = query.hasPrefix("##")
        return Request(deep: deep, question: query.dropFirst(deep ? 2 : 1).trimmingCharacters(in: .whitespaces))
    }
}
