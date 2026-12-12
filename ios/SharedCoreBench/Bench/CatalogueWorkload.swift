import Foundation

/// Benchmarks 8 and 9: a database already holding `rows` generated products, read `pageSize` at a time.
struct CatalogueWorkload {
    private let core: SharedCore
    private let pageSize: Int

    /// Seeds the core `open` returns; nil when it returns none.
    init?(rows: Int, seed: Int64, pageSize: Int, open: @escaping () -> SharedCore?) {
        let ingest = IngestWorkload(count: rows, seed: seed, open: open)
        guard let core = ingest.freshCore() else { return nil }
        self.core = core
        _ = ingest.ingest(into: core)
        self.pageSize = pageSize
    }

    /// Follows the cursor from the first page to the last; the ids in the order the pages held them.
    func pageThrough(_ query: Query) -> [Int64] {
        var ids: [Int64] = []
        var cursor: Int64?
        repeat {
            let page = page(cursor, query)
            ids += page.items.map(\.id)
            cursor = page.nextCursor
        } while cursor != nil
        return ids
    }

    /// The ids on the first page `query` keeps.
    func firstPage(_ query: Query) -> [Int64] {
        page(nil, query).items.map(\.id)
    }

    /// A failed page reads as an empty last page, so a benchmark's count check catches it.
    private func page(_ cursor: Int64?, _ query: Query) -> (items: [ProductSummary], nextCursor: Int64?) {
        let result = core.page(cursor: cursor, size: pageSize, query: query)
        guard case let .page(items, nextCursor) = result else { return ([], nil) }
        return (items, nextCursor)
    }
}
