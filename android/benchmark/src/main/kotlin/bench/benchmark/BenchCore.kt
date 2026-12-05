package bench.benchmark

/** The calls a benchmark workload makes into a core; a second core is another implementation of it. */
interface BenchCore {
    /** Stores one product page as the first response a fresh core expects; how many products it accepted. */
    fun ingest(body: ByteArray): Int

    /** Up to [size] products after [cursor] whose title contains [search]; an empty [search] keeps every product. */
    fun page(
        cursor: Long?,
        size: Int,
        search: String,
    ): BenchPage
}

/** A page's product ids in order, and the cursor of the page after it, or null on the last. */
data class BenchPage(
    val ids: List<Long>,
    val nextCursor: Long?,
)
