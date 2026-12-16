package bench.benchmark

import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File
import java.nio.file.Files

// Plain JUnit: the JVM loads the bridge's host library for one class loader only.
class LuaCoresTest {
    private val coreDir = File(System.getProperty("lua.core")!!)
    private val dir = Files.createTempDirectory("lua-cores").toFile()

    @Test
    fun ingestOnTheLuaCoreStoresEveryProductOfThePage() {
        IngestWorkload(LuaEmbeddedCores(coreDir, dir), count = 10, seed = 1).use { workload ->
            assertEquals(10, workload.ingestInto(workload.freshCore()))
        }
    }

    @Test
    fun pagingThroughLuaStoredRowsVisitsEachOnceInIdOrder() {
        CatalogueWorkload(LuaEmbeddedCores(coreDir, dir), rows = 50, seed = 1, pageSize = 20).use { workload ->
            assertEquals((1L..50L).toList(), workload.pageThrough(search = ""))
        }
    }

    @Test
    fun pagingWithASearchVisitsEachMatchOnceAndNothingElse() {
        CatalogueWorkload(LuaEmbeddedCores(coreDir, dir), rows = 50, seed = 1, pageSize = 20).use { workload ->
            assertEquals((1L..50L).toList(), workload.pageThrough(search = "Product"))
            assertEquals(emptyList<Long>(), workload.pageThrough(search = "in no title"))
        }
    }

    @Test
    fun eachFreshLuaCoreStartsFromAnEmptyDatabase() {
        IngestWorkload(LuaEmbeddedCores(coreDir, dir), count = 10, seed = 1).use { workload ->
            workload.ingestInto(workload.freshCore())

            assertEquals(
                BenchPage(ids = emptyList(), nextCursor = null),
                workload.freshCore().page(null, size = 1, search = ""),
            )
        }
    }
}
