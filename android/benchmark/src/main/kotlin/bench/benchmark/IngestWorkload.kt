package bench.benchmark

import bench.fixtures.ProductFixtures

/** Benchmark 7: ingest one generated page of [count] products into a fresh database. */
class IngestWorkload(
    private val cores: FreshCores,
    count: Int,
    seed: Long,
) : AutoCloseable {
    private val body = ProductFixtures.page(count, seed)

    fun freshCore(): BenchCore = cores.freshCore()

    /** How many products [core] accepted. */
    fun ingestInto(core: BenchCore): Int = core.ingest(body)

    override fun close() = cores.close()
}
