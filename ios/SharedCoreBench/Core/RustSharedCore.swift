import Foundation
import SharedCoreRust

/// The Rust core behind the app's own types. The app module's types shadow the bindings' of the same name, so a bare
/// `FetchRequest` or `IngestResult` here is the app's.
struct RustSharedCore: SharedCore {
    private let core: Core

    /// The Rust core on `storage` at `dbPath`; `empty` first deletes the database. `nil` when it can't be opened.
    static func open(_ storage: StorageVariant, dbPath: String, empty: Bool) -> RustSharedCore? {
        if empty {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: dbPath + suffix) }
        }
        switch storage {
        case .embedded: return embedded(dbPath: dbPath)
        case .batched: return create(swiftPortAt: dbPath, calls: .batched)
        case .chatty: return create(swiftPortAt: dbPath, calls: .chatty)
        }
    }

    private static func embedded(dbPath: String) -> RustSharedCore? {
        let config = CoreConfig(baseUrl: "https://dummyjson.com/products", pageSize: 20)
        guard case let .opened(core) = openCore(dbPath: dbPath, config: config) else {
            return nil
        }
        return RustSharedCore(core: core)
    }

    /// The Rust core on the app's own `SqliteStoragePort` at `dbPath`, handing it each page as `calls` says.
    /// `nil` when the port can't open it.
    static func create(swiftPortAt dbPath: String, calls: PortCalls) -> RustSharedCore? {
        let config = CoreConfig(baseUrl: "https://dummyjson.com/products", pageSize: 20)
        guard let port = SqliteStoragePort(dbPath: dbPath) else {
            return nil
        }
        return RustSharedCore(
            core: Core.withPort(config: config, port: RustStoragePort(port: port), calls: rustCalls(calls)))
    }

    func nextFetch() -> FetchRequest? {
        core.nextFetch().map { FetchRequest(requestId: Int64($0.requestId), url: $0.url) }
    }

    func ingest(requestId: Int64, status: Int, body: Data) -> IngestResult {
        switch core.ingest(requestId: UInt64(requestId), status: UInt16(status), body: body) {
        case let .ingested(accepted, rejected): .ingested(accepted: Int(accepted), rejected: Int(rejected))
        case let .httpStatus(status): .httpStatus(Int(status))
        case .unknownRequest: .failed(.unknownRequest)
        case .invalidJson: .failed(.invalidJson)
        case .notAProductPage: .failed(.notAProductPage)
        case .storageFailed: .failed(.storageFailed)
        }
    }

    func page(cursor: Int64?, size: Int, query: Query) -> PageResult {
        switch core.page(query: rustQuery(query), cursor: cursor, size: Int32(size)) {
        case let .page(items, nextCursor): .page(items: items.map(summary), nextCursor: nextCursor)
        case .invalidSize: .invalidSize
        case .storageFailed: .storageFailed
        }
    }

    func detail(id: Int64) -> DetailResult {
        switch core.detail(id: id) {
        case let .found(product): .found(productDetail(product))
        case .notFound: .notFound
        case .storageFailed: .storageFailed
        }
    }

    func stats() -> StatsResult {
        switch core.stats() {
        case let .stats(productCount, deletedCount):
            .stats(CoreStats(productCount: Int64(productCount), deletedCount: Int64(deletedCount)))
        case .storageFailed: .storageFailed
        }
    }

    func categories() -> CategoriesResult {
        switch core.categories() {
        case let .categories(names): .categories(names)
        case .storageFailed: .storageFailed
        }
    }

    func refresh() {
        core.refresh()
    }
}

private func rustCalls(_ calls: PortCalls) -> SharedCoreRust.PortCalls {
    switch calls {
    case .batched: .batched
    case .chatty: .chatty
    }
}

private func rustQuery(_ query: Query) -> SharedCoreRust.Query {
    SharedCoreRust.Query(
        sort: rustSort(query.sort), text: query.text, category: query.category,
        minPrice: query.minPrice, maxPrice: query.maxPrice)
}

private func rustSort(_ sort: Sort) -> SharedCoreRust.Sort {
    switch sort {
    case .id: .id
    case .priceAsc: .priceAsc
    case .priceDesc: .priceDesc
    case .ratingDesc: .ratingDesc
    }
}

private func summary(_ summary: SharedCoreRust.ProductSummary) -> ProductSummary {
    ProductSummary(
        id: summary.id, title: summary.title, price: summary.price,
        discountedPrice: summary.discountedPrice, rating: summary.rating, thumbnail: summary.thumbnail)
}

private func productDetail(_ product: SharedCoreRust.ProductDetail) -> ProductDetail {
    ProductDetail(
        id: product.id,
        title: product.title,
        description: product.description,
        category: product.category,
        brand: product.brand,
        price: product.price,
        discountPercentage: product.discountPercentage,
        discountedPrice: product.discountedPrice,
        rating: product.rating,
        ratingBucket: ratingBucket(product.ratingBucket),
        stock: product.stock,
        stockStatus: stockStatus(product.stockStatus),
        thumbnail: product.thumbnail,
        tags: product.tags)
}

private func ratingBucket(_ bucket: SharedCoreRust.RatingBucket) -> RatingBucket {
    switch bucket {
    case .excellent: .excellent
    case .good: .good
    case .fair: .fair
    case .poor: .poor
    }
}

private func stockStatus(_ status: SharedCoreRust.StockStatus) -> StockStatus {
    switch status {
    case .inStock: .inStock
    case .lowStock: .lowStock
    case .outOfStock: .outOfStock
    }
}
