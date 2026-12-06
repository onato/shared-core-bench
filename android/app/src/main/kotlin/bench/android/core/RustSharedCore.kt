package bench.android.core

import bench.rust.Core
import bench.rust.IngestResult as RustIngestResult
import bench.rust.StatsResult as RustStatsResult

class RustSharedCore(
    private val core: Core,
) {
    fun nextFetch(): FetchRequest? = core.nextFetch()?.let { FetchRequest(it.requestId.toLong(), it.url) }

    fun ingest(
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

    fun stats(): StatsResult =
        when (val result = core.stats()) {
            is RustStatsResult.Stats -> {
                StatsResult.Stats(CoreStats(result.productCount.toLong(), result.deletedCount.toLong()))
            }

            RustStatsResult.StorageFailed -> {
                StatsResult.StorageFailed
            }
        }

    fun refresh() = core.refresh()
}
