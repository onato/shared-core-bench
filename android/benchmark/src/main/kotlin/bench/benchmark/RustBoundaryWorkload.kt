package bench.benchmark

import bench.rust.BoundaryCallback
import bench.rust.ProductSummary
import bench.rust.callback
import bench.rust.echo
import bench.rust.noOp

/** [BoundaryWorkload]'s calls into the Rust core through UniFFI, with its inputs likewise built once here. */
class RustBoundaryWorkload(
    private val size: Int,
) {
    // ASCII, so one character is one UTF-8 byte.
    private val text = "x".repeat(size)
    private val bytes = ByteArray(size)
    private val count = size.toUInt()

    fun noOpCalls(): Int {
        repeat(size) { noOp() }
        return size
    }

    fun stringRoundTrip(): String = echo(text)

    fun bytesIn(): Int = bench.rust.bytesIn(bytes).toInt()

    fun records(): List<ProductSummary> = bench.rust.records(count)

    fun callbacks(): Int {
        var calls = 0
        callback(
            size,
            object : BoundaryCallback {
                override fun onCall(index: Int) {
                    calls++
                }
            },
        )
        return calls
    }
}
