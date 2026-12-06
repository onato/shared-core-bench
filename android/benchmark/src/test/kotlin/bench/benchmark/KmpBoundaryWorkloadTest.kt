package bench.benchmark

import org.junit.Assert.assertEquals
import org.junit.Test

class KmpBoundaryWorkloadTest {
    private val workload = KmpBoundaryWorkload(size = 3)

    @Test
    fun noOpCallsAreMadeSizeTimes() {
        assertEquals(3, workload.noOpCalls())
    }

    @Test
    fun aStringOfSizeBytesComesBackUnchanged() {
        assertEquals("xxx", workload.stringRoundTrip())
    }

    @Test
    fun theCoreReceivesEveryByteSent() {
        assertEquals(3, workload.bytesIn())
    }

    @Test
    fun sizeRecordsComeBack() {
        assertEquals(3, workload.records())
    }

    @Test
    fun theCoreCallsBackSizeTimes() {
        assertEquals(3, workload.callbacks())
    }
}
