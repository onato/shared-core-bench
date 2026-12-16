package bench.lua

import java.io.File

/** The Lua core on a state of its own, which is no more thread-safe than the core. */
class LuaCore private constructor(
    private val state: Long,
) : AutoCloseable {
    override fun close() = LuaBridge.close(state)

    companion object {
        /** Opens the core whose Lua files are in [coreDir] on the database at [dbPath]; null when it can't. */
        fun open(
            coreDir: File,
            dbPath: String,
        ): LuaCore? = LuaBridge.open(coreDir.path, dbPath).takeIf { it != 0L }?.let(::LuaCore)
    }
}
