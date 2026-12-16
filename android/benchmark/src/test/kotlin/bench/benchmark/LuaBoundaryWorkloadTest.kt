package bench.benchmark

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

// Plain JUnit: the JVM loads the bridge's host library for one class loader only.
class LuaBoundaryWorkloadTest {
    private val workload = LuaBoundaryWorkload(size = 3, coreDir = File(System.getProperty("lua.core")!!))

    @After
    fun closeWorkload() = workload.close()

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
