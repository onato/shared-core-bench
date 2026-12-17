package bench.benchmark

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * SPEC.md's peak memory during benchmark 7: the process's peak resident memory, read once the ingest ends. `make bench`
 * runs it in an instrumentation run of its own, so the process holds no other benchmark's heap, and the page comes
 * from [IngestPageFile] so generating it isn't counted.
 */
@RunWith(AndroidJUnit4::class)
class PeakMemoryBenchmark {
    @Test
    fun ingest10000Products() =
        benchCores().use { cores ->
            val core = cores.freshCore()
            assertEquals(PEAK_MEMORY_PRODUCTS, core.ingest(ingestPage().readBytes()))
            val peak = peakResidentBytes(File("/proc/self/status").readText())
            report().writeText(peakMemoryReport("ingest${PEAK_MEMORY_PRODUCTS}Products", peak))
        }

    /** Where the Android Gradle plugin collects files from, into `connected_android_test_additional_output`. */
    private fun report(): File {
        val directory = File(InstrumentationRegistry.getArguments().getString("additionalTestOutputDir")!!)
        return File(directory, "bench.benchmark.PeakMemoryBenchmark-memoryData.json")
    }
}
