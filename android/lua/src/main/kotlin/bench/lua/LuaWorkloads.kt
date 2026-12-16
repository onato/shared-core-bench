package bench.lua

import bench.core.IngestResult.Decoded
import java.io.File

/**
 * `shared_core.workloads`, for the decode benchmark and nothing else. Its native side is
 * `core-lua/bridge/jni/workloads.c`. A state is the address of a `lua_State` that holds the workloads at stack index 1.
 */
object LuaWorkloads {
    /** A state with the workloads of the core in [coreDir], which require the `dkjson.lua` in [dkjsonDir]. */
    fun open(
        coreDir: File,
        dkjsonDir: File,
    ): Long = LuaBridge.open(coreDir.path, ":memory:").also { loadWorkloads(it, dkjsonDir.path) }

    /** Puts the workloads where [LuaBridge.open] left the core. */
    private external fun loadWorkloads(
        state: Long,
        dkjsonDir: String,
    )

    /** Decodes [body] with lua-cjson; null when it isn't a page of products. */
    external fun decode(
        state: Long,
        body: ByteArray,
    ): Decoded?

    /** [decode] with dkjson. */
    external fun decodeDkjson(
        state: Long,
        body: ByteArray,
    ): Decoded?

    fun close(state: Long) = LuaBridge.close(state)
}
