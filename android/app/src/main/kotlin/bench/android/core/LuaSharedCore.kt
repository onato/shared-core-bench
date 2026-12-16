package bench.android.core

import bench.core.PortCalls
import bench.lua.Filters
import bench.lua.LuaCore
import java.io.File
import bench.lua.CategoriesResult as LuaCategoriesResult
import bench.lua.DetailResult as LuaDetailResult
import bench.lua.IngestResult as LuaIngestResult
import bench.lua.PageResult as LuaPageResult
import bench.lua.ProductDetail as LuaProductDetail
import bench.lua.ProductSummary as LuaProductSummary
import bench.lua.RatingBucket as LuaRatingBucket
import bench.lua.Sort as LuaSort
import bench.lua.StatsResult as LuaStatsResult
import bench.lua.StockStatus as LuaStockStatus

/**
 * The Lua core behind the app's types. The app calls its core from several threads, and two in one Lua state corrupt
 * it, so every call holds this object's lock.
 */
class LuaSharedCore private constructor(
    private val core: LuaCore,
) : SharedCore {
    @Synchronized
    override fun nextFetch(): FetchRequest? = core.nextFetch()?.let { FetchRequest(it.requestId, it.url) }

    @Synchronized
    override fun ingest(
        requestId: Long,
        status: Int,
        body: ByteArray,
    ): IngestResult =
        when (val result = core.ingest(requestId, status, body)) {
            is LuaIngestResult.Ingested -> IngestResult.Ingested(result.accepted.toInt(), result.rejected.toInt())
            is LuaIngestResult.HttpStatus -> IngestResult.HttpStatus(result.status)
            LuaIngestResult.UnknownRequest -> IngestResult.Failed(IngestFailure.UnknownRequest)
            LuaIngestResult.InvalidJson -> IngestResult.Failed(IngestFailure.InvalidJson)
            LuaIngestResult.NotAProductPage -> IngestResult.Failed(IngestFailure.NotAProductPage)
            LuaIngestResult.StorageFailed -> IngestResult.Failed(IngestFailure.StorageFailed)
        }

    @Synchronized
    override fun page(
        cursor: Long?,
        size: Int,
        query: Query,
    ): PageResult =
        when (val result = core.page(cursor, size, filters(query), luaSort(query.sort))) {
            is LuaPageResult.Page -> PageResult.Page(result.items.map(::summary), result.nextCursor)
            LuaPageResult.InvalidSize -> PageResult.InvalidSize
            LuaPageResult.StorageFailed -> PageResult.StorageFailed
        }

    @Synchronized
    override fun detail(id: Long): DetailResult =
        when (val result = core.detail(id)) {
            is LuaDetailResult.Found -> DetailResult.Found(detailOf(result.product))
            LuaDetailResult.StorageFailed -> DetailResult.StorageFailed
            null -> DetailResult.NotFound
        }

    @Synchronized
    override fun stats(): StatsResult =
        when (val result = core.stats()) {
            is LuaStatsResult.Stats -> StatsResult.Stats(CoreStats(result.productCount, result.deletedCount))
            LuaStatsResult.StorageFailed -> StatsResult.StorageFailed
        }

    @Synchronized
    override fun categories(): CategoriesResult =
        when (val result = core.categories()) {
            is LuaCategoriesResult.Categories -> CategoriesResult.Categories(result.names)
            LuaCategoriesResult.StorageFailed -> CategoriesResult.StorageFailed
        }

    @Synchronized
    override fun refresh() = core.refresh()

    companion object {
        /** Opens the Lua core whose files are in [coreDir] on the database at [dbPath]; null when it can't. */
        fun open(
            coreDir: File,
            dbPath: String,
        ): LuaSharedCore? = LuaCore.open(coreDir, dbPath)?.let(::LuaSharedCore)

        /**
         * Opens the Lua core whose files are in [coreDir] on the app's [SqliteStoragePort] at [dbPath], writing each
         * page the way [calls] says; null when the port can't open there.
         */
        fun onPort(
            coreDir: File,
            dbPath: String,
            calls: PortCalls,
        ): LuaSharedCore? =
            SqliteStoragePort.openOrNull(dbPath)?.let { LuaSharedCore(LuaCore.openOnPort(coreDir, it, calls)) }
    }
}

private fun filters(query: Query) = with(query) { Filters(text, category, minPrice, maxPrice) }

private fun luaSort(sort: Sort) =
    when (sort) {
        Sort.Id -> LuaSort.Id
        Sort.PriceAsc -> LuaSort.PriceAsc
        Sort.PriceDesc -> LuaSort.PriceDesc
        Sort.RatingDesc -> LuaSort.RatingDesc
    }

private fun summary(summary: LuaProductSummary) =
    with(summary) { ProductSummary(id, title, price, discountedPrice, rating, thumbnail) }

private fun detailOf(product: LuaProductDetail) =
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

private fun ratingBucket(bucket: LuaRatingBucket) =
    when (bucket) {
        LuaRatingBucket.Excellent -> RatingBucket.Excellent
        LuaRatingBucket.Good -> RatingBucket.Good
        LuaRatingBucket.Fair -> RatingBucket.Fair
        LuaRatingBucket.Poor -> RatingBucket.Poor
    }

private fun stockStatus(status: LuaStockStatus) =
    when (status) {
        LuaStockStatus.InStock -> StockStatus.InStock
        LuaStockStatus.LowStock -> StockStatus.LowStock
        LuaStockStatus.OutOfStock -> StockStatus.OutOfStock
    }
