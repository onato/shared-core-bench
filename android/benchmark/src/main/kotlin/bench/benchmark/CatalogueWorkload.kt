package bench.benchmark

/** Benchmarks 8 and 9: a database already holding [rows] generated products, read [pageSize] at a time. */
class CatalogueWorkload(
    cores: FreshCores,
    rows: Int,
    seed: Long,
    private val pageSize: Int,
) : AutoCloseable {
    private val ingest = IngestWorkload(cores, rows, seed)
    private val core = ingest.freshCore().also(ingest::ingestInto)

    /** Follows the cursor from the first page to the last; the ids in the order the pages held them. */
    fun pageThrough(search: String): List<Long> {
        val ids = mutableListOf<Long>()
        var cursor: Long? = null
        do {
            val page = core.page(cursor, pageSize, search)
            ids += page.ids
            cursor = page.nextCursor
        } while (cursor != null)
        return ids
    }

    /** The ids on the first page [search] keeps. */
    fun firstPage(search: String): List<Long> = core.page(cursor = null, pageSize, search).ids

    override fun close() = ingest.close()
}
