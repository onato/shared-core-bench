package bench.benchmark

import bench.core.Core
import bench.core.IngestResult
import bench.core.PageResult
import bench.core.Query

/** The KMP [Core] behind [BenchCore]. */
class KmpBenchCore(
    private val core: Core,
) : BenchCore {
    // Kept between calls so a measured page call allocates no query of its own.
    private var query = Query()

    override fun ingest(body: ByteArray): Int =
        (core.ingest(FIRST_REQUEST, HTTP_OK, body) as IngestResult.Decoded).accepted

    override fun page(
        cursor: Long?,
        size: Int,
        search: String,
    ): BenchPage {
        if (search != query.text) query = Query(text = search)
        val page = core.page(cursor, size, query) as PageResult.Page
        return BenchPage(page.items.map { it.id }, page.nextCursor)
    }

    private companion object {
        const val FIRST_REQUEST = 1L
        const val HTTP_OK = 200
    }
}
