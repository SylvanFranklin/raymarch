import RaymarchCore

/// For small menus rebuilt from live state. Cache just the labels, never row actions
/// or payloads. A scan or selection change can replace rows without changing labels.
@MainActor
final class ModeSearch {
    private var labels: [String] = []
    private var index = SearchIndex(names: [])

    func prepare(_ names: [String]) -> SearchIndex {
        // String equality ignores canonical spelling, but UTF-8 length breaks score ties.
        if !labels.elementsEqual(names, by: { $0.utf8.elementsEqual($1.utf8) }) {
            labels = names
            index = SearchIndex(names: names)
        }
        return index
    }

    func filter<Row>(_ query: String, _ rows: [Row], name: (Row) -> String) -> [Row] {
        guard !AppDelegate.isBlank(query) else { return rows }
        return prepare(rows.map(name)).rank(query).map { rows[$0] }
    }

    func clear() {
        labels = []
        index = SearchIndex(names: [])
    }
}
