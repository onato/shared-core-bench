package bench.android.core

import android.content.Context
import bench.android.CoreChoice
import bench.android.CoreFactory
import bench.android.CoreKind
import bench.android.OpenedCore
import bench.android.Storage
import bench.core.AndroidDrivers
import bench.core.Core
import bench.core.CoreConfig
import bench.core.CoreOpenResult
import bench.core.DriverFactory
import bench.core.PortCalls
import bench.lua.LuaSources
import java.io.File
import bench.core.CategoriesResult as CoreCategoriesResult
import bench.core.DetailResult as CoreDetailResult
import bench.core.IngestResult as CoreIngestResult
import bench.core.PageResult as CorePageResult
import bench.core.ProductDetail as CoreProductDetail
import bench.core.ProductSummary as CoreProductSummary
import bench.core.Query as CoreQuery
import bench.core.RatingBucket as CoreRatingBucket
import bench.core.Sort as CoreSort
import bench.core.StatsResult as CoreStatsResult
import bench.core.StockStatus as CoreStockStatus
import bench.rust.PortCalls as RustPortCalls

class KmpSharedCore(
    private val core: Core,
) : SharedCore {
    override fun nextFetch(): FetchRequest? = core.nextFetch()?.let { FetchRequest(it.requestId, it.url) }

    override fun ingest(
        requestId: Long,
        status: Int,
        body: ByteArray,
    ): IngestResult =
        when (val result = core.ingest(requestId, status, body)) {
            is CoreIngestResult.Decoded -> IngestResult.Ingested(result.accepted, result.rejected)
            is CoreIngestResult.HttpStatus -> IngestResult.HttpStatus(result.status)
            CoreIngestResult.UnknownRequest -> IngestResult.Failed(IngestFailure.UnknownRequest)
            CoreIngestResult.InvalidJson -> IngestResult.Failed(IngestFailure.InvalidJson)
            CoreIngestResult.NotAProductPage -> IngestResult.Failed(IngestFailure.NotAProductPage)
            CoreIngestResult.StorageFailed -> IngestResult.Failed(IngestFailure.StorageFailed)
        }

    override fun page(
        cursor: Long?,
        size: Int,
        query: Query,
    ): PageResult =
        when (val result = core.page(cursor, size, coreQuery(query))) {
            is CorePageResult.Page -> PageResult.Page(result.items.map(::summary), result.nextCursor)
            CorePageResult.InvalidSize -> PageResult.InvalidSize
            CorePageResult.StorageFailed -> PageResult.StorageFailed
        }

    private fun coreQuery(query: Query) = with(query) { CoreQuery(text, category, minPrice, maxPrice, coreSort(sort)) }

    private fun coreSort(sort: Sort) =
        when (sort) {
            Sort.Id -> CoreSort.Id
            Sort.PriceAsc -> CoreSort.PriceAsc
            Sort.PriceDesc -> CoreSort.PriceDesc
            Sort.RatingDesc -> CoreSort.RatingDesc
        }

    override fun detail(id: Long): DetailResult =
        when (val result = core.detail(id)) {
            is CoreDetailResult.Found -> DetailResult.Found(detailOf(result.product))
            CoreDetailResult.NotFound -> DetailResult.NotFound
            CoreDetailResult.StorageFailed -> DetailResult.StorageFailed
        }

    private fun detailOf(product: CoreProductDetail) =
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

    override fun stats(): StatsResult =
        when (val result = core.stats()) {
            is CoreStatsResult.Stats -> StatsResult.Stats(with(result.stats) { CoreStats(productCount, deletedCount) })
            CoreStatsResult.StorageFailed -> StatsResult.StorageFailed
        }

    override fun refresh() = core.refresh()

    override fun categories(): CategoriesResult =
        when (val result = core.categories()) {
            is CoreCategoriesResult.Categories -> CategoriesResult.Categories(result.names)
            CoreCategoriesResult.StorageFailed -> CategoriesResult.StorageFailed
        }

    companion object {
        fun create(
            context: Context,
            dbPath: String,
        ) = KmpSharedCore((Core.create(CoreConfig(dbPath), AndroidDrivers(context)) as CoreOpenResult.Opened).core)
    }
}

private fun ratingBucket(bucket: CoreRatingBucket) =
    when (bucket) {
        CoreRatingBucket.Excellent -> RatingBucket.Excellent
        CoreRatingBucket.Good -> RatingBucket.Good
        CoreRatingBucket.Fair -> RatingBucket.Fair
        CoreRatingBucket.Poor -> RatingBucket.Poor
    }

private fun stockStatus(status: CoreStockStatus) =
    when (status) {
        CoreStockStatus.InStock -> StockStatus.InStock
        CoreStockStatus.LowStock -> StockStatus.LowStock
        CoreStockStatus.OutOfStock -> StockStatus.OutOfStock
    }

private fun summary(summary: CoreProductSummary) =
    with(summary) { ProductSummary(id, title, price, discountedPrice, rating, thumbnail) }

/**
 * Opens the chosen core on its own database beside [path]: KMP embedded on [drivers] or on the app's
 * [SqliteStoragePort], Rust and Lua embedded or on the same port, Lua from its files in [luaCoreDir].
 */
class AndroidCores(
    private val path: String,
    private val drivers: DriverFactory,
    private val luaCoreDir: () -> File,
) : CoreFactory {
    override fun open(
        choice: CoreChoice,
        empty: Boolean,
    ): OpenedCore {
        if (empty) SQLITE_FILES.forEach { File(pathOf(choice.core) + it).delete() }
        openOtherThanKmp(choice)?.let { return it }
        val config = CoreConfig(path)
        return when (choice.storage) {
            Storage.Embedded -> {
                when (val result = Core.create(config, drivers)) {
                    is CoreOpenResult.Opened -> OpenedCore.Opened(KmpSharedCore(result.core))
                    CoreOpenResult.OpenFailed -> OpenedCore.OpenFailed(choice)
                }
            }

            Storage.Batched -> {
                kmpOnPort(choice, PortCalls.BATCHED)
            }

            Storage.Chatty -> {
                kmpOnPort(choice, PortCalls.CHATTY)
            }
        }
    }

    private fun kmpOnPort(
        choice: CoreChoice,
        calls: PortCalls,
    ): OpenedCore =
        SqliteStoragePort
            .openOrNull(
                path,
            )?.let { OpenedCore.Opened(KmpSharedCore(Core.create(CoreConfig(path), it, calls))) }
            ?: OpenedCore.OpenFailed(choice)

    /** Null when [choice] is KMP. */
    private fun openOtherThanKmp(choice: CoreChoice): OpenedCore? =
        when (choice.core) {
            CoreKind.Kmp -> null
            CoreKind.Rust -> openedOrFailed(choice, rust(choice.storage))
            CoreKind.Lua -> openedOrFailed(choice, lua(choice.storage))
        }

    private fun openedOrFailed(
        choice: CoreChoice,
        core: SharedCore?,
    ): OpenedCore = core?.let(OpenedCore::Opened) ?: OpenedCore.OpenFailed(choice)

    private fun lua(storage: Storage): SharedCore? =
        when (storage) {
            Storage.Embedded -> LuaSharedCore.open(luaCoreDir(), luaPath)
            Storage.Batched -> LuaSharedCore.onPort(luaCoreDir(), luaPath, PortCalls.BATCHED)
            Storage.Chatty -> LuaSharedCore.onPort(luaCoreDir(), luaPath, PortCalls.CHATTY)
        }

    private fun rust(storage: Storage): SharedCore? =
        when (storage) {
            Storage.Embedded -> RustSharedCore.open(rustPath)
            Storage.Batched -> RustSharedCore.onPort(rustPath, RustPortCalls.BATCHED)
            Storage.Chatty -> RustSharedCore.onPort(rustPath, RustPortCalls.CHATTY)
        }

    // Each core keeps its own file, so a switch never opens another core's schema.
    private val rustPath = File(path).resolveSibling("rust-${File(path).name}").path
    private val luaPath = File(path).resolveSibling("lua-${File(path).name}").path

    private fun pathOf(core: CoreKind) =
        when (core) {
            CoreKind.Kmp -> path
            CoreKind.Rust -> rustPath
            CoreKind.Lua -> luaPath
        }

    companion object {
        fun create(context: Context) =
            AndroidCores(
                context.getDatabasePath("products.db").path,
                AndroidDrivers(context),
                LuaSources(context)::directory,
            )
    }
}

// The database and the journal files SQLite keeps beside it.
private val SQLITE_FILES = listOf("", "-journal", "-wal", "-shm")
