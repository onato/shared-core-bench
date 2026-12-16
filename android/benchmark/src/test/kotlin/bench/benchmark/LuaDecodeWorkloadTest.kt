package bench.benchmark

import bench.core.IngestResult
import bench.lua.LuaWorkloads
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

// Plain JUnit: the JVM loads the bridge's host library for one class loader only.
class LuaDecodeWorkloadTest {
    private val state =
        LuaWorkloads.open(
            coreDir = File(System.getProperty("lua.core")!!),
            dkjsonDir = File(System.getProperty("lua.dkjson")!!),
        )

    @After
    fun closeState() = LuaWorkloads.close(state)

    @Test
    fun everyGeneratedProductDecodesWithCjson() {
        val workload = DecodeWorkload(count = 10, seed = 1) { LuaWorkloads.decode(state, it) }

        assertEquals(IngestResult.Decoded(accepted = 10, rejected = 0), workload.decode())
    }

    @Test
    fun everyGeneratedProductDecodesWithDkjson() {
        val workload = DecodeWorkload(count = 10, seed = 1) { LuaWorkloads.decodeDkjson(state, it) }

        assertEquals(IngestResult.Decoded(accepted = 10, rejected = 0), workload.decode())
    }

    @Test
    fun aBodyThatIsNotJsonHasNoCounts() {
        assertEquals(null, LuaWorkloads.decode(state, "not json".encodeToByteArray()))
    }
}
