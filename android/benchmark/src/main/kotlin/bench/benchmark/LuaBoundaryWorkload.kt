package bench.benchmark

import bench.lua.LuaBoundary
import java.io.File

/**
 * [BoundaryWorkload]'s calls into the Lua core whose files are in `coreDir`, with its inputs and its Lua state built
 * once here.
 */
class LuaBoundaryWorkload(
    private val size: Int,
    coreDir: File,
) : BoundaryWorkload,
    AutoCloseable {
    // ASCII, so one character is one UTF-8 byte.
    private val text = "x".repeat(size)
    private val bytes = ByteArray(size)
    private val state = LuaBoundary.open(coreDir)

    override fun noOpCalls(): Int {
        repeat(size) { LuaBoundary.noOp(state) }
        return size
    }

    /** Encodes the text each time, as `LuaCore.page` does its filters. */
    override fun stringRoundTrip(): String = LuaBoundary.echo(state, text.encodeToByteArray())

    override fun bytesIn(): Int = LuaBoundary.bytesIn(state, bytes)

    override fun records(): Int = LuaBoundary.records(state, size).size

    override fun callbacks(): Int {
        var calls = 0
        LuaBoundary.callback(state, size) { calls++ }
        return calls
    }

    override fun close() = LuaBoundary.close(state)
}
