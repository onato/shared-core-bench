package bench.rust

import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class RustCoreTest {
    @get:Rule
    val folder = TemporaryFolder()

    @Test
    fun aNewCoreOnAnEmptyDatabaseCountsNoProducts() {
        val path = folder.root.resolve("bench.db").path
        val opened = openCore(path, CoreConfig(baseUrl = "http://localhost", pageSize = 20uL)) as OpenResult.Opened

        val stats = opened.core.use { it.stats() }

        assertEquals(StatsResult.Stats(productCount = 0uL, deletedCount = 0uL), stats)
    }
}
