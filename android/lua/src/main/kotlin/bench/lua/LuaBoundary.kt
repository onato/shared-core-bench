package bench.lua

import java.io.File

/**
 * The probes of `shared_core.boundary`, for the boundary benchmarks and nothing else: each external function is one
 * JNI crossing. Its native side is `core-lua/bridge/jni/boundary.c`. A state is the address of a `lua_State` that holds
 * the probes at stack index 1.
 */
object LuaBoundary {
    /** A state with the probes of the core whose Lua files are in [coreDir]. */
    fun open(coreDir: File): Long = LuaBridge.open(coreDir.path, ":memory:").also(::loadProbes)

    /** Puts the probes where [LuaBridge.open] left the core. */
    private external fun loadProbes(state: Long)

    external fun noOp(state: Long)

    /** [text] is UTF-8. */
    external fun echo(
        state: Long,
        text: ByteArray,
    ): String

    external fun bytesIn(
        state: Long,
        bytes: ByteArray,
    ): Int

    external fun records(
        state: Long,
        count: Int,
    ): List<ProductSummary>

    /** Lua calls [onCall] with each index from 0 to [times] - 1. */
    external fun callback(
        state: Long,
        times: Int,
        onCall: BoundaryCallback,
    )

    fun close(state: Long) = LuaBridge.close(state)
}

/** An interface of its own, so the index crosses as a primitive: a Kotlin function type would box it. */
fun interface BoundaryCallback {
    fun onCall(index: Int)
}
