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
