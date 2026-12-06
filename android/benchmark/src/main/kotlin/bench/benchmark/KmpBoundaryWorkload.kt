package bench.benchmark

import bench.core.Boundary

/** [BoundaryWorkload]'s calls into the KMP core, with its inputs built once here. */
class KmpBoundaryWorkload(
    private val size: Int,
) : BoundaryWorkload {
    // ASCII, so one character is one UTF-8 byte.
    private val text = "x".repeat(size)
    private val bytes = ByteArray(size)

    override fun noOpCalls(): Int {
        repeat(size) { Boundary.noOp() }
        return size
    }

    override fun stringRoundTrip(): String = Boundary.echo(text)

    override fun bytesIn(): Int = Boundary.bytesIn(bytes)

    override fun records(): Int = Boundary.records(size).size

    override fun callbacks(): Int {
        var calls = 0
        Boundary.callback(size) { calls++ }
        return calls
    }
}
