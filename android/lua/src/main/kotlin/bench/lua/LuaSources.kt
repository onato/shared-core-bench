package bench.lua

import android.content.Context
import java.io.File

private const val CORE = "shared_core"

/** The core's Lua files, copied out of the app's assets: Lua reads them from a directory. */
class LuaSources(
    private val context: Context,
) {
    /** The directory `LuaCore.open` takes. Android empties its parent when the app is upgraded. */
    fun directory(): File {
        val copy = context.codeCacheDir.resolve("core-lua")
        if (!copy.exists()) {
            // Renamed once whole, so a process killed partway leaves no copy that a later start would take.
            val partial = context.codeCacheDir.resolve("core-lua.partial")
            copyCore(partial)
            partial.renameTo(copy)
        }
        return copy
    }

    private fun copyCore(directory: File) {
        directory.resolve(CORE).mkdirs()
        context.assets.list(CORE)!!.forEach { name ->
            context.assets.open("$CORE/$name").use { asset ->
                directory.resolve("$CORE/$name").outputStream().use(asset::copyTo)
            }
        }
    }
}
