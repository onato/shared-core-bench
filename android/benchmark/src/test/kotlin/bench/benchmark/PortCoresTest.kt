package bench.benchmark

import bench.core.PortCalls
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.File
import java.nio.file.Files

// Plain JUnit: the port's bundled SQLite can't load under Robolectric (android/README.md).
class PortCoresTest {
    private val path = File(Files.createTempDirectory("port-cores").toFile(), "products.db").path

    @Test
    fun ingestOnTheBatchedPortAcceptsEveryGeneratedProduct() {
        IngestWorkload(PortCores(path, PortCalls.BATCHED), count = 3, seed = 1).use { workload ->
            assertEquals(3, workload.ingestInto(workload.freshCore()))
        }
    }

    @Test
    fun ingestOnTheChattyPortAcceptsEveryGeneratedProduct() {
        IngestWorkload(PortCores(path, PortCalls.CHATTY), count = 3, seed = 1).use { workload ->
            assertEquals(3, workload.ingestInto(workload.freshCore()))
        }
    }

    @Test
    fun eachFreshCoreOnThePortStartsFromAnEmptyDatabase() {
        IngestWorkload(PortCores(path, PortCalls.BATCHED), count = 3, seed = 1).use { workload ->
            workload.ingestInto(workload.freshCore())

            assertEquals(
                BenchPage(ids = emptyList(), nextCursor = null),
                workload.freshCore().page(null, size = 1, search = ""),
            )
        }
    }

    @Test
    fun aFreshCoreOnThePortClosesThePortOfTheCoreBeforeIt() {
        PortCores(path, PortCalls.BATCHED).use { cores ->
            val earlier = cores.freshCore()
            cores.freshCore()

            assertThrows(ClassCastException::class.java) { earlier.page(null, size = 1, search = "") }
        }
    }
}
