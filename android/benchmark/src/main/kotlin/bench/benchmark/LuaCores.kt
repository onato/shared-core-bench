package bench.benchmark

import bench.android.core.SqliteStoragePort
import bench.core.PortCalls
import bench.lua.LuaCore
import java.io.File

/** Lua cores, their Lua files in `coreDir`, on their own SQLite database in `dir`. */
class LuaEmbeddedCores(
    coreDir: File,
    dir: File,
) : FreshCores by LuaCores(dir, { path, _ -> LuaCore.open(coreDir, path)!! })

/** Lua cores, their Lua files in `coreDir`, on the app's [SqliteStoragePort] in `dir`, making `calls` to it. */
class LuaPortCores(
    coreDir: File,
    dir: File,
    calls: PortCalls,
) : FreshCores by LuaCores(dir, { path, toClose ->
        LuaCore.openOnPort(coreDir, SqliteStoragePort.open(path).also(toClose::add), calls)
    })

/** Cores [open] makes on an emptied [dir], adding to `toClose` what it opens under the core. */
private class LuaCores(
    private val dir: File,
    private val open: (path: String, toClose: MutableList<AutoCloseable>) -> LuaCore,
) : FreshCores {
    private val toClose = mutableListOf<AutoCloseable>()

    override fun freshCore(): BenchCore {
        close()
        // The whole directory goes, so SQLite's journal files beside the database go with it.
        dir.deleteRecursively()
        dir.mkdirs()
        // The core goes first, so it closes before what it runs on.
        return LuaBenchCore(open(File(dir, DB_NAME).path, toClose).also { toClose.add(0, it) })
    }

    override fun close() {
        toClose.forEach(AutoCloseable::close)
        toClose.clear()
    }
}

private const val DB_NAME = "products.db"
