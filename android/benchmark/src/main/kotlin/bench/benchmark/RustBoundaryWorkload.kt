package bench.benchmark

import bench.rust.BoundaryCallback
import bench.rust.callback
import bench.rust.echo
import bench.rust.noOp

/** [BoundaryWorkload]'s calls into the Rust core through UniFFI, with its inputs built once here. */
class RustBoundaryWorkload(
    private val size: Int,
) : BoundaryWorkload {
    // ASCII, so one character is one UTF-8 byte.
    private val text = "x".repeat(size)
    private val bytes = ByteArray(size)
    private val count = size.toUInt()

    override fun noOpCalls(): Int {
        repeat(size) { noOp() }
        return size
    }

    override fun stringRoundTrip(): String = echo(text)

    override fun bytesIn(): Int = bench.rust.bytesIn(bytes).toInt()

    override fun records(): Int = bench.rust.records(count).size

    override fun callbacks(): Int {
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
