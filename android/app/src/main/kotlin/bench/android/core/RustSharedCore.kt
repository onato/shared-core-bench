package bench.android.core

import bench.core.CoreConfig
import bench.rust.Core
import bench.rust.OpenResult
import bench.rust.PortCalls
import bench.rust.RustStoragePort
import bench.rust.openCore
import bench.rust.CategoriesResult as RustCategoriesResult
import bench.rust.CoreConfig as RustCoreConfig
import bench.rust.DetailResult as RustDetailResult
import bench.rust.IngestResult as RustIngestResult
import bench.rust.PageResult as RustPageResult
import bench.rust.ProductDetail as RustProductDetail
import bench.rust.ProductSummary as RustProductSummary
import bench.rust.Query as RustQuery
import bench.rust.RatingBucket as RustRatingBucket
import bench.rust.Sort as RustSort
import bench.rust.StatsResult as RustStatsResult
import bench.rust.StockStatus as RustStockStatus

class RustSharedCore(
    private val core: Core,
) : SharedCore {
    override fun nextFetch(): FetchRequest? = core.nextFetch()?.let { FetchRequest(it.requestId.toLong(), it.url) }

    override fun ingest(
        requestId: Long,
        status: Int,
        body: ByteArray,
    ): IngestResult =
        when (val result = core.ingest(requestId.toULong(), status.toUShort(), body)) {
            is RustIngestResult.Ingested -> IngestResult.Ingested(result.accepted.toInt(), result.rejected.toInt())
            is RustIngestResult.HttpStatus -> IngestResult.HttpStatus(result.v1.toInt())
            RustIngestResult.UnknownRequest -> IngestResult.Failed(IngestFailure.UnknownRequest)
            RustIngestResult.InvalidJson -> IngestResult.Failed(IngestFailure.InvalidJson)
            RustIngestResult.NotAProductPage -> IngestResult.Failed(IngestFailure.NotAProductPage)
            RustIngestResult.StorageFailed -> IngestResult.Failed(IngestFailure.StorageFailed)
        }

    override fun page(
        cursor: Long?,
        size: Int,
        query: Query,
    ): PageResult =
        when (val result = core.page(rustQuery(query), cursor, size)) {
            is RustPageResult.Page -> PageResult.Page(result.items.map(::summary), result.nextCursor)
            RustPageResult.InvalidSize -> PageResult.InvalidSize
            RustPageResult.StorageFailed -> PageResult.StorageFailed
        }

    override fun detail(id: Long): DetailResult =
        when (val result = core.detail(id)) {
            is RustDetailResult.Found -> DetailResult.Found(detailOf(result.v1))
            RustDetailResult.NotFound -> DetailResult.NotFound
            RustDetailResult.StorageFailed -> DetailResult.StorageFailed
        }

    override fun stats(): StatsResult =
        when (val result = core.stats()) {
            is RustStatsResult.Stats -> {
                StatsResult.Stats(CoreStats(result.productCount.toLong(), result.deletedCount.toLong()))
            }

            RustStatsResult.StorageFailed -> {
                StatsResult.StorageFailed
            }
        }

    override fun categories(): CategoriesResult =
        when (val result = core.categories()) {
            is RustCategoriesResult.Categories -> CategoriesResult.Categories(result.v1)
            RustCategoriesResult.StorageFailed -> CategoriesResult.StorageFailed
        }

    override fun refresh() = core.refresh()

    companion object {
        /**
         * Opens the Rust core on the database at [dbPath], fetching from where the KMP core does; null when it
         * can't.
         */
        fun open(dbPath: String): RustSharedCore? {
            val config = with(CoreConfig(dbPath)) { RustCoreConfig(baseUrl, pageSize.toULong()) }
            return when (val result = openCore(dbPath, config)) {
                is OpenResult.Opened -> RustSharedCore(result.core)
                OpenResult.OpenFailed -> null
            }
        }

        /**
         * Opens the Rust core on the app's [SqliteStoragePort] at [dbPath], writing each page the way [calls] says;
         * null when the port can't open there.
         */
        fun onPort(
            dbPath: String,
            calls: PortCalls,
        ): RustSharedCore? {
            val config = with(CoreConfig(dbPath)) { RustCoreConfig(baseUrl, pageSize.toULong()) }
            return SqliteStoragePort
                .openOrNull(
                    dbPath,
                )?.let { RustSharedCore(Core.withPort(config, RustStoragePort(it), calls)) }
        }
    }
}

private fun rustQuery(query: Query) = with(query) { RustQuery(rustSort(sort), text, category, minPrice, maxPrice) }

private fun rustSort(sort: Sort) =
    when (sort) {
        Sort.Id -> RustSort.ID
        Sort.PriceAsc -> RustSort.PRICE_ASC
        Sort.PriceDesc -> RustSort.PRICE_DESC
        Sort.RatingDesc -> RustSort.RATING_DESC
    }

private fun summary(summary: RustProductSummary) =
    with(summary) { ProductSummary(id, title, price, discountedPrice, rating, thumbnail) }

private fun detailOf(product: RustProductDetail) =
    with(product) {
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
            ratingBucket(ratingBucket),
            stock,
            stockStatus(stockStatus),
            thumbnail,
            tags,
        )
    }

private fun ratingBucket(bucket: RustRatingBucket) =
    when (bucket) {
        RustRatingBucket.EXCELLENT -> RatingBucket.Excellent
        RustRatingBucket.GOOD -> RatingBucket.Good
        RustRatingBucket.FAIR -> RatingBucket.Fair
        RustRatingBucket.POOR -> RatingBucket.Poor
    }

private fun stockStatus(status: RustStockStatus) =
    when (status) {
        RustStockStatus.IN_STOCK -> StockStatus.InStock
        RustStockStatus.LOW_STOCK -> StockStatus.LowStock
        RustStockStatus.OUT_OF_STOCK -> StockStatus.OutOfStock
    }
