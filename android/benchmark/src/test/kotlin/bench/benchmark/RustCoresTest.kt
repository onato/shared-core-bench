package bench.benchmark

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test
import java.nio.file.Files

// Plain JUnit: the Rust core loads through the plain JNA jar from the host build.
class RustCoresTest {
    private val dir = Files.createTempDirectory("rust-cores").toFile()

    @Test
    fun ingestOnTheRustCoreStoresEveryProductOfThePage() {
        IngestWorkload(RustEmbeddedCores(dir), count = 10, seed = 1).use { workload ->
            assertEquals(10, workload.ingestInto(workload.freshCore()))
        }
    }

    @Test
    fun pagingThroughRustStoredRowsVisitsEachOnceInIdOrder() {
        CatalogueWorkload(RustEmbeddedCores(dir), rows = 50, seed = 1, pageSize = 20).use { workload ->
            assertEquals((1L..50L).toList(), workload.pageThrough(search = ""))
        }
    }

    @Test
    fun pagingWithASearchEveryTitleMatchesVisitsEachRowOnce() {
        CatalogueWorkload(RustEmbeddedCores(dir), rows = 50, seed = 1, pageSize = 20).use { workload ->
            assertEquals((1L..50L).toList(), workload.pageThrough(search = "Product"))
        }
    }

    @Test
    fun eachFreshRustCoreStartsFromAnEmptyDatabase() {
        IngestWorkload(RustEmbeddedCores(dir), count = 10, seed = 1).use { workload ->
            workload.ingestInto(workload.freshCore())

            assertEquals(
                BenchPage(ids = emptyList(), nextCursor = null),
                workload.freshCore().page(null, size = 1, search = ""),
            )
        }
    }

    @Test
    fun aFreshRustCoreClosesTheCoreBeforeIt() {
        RustEmbeddedCores(dir).use { cores ->
            val earlier = cores.freshCore()
            cores.freshCore()

            assertThrows(IllegalStateException::class.java) { earlier.page(null, size = 1, search = "") }
        }
    }
}
