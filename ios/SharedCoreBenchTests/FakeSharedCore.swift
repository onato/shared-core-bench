import Foundation
@testable import SharedCoreBench

/// An in-memory `SharedCore` for app tests. `remotePages` is the server's catalogue; a walk started by `refresh`
/// soft-deletes, once it ends, every product it did not see. `page` lists in id order and ignores `query`.
final class FakeSharedCore: SharedCore {
    /// While set, every `page` read fails as a storage error would.
    var storageFailing = false
    /// While set, every `detail` read fails as a storage error would.
    var detailFailing = false

    private var products: [Int64: ProductSummary]
    var remotePages: [[ProductSummary]]
    private let details: [Int64: ProductDetail]
    private var fetched = 0
    private var seenSinceRefresh: Set<Int64>?
    private var deleted: Set<Int64> = []

    init(stored: [ProductSummary] = [], remotePages: [[ProductSummary]] = [], details: [ProductDetail] = []) {
        products = Dictionary(uniqueKeysWithValues: stored.map { ($0.id, $0) })
        self.remotePages = remotePages
        self.details = Dictionary(uniqueKeysWithValues: details.map { ($0.id, $0) })
    }

    func nextFetch() -> FetchRequest? {
        guard fetched < remotePages.count else { return nil }
        let page = fetched + 1
        return FetchRequest(requestId: Int64(page), url: "https://fake.test/products?page=\(page)")
    }

    func ingest(requestId: Int64, status: Int, body: Data) -> IngestResult {
        guard requestId == nextFetch()?.requestId else { return .failed(.unknownRequest) }
        guard (200...299).contains(status) else { return .httpStatus(status) }
        let page = remotePages[fetched]
        fetched += 1
        for product in page { products[product.id] = product }
        deleted.subtract(page.map(\.id))
        if let seen = seenSinceRefresh?.union(page.map(\.id)) {
            seenSinceRefresh = seen
            if fetched == remotePages.count { deleted.formUnion(Set(products.keys).subtracting(seen)) }
        }
        return .ingested(accepted: page.count, rejected: 0)
    }

    func page(cursor: Int64?, size: Int, query: Query) -> PageResult {
        guard !storageFailing else { return .storageFailed }
        let sorted = products.values.filter { !deleted.contains($0.id) }.sorted { $0.id < $1.id }
        let after = sorted.filter { $0.id > cursor ?? .min }
        let items = Array(after.prefix(size))
        return .page(items: items, nextCursor: after.count > size ? items.last?.id : nil)
    }

    func detail(id: Int64) -> DetailResult {
        guard !detailFailing else { return .storageFailed }
        return details[id].map(DetailResult.found) ?? .notFound
    }

    func stats() -> StatsResult {
        .stats(CoreStats(productCount: Int64(products.count), deletedCount: Int64(deleted.count)))
    }

    func categories() -> CategoriesResult { .categories(Set(details.values.map(\.category)).sorted()) }

    func refresh() {
        fetched = 0
        seenSinceRefresh = []
    }
}
