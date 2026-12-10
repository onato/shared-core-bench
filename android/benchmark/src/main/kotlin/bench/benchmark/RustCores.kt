package bench.benchmark

import bench.android.core.SqliteStoragePort
import bench.rust.Core
import bench.rust.CoreConfig
import bench.rust.OpenResult
import bench.rust.PortCalls
import bench.rust.RustStoragePort
import bench.rust.openCore
import java.io.File

/** Rust cores on their own SQLite database in [dir]. */
class RustEmbeddedCores(
    dir: File,
) : FreshCores by RustCores(dir, { path, _ -> (openCore(path, rustConfig()) as OpenResult.Opened).core })

/** Rust cores on the app's [SqliteStoragePort] in [dir], making [calls] to it. */
class RustPortCores(
    dir: File,
    calls: PortCalls,
) : FreshCores by RustCores(dir, { path, toClose ->
        Core.withPort(rustConfig(), RustStoragePort(SqliteStoragePort.open(path).also(toClose::add)), calls)
    })

/** Cores [open] makes on an emptied [dir], adding to `toClose` what it opens under the core. */
private class RustCores(
    private val dir: File,
    private val open: (path: String, toClose: MutableList<AutoCloseable>) -> Core,
) : FreshCores {
    private val toClose = mutableListOf<AutoCloseable>()

    override fun freshCore(): BenchCore {
        close()
        emptied(dir)
        // The core goes first, so it closes before what it runs on.
        return RustBenchCore(open(File(dir, DB_NAME).path, toClose).also { toClose.add(0, it) })
    }

    override fun close() {
        toClose.forEach(AutoCloseable::close)
        toClose.clear()
    }
}

private const val DB_NAME = "products.db"

private fun rustConfig() = with(bench.core.CoreConfig(DB_NAME)) { CoreConfig(baseUrl, pageSize.toULong()) }

// The whole directory goes, so SQLite's journal files beside the database go with it.
private fun emptied(dir: File) {
    dir.deleteRecursively()
    dir.mkdirs()
}
