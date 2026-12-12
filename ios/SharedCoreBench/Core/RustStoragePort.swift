import Foundation
import SharedCore
import SharedCoreRust

/// The Rust core's `StoragePort` over the app's KMP-typed `SqliteStoragePort`.
///
/// The app's port runs a transaction as a block, while the Rust core opens and closes one with `begin` and `commit`
/// or `rollback`, so the writes in between wait here and run inside the block at `commit`. The Rust core calls it
/// under its own lock, one call at a time, which is what makes the unguarded queue sendable.
final class RustStoragePort: SharedCoreRust::StoragePort, @unchecked Sendable {
    private let port: SharedCore::StoragePort
    private var writes: [() -> any StorageResult] = []

    init(port: SharedCore::StoragePort) {
        self.port = port
    }

    func begin() {}

    func commit() throws {
        let pending = writes
        writes = []
        let _: KotlinUnit = try value(port.transaction {
            pending.lazy.map { $0() }.first { $0 is SharedCore::StorageError } ?? Stored(value: KotlinUnit.shared)
        })
    }

    func rollback() {
        writes = []
    }

    func upsert(items: [ProductRow], generation: Int64) {
        writes.append { [port] in port.upsert(items: items.map(kmpDetail), generation: generation) }
    }

    func upsertOne(item: ProductRow, generation: Int64) {
        writes.append { [port] in port.upsertOne(item: kmpDetail(item), generation: generation) }
    }

    func markMissingDeleted(generation: Int64) {
        writes.append { [port] in port.markMissingDeleted(generation: generation) }
    }

    func query(query: SharedCoreRust::Query, cursor: Int64?, limit: UInt32) throws -> [SharedCoreRust::ProductSummary] {
        let rows: [SharedCore::ProductSummary] = try value(port.query(
            query: kmpQuery(query), cursor: cursor.map(KotlinLong.init(value:)), size: Int32(limit)))
        return rows.map {
            SharedCoreRust::ProductSummary(
                id: $0.id, title: $0.title, price: $0.price, discountedPrice: $0.discountedPrice, rating: $0.rating,
                thumbnail: $0.thumbnail)
        }
    }

    func get(id: Int64) throws -> SharedCoreRust::ProductDetail? {
        let detail: SharedCore::ProductDetail? = try value(port.get(id: id))
        return detail.map(rustDetail)
    }

    func categories() throws -> [String] {
        try value(port.categories())
    }

    func stats() throws -> SharedCoreRust::CoreStats {
        let stats: SharedCore::CoreStats = try value(port.stats())
        return SharedCoreRust::CoreStats(
            productCount: UInt64(stats.productCount), deletedCount: UInt64(stats.deletedCount))
    }
}

/// What `result` stored, as the type the port's method documents for it.
private func value<T>(_ result: any StorageResult) throws -> T {
    switch onEnum(of: result) {
    // swiftlint:disable:next force_cast
    case let .stored(stored): stored.value as! T
    case let .storageError(error): throw SharedCoreRust::StorageError.Failed(reason: error.message)
    }
}

private func kmpDetail(_ row: ProductRow) -> SharedCore::ProductDetail {
    SharedCore::ProductDetail(
        id: row.id, title: row.title, description: row.description, category: row.category, brand: row.brand,
        price: row.price, discountPercentage: row.discountPercentage, rating: row.rating, stock: row.stock,
        thumbnail: row.thumbnail, tags: row.tags)
}

private func kmpQuery(_ query: SharedCoreRust::Query) -> SharedCore::Query {
    SharedCore::Query(
        text: query.text ?? "", category: query.category, minPrice: query.minPrice.map(KotlinDouble.init(value:)),
        maxPrice: query.maxPrice.map(KotlinDouble.init(value:)), sort: kmpSort(query.sort))
}

private func kmpSort(_ sort: SharedCoreRust::Sort) -> SharedCore::Sort {
    switch sort {
    case .id: .id
    case .priceAsc: .priceAsc
    case .priceDesc: .priceDesc
    case .ratingDesc: .ratingDesc
    }
}

private func rustDetail(_ detail: SharedCore::ProductDetail) -> SharedCoreRust::ProductDetail {
    SharedCoreRust::ProductDetail(
        id: detail.id, title: detail.title, description: detail.description_, category: detail.category,
        brand: detail.brand, price: detail.price, discountPercentage: detail.discountPercentage,
        discountedPrice: detail.discountedPrice, rating: detail.rating, ratingBucket: rustBucket(detail.ratingBucket),
        stock: detail.stock, stockStatus: rustStockStatus(detail.stockStatus), thumbnail: detail.thumbnail,
        tags: detail.tags)
}

private func rustBucket(_ bucket: SharedCore::RatingBucket) -> SharedCoreRust::RatingBucket {
    switch bucket {
    case .excellent: .excellent
    case .good: .good
    case .fair: .fair
    case .poor: .poor
    }
}

private func rustStockStatus(_ status: SharedCore::StockStatus) -> SharedCoreRust::StockStatus {
    switch status {
    case .inStock: .inStock
    case .lowStock: .lowStock
    case .outOfStock: .outOfStock
    }
}
