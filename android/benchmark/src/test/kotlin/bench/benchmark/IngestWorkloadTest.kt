package bench.benchmark

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@RunWith(RobolectricTestRunner::class)
class IngestWorkloadTest {
    private val workload = IngestWorkload(EmbeddedCores(RuntimeEnvironment.getApplication()), count = 3, seed = 1)

    @After
    fun closeWorkload() = workload.close()

    @Test
    fun aFreshDatabaseAcceptsEveryGeneratedProduct() {
        assertEquals(3, workload.ingestInto(workload.freshCore()))
    }

    @Test
    fun eachFreshCoreStartsFromAnEmptyDatabase() {
        workload.ingestInto(workload.freshCore())

        assertEquals(
            BenchPage(ids = emptyList(), nextCursor = null),
            workload.freshCore().page(null, size = 1, search = ""),
        )
    }
}
