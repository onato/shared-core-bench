package bench.benchmark

import bench.rust.Core
import bench.rust.IngestResult
import bench.rust.PageResult
import bench.rust.Query
import bench.rust.Sort

/** The UniFFI Rust [Core] behind [BenchCore]. */
class RustBenchCore(
    private val core: Core,
) : BenchCore {
    // Kept between calls so a measured page call allocates no query of its own, as on KMP.
    private var query = Query(Sort.ID, text = "", category = null, minPrice = null, maxPrice = null)

    override fun ingest(body: ByteArray): Int =
        (core.ingest(FIRST_REQUEST, HTTP_OK, body) as IngestResult.Ingested).accepted.toInt()

    override fun page(
        cursor: Long?,
        size: Int,
        search: String,
    ): BenchPage {
        if (search != query.text) query = query.copy(text = search)
        val page = core.page(query, cursor, size) as PageResult.Page
        return BenchPage(page.items.map { it.id }, page.nextCursor)
    }

    private companion object {
        const val FIRST_REQUEST = 1UL
        const val HTTP_OK: UShort = 200u
    }
}
