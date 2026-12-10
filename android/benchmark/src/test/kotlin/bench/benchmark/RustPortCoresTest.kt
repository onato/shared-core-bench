package bench.benchmark

import bench.rust.PortCalls
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.junit.runners.Parameterized
import java.nio.file.Files

// Plain JUnit: the port's bundled SQLite can't load under Robolectric (android/README.md).
@RunWith(Parameterized::class)
class RustPortCoresTest(
    private val calls: PortCalls,
) {
    private val dir = Files.createTempDirectory("rust-port-cores").toFile()

    @Test
    fun ingestOnTheRustCoreThroughThePortStoresEveryProductOfThePage() {
        IngestWorkload(RustPortCores(dir, calls), count = 10, seed = 1).use { workload ->
            assertEquals(10, workload.ingestInto(workload.freshCore()))
        }
    }

    @Test
    fun pagingThroughRowsStoredThroughThePortVisitsEachOnceInIdOrder() {
        CatalogueWorkload(RustPortCores(dir, calls), rows = 50, seed = 1, pageSize = 20).use { workload ->
            assertEquals((1L..50L).toList(), workload.pageThrough(search = ""))
            assertEquals((1L..50L).toList(), workload.pageThrough(search = "Product"))
        }
    }

    companion object {
        @JvmStatic
        @Parameterized.Parameters(name = "{0}")
        fun calls() = PortCalls.entries
    }
}
