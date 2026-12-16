package bench.lua

// `core-lua/bridge/jni` builds these types by name and constructor signature, so change both together.

/** The request the host should make next. */
data class FetchRequest(
    val requestId: Long,
    val url: String,
)

sealed interface IngestResult {
    data class Ingested(
        val accepted: Long,
        val rejected: Long,
    ) : IngestResult

    data class HttpStatus(
        val status: Int,
    ) : IngestResult

    data object UnknownRequest : IngestResult

    data object InvalidJson : IngestResult

    data object NotAProductPage : IngestResult

    data object StorageFailed : IngestResult
}

sealed interface StatsResult {
    /** [productCount] counts every stored product, soft-deleted ones included. */
    data class Stats(
        val productCount: Long,
        val deletedCount: Long,
    ) : StatsResult

    data object StorageFailed : StatsResult
}

data class ProductSummary(
    val id: Long,
    val title: String,
    val price: Double,
    val discountedPrice: Double,
    val rating: Double,
    val thumbnail: String,
)

sealed interface PageResult {
    /** [nextCursor] is null on the last page. */
    data class Page(
        val items: List<ProductSummary>,
        val nextCursor: Long?,
    ) : PageResult

    data object InvalidSize : PageResult

    data object StorageFailed : PageResult
}

enum class RatingBucket { Excellent, Good, Fair, Poor }

enum class StockStatus { InStock, LowStock, OutOfStock }

data class ProductDetail(
    val id: Long,
    val title: String,
    val description: String,
    val category: String,
    val brand: String?,
    val price: Double,
    val discountPercentage: Double,
    val discountedPrice: Double,
    val rating: Double,
    val ratingBucket: RatingBucket,
    val stock: Long,
    val stockStatus: StockStatus,
    val thumbnail: String,
    val tags: List<String>,
)

sealed interface DetailResult {
    data class Found(
        val product: ProductDetail,
    ) : DetailResult

    data object StorageFailed : DetailResult
}

sealed interface CategoriesResult {
    data class Categories(
        val names: List<String>,
    ) : CategoriesResult

    data object StorageFailed : CategoriesResult
}
