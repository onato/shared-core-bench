package bench.benchmark

import bench.core.IngestResult
import bench.core.Workloads
import bench.fixtures.ProductFixtures

/** Benchmark 6: decode one generated page of [count] products with [decode], storing nothing. */
class DecodeWorkload(
    count: Int,
    seed: Long,
    private val decode: (ByteArray) -> IngestResult? = Workloads::decode,
) {
    private val body = ProductFixtures.page(count, seed)

    fun decode(): IngestResult? = decode(body)
}

/** The Rust core's `decode`, reported the way the KMP core reports a decoded page. */
fun rustDecode(body: ByteArray): IngestResult =
    (bench.rust.decode(body) as bench.rust.IngestResult.Ingested).let {
        IngestResult.Decoded(it.accepted.toInt(), it.rejected.toInt())
    }
