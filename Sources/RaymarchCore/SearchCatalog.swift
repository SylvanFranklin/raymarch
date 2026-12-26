import Foundation

/// Replace the rows and their index together when the source changes. Only the projection
/// passed to `name` is searchable. Neither it nor the index is needed to display results.
package struct SearchCatalog<Item> {
    package let items: [Item]
    package let index: SearchIndex

    package init(_ items: [Item], name: (Item) -> String) {
        self.items = items
        index = SearchIndex(names: items.map(name))
    }

    /// Most lists show everything for whitespace. Fixed choices and scripts require a truly empty field.
    package func search(_ query: String, trimBlank: Bool = true,
                        using backend: SearchIndex.Backend = .preferred) -> Results {
        let blank = query.isEmpty || (trimBlank && query.trimmingCharacters(in: .whitespaces).isEmpty)
        return Results(items: items, order: blank ? nil : index.rank(query, boost: [], using: backend))
    }

    /// Panel rows are lazy. Keep their snapshot even if a newer one arrives before they're drawn,
    /// without copying every matching document or transcript on each edit.
    package struct Results: RandomAccessCollection {
        fileprivate let items: [Item]
        fileprivate let order: [Int]?

        package var startIndex: Int { 0 }
        package var endIndex: Int { order?.count ?? items.count }
        package subscript(i: Int) -> Item { items[order?[i] ?? i] }
    }
}

extension SearchCatalog: Sendable where Item: Sendable {}
