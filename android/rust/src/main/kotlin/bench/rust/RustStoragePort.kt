package bench.rust

import bench.core.StorageError
import bench.core.StorageResult
import bench.core.Stored

/**
 * The Rust core's [StoragePort] over the app's KMP-typed [port].
 *
 * [port] runs a transaction as a block, while the Rust core opens and closes one with [begin] and
 * [commit] or [rollback], so the writes in between wait here and run inside the block at [commit].
 */
class RustStoragePort(
    private val port: bench.core.StoragePort,
) : StoragePort {
    private val writes = mutableListOf<() -> StorageResult<Unit>>()

    override fun begin() = Unit

    override fun commit() {
        val pending = writes.toList()
        writes.clear()
        port
            .transaction { pending.asSequence().map { it() }.firstOrNull { it is StorageError } ?: Stored(Unit) }
            .orThrow()
    }

    override fun rollback() = writes.clear()

    override fun upsert(
        items: List<ProductRow>,
        generation: Long,
    ) {
        writes += { port.upsert(items.map(::detailOf), generation) }
    }

    override fun upsertOne(
        item: ProductRow,
        generation: Long,
    ) {
        writes += { port.upsertOne(detailOf(item), generation) }
    }

    override fun markMissingDeleted(generation: Long) {
        writes += { port.markMissingDeleted(generation) }
    }

    override fun query(
        query: Query,
        cursor: Long?,
        limit: UInt,
    ): List<ProductSummary> =
        port.query(queryOf(query), cursor, limit.toInt()).orThrow().map { summary ->
            with(summary) { ProductSummary(id, title, price, discountedPrice, rating, thumbnail) }
        }

    override fun get(id: Long): ProductDetail? = port.get(id).orThrow()?.let(::detailOf)

    override fun categories(): List<String> = port.categories().orThrow()

    override fun stats(): CoreStats =
        port.stats().orThrow().let { CoreStats(it.productCount.toULong(), it.deletedCount.toULong()) }
}

private fun <T> StorageResult<T>.orThrow(): T =
    when (this) {
        is Stored -> value
        is StorageError -> throw StorageException.Failed(message)
    }

private fun detailOf(row: ProductRow) =
    with(row) {
        bench.core.ProductDetail(
            id,
            title,
            description,
            category,
            brand,
            price,
            discountPercentage,
            rating,
            stock,
            thumbnail,
            tags,
        )
    }

private fun detailOf(detail: bench.core.ProductDetail) =
    with(detail) {
        ProductDetail(
            id,
            title,
            description,
            category,
            brand,
            price,
            discountPercentage,
            discountedPrice,
            rating,
            ratingBucketOf(ratingBucket),
            stock,
            stockStatusOf(stockStatus),
            thumbnail,
            tags,
        )
    }

private fun ratingBucketOf(bucket: bench.core.RatingBucket) =
    when (bucket) {
        bench.core.RatingBucket.Excellent -> RatingBucket.EXCELLENT
        bench.core.RatingBucket.Good -> RatingBucket.GOOD
        bench.core.RatingBucket.Fair -> RatingBucket.FAIR
        bench.core.RatingBucket.Poor -> RatingBucket.POOR
    }

private fun stockStatusOf(status: bench.core.StockStatus) =
    when (status) {
        bench.core.StockStatus.InStock -> StockStatus.IN_STOCK
        bench.core.StockStatus.LowStock -> StockStatus.LOW_STOCK
        bench.core.StockStatus.OutOfStock -> StockStatus.OUT_OF_STOCK
    }

private fun queryOf(query: Query) =
    with(query) { bench.core.Query(text.orEmpty(), category, minPrice, maxPrice, sortOf(sort)) }

private fun sortOf(sort: Sort) =
    when (sort) {
        Sort.ID -> bench.core.Sort.Id
        Sort.PRICE_ASC -> bench.core.Sort.PriceAsc
        Sort.PRICE_DESC -> bench.core.Sort.PriceDesc
        Sort.RATING_DESC -> bench.core.Sort.RatingDesc
    }
