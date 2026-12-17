package bench.benchmark

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import bench.fixtures.ProductFixtures
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

const val PEAK_MEMORY_PRODUCTS = 10_000

/** The page [PeakMemoryBenchmark] ingests, so the process whose peak it reads never generates it. */
fun ingestPage(): File =
    File(
        InstrumentationRegistry.getInstrumentation().targetContext.filesDir,
        "ingest${PEAK_MEMORY_PRODUCTS}Products.json",
    )

/** Runs in the instrumentation run before [PeakMemoryBenchmark]'s, which `make bench` leaves installed. */
@RunWith(AndroidJUnit4::class)
class IngestPageFile {
    @Test
    fun writesThePagePeakMemoryIngests() =
        ingestPage().writeBytes(ProductFixtures.page(PEAK_MEMORY_PRODUCTS, seed = 17))
}
