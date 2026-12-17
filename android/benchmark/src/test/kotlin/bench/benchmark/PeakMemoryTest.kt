package bench.benchmark

import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowBuild

@RunWith(RobolectricTestRunner::class)
class PeakMemoryTest {
    @Test
    fun thePeakIsVmHwmInBytes() {
        val status = "Name:\tbench.benchmark\nVmPeak:\t 15391744 kB\nVmHWM:\t  183296 kB\nVmRSS:\t  170112 kB\n"

        assertEquals(187_695_104L, peakResidentBytes(status))
    }

    @Test
    @Config(sdk = [35])
    fun theReportNamesTheDeviceAndTheWorkloadWithItsPeak() {
        ShadowBuild.setBrand("google")
        ShadowBuild.setModel("Pixel 9")
        ShadowBuild.setFingerprint("google/tokay/tokay:15/AP4A/1:user/release-keys")

        assertEquals(
            """{"context":{"build":{"brand":"google","model":"Pixel 9",""" +
                """"fingerprint":"google\/tokay\/tokay:15\/AP4A\/1:user\/release-keys","version":{"sdk":35}}},""" +
                """"benchmarks":[{"name":"ingest10000Products","peakBytes":187695104}]}""",
            peakMemoryReport("ingest10000Products", 187_695_104L),
        )
    }
}
