import Foundation
@testable import SharedCoreBench

/// An in-memory `SharedCore` for app tests. `remotePages` is the server's catalogue; a walk started by `refresh`
/// soft-deletes, once it ends, every product it did not see. `page` lists in `query.sort` order and keeps only
/// products whose title contains `query.text`, ignoring case, whose detail is in `query.category`, and whose
/// discounted price is within `query`'s bounds.
final class FakeSharedCore: SharedCore {
    /// While set, every `page` read fails as a storage error would.
    var storageFailing = false
    /// While set, every `detail` read fails as a storage error would.
    var detailFailing = false
    /// While set, every `categories` read fails as a storage error would.
    var categoriesFailing = false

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
        let matching = products.values.filter { !deleted.contains($0.id) && matches($0, query) }
        let sorted = matching.sorted { (sortKey($0, query.sort), $0.id) < (sortKey($1, query.sort), $1.id) }
        let after = cursor.map { cursor in Array(sorted.drop { $0.id != cursor }.dropFirst()) } ?? sorted
        let items = Array(after.prefix(size))
        return .page(items: items, nextCursor: after.count > size ? items.last?.id : nil)
    }

    private func sortKey(_ product: ProductSummary, _ sort: Sort) -> Double {
        switch sort {
        case .id: 0
        case .priceAsc: product.discountedPrice
        case .priceDesc: -product.discountedPrice
        case .ratingDesc: -product.rating
        }
    }

    private func matches(_ product: ProductSummary, _ query: Query) -> Bool {
        (query.text.isEmpty || product.title.localizedCaseInsensitiveContains(query.text))
            && (query.category == nil || details[product.id]?.category == query.category)
            && product.discountedPrice >= query.minPrice ?? -.infinity
            && product.discountedPrice <= query.maxPrice ?? .infinity
    }

    func detail(id: Int64) -> DetailResult {
        guard !detailFailing else { return .storageFailed }
        return details[id].map(DetailResult.found) ?? .notFound
    }

    func stats() -> StatsResult {
        .stats(CoreStats(productCount: Int64(products.count), deletedCount: Int64(deleted.count)))
    }

    func categories() -> CategoriesResult {
        guard !categoriesFailing else { return .storageFailed }
        return .categories(Set(details.values.map(\.category)).sorted())
    }

    func refresh() {
        fetched = 0
        seenSinceRefresh = []
    }
}
