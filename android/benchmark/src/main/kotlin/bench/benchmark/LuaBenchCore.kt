package bench.benchmark

import bench.lua.Filters
import bench.lua.IngestResult
import bench.lua.LuaCore
import bench.lua.PageResult

/** The Lua [LuaCore] behind [BenchCore]. */
class LuaBenchCore(
    private val core: LuaCore,
) : BenchCore {
    // Kept between calls so a measured page call allocates no filters of its own, as on KMP and Rust.
    private var filters = Filters(text = "")

    override fun ingest(body: ByteArray): Int =
        (core.ingest(FIRST_REQUEST, HTTP_OK, body) as IngestResult.Ingested).accepted.toInt()

    override fun page(
        cursor: Long?,
        size: Int,
        search: String,
    ): BenchPage {
        if (search != filters.text) filters = Filters(text = search)
        val page = core.page(cursor, size, filters) as PageResult.Page
        return BenchPage(page.items.map { it.id }, page.nextCursor)
    }

    private companion object {
        const val FIRST_REQUEST = 1L
        const val HTTP_OK = 200
    }
}
