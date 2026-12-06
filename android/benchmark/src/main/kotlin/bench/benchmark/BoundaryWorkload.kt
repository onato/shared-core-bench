package bench.benchmark

/**
 * Benchmarks 1–5 at one size: the call count, string length in bytes, byte count or record count. Inputs are
 * built once by the implementation, so a measured call does nothing but cross into the core.
 */
interface BoundaryWorkload {
    fun noOpCalls(): Int

    fun stringRoundTrip(): String

    fun bytesIn(): Int

    /** How many records the core returned; each core types its records differently. */
    fun records(): Int

    fun callbacks(): Int
}
