package bench.benchmark

import bench.core.PortCalls
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.junit.runners.Parameterized
import java.io.File
import java.nio.file.Files

// Plain JUnit: the JVM loads the bridge's host library for one class loader only.
@RunWith(Parameterized::class)
class LuaPortCoresTest(
    private val calls: PortCalls,
) {
    private val coreDir = File(System.getProperty("lua.core")!!)
    private val dir = Files.createTempDirectory("lua-port-cores").toFile()

    @Test
    fun ingestOnTheLuaCoreThroughThePortStoresEveryProductOfThePage() {
        IngestWorkload(LuaPortCores(coreDir, dir, calls), count = 10, seed = 1).use { workload ->
            assertEquals(10, workload.ingestInto(workload.freshCore()))
        }
    }

    @Test
    fun pagingThroughRowsStoredThroughThePortVisitsEachOnceInIdOrder() {
        CatalogueWorkload(LuaPortCores(coreDir, dir, calls), rows = 50, seed = 1, pageSize = 20).use { workload ->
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
