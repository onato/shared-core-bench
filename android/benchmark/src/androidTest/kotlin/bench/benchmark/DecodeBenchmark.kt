package bench.benchmark

import androidx.benchmark.junit4.BenchmarkRule
import androidx.benchmark.junit4.measureRepeated
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import bench.core.IngestResult
import bench.lua.LuaSources
import bench.lua.LuaWorkloads
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * SPEC.md benchmark 6; each name carries the number of products decoded. The Lua core's lua-cjson row shares its name
 * with the other cores' rows, and its dkjson row ends in `Dkjson`.
 */
@RunWith(AndroidJUnit4::class)
class DecodeBenchmark {
    @get:Rule
    val benchmark = BenchmarkRule()

    @Test
    fun decode100Products() = measure(100)

    @Test
    fun decode1000Products() = measure(1_000)

    @Test
    fun decode10000Products() = measure(10_000)

    @Test
    fun decode100ProductsDkjson() = measureDkjson(100)

    @Test
    fun decode1000ProductsDkjson() = measureDkjson(1_000)

    @Test
    fun decode10000ProductsDkjson() = measureDkjson(10_000)

    private fun measure(products: Int) =
        when (benchCore()) {
            CoreName.KMP -> measure(products, DecodeWorkload(products, SEED))
            CoreName.RUST -> measure(products, DecodeWorkload(products, SEED, ::rustDecode))
            CoreName.LUA -> measureLua(products, LuaWorkloads::decode)
        }

    private fun measureDkjson(products: Int) {
        assumeTrue("only the Lua core has a second decoder", benchCore() == CoreName.LUA)
        measureLua(products, LuaWorkloads::decodeDkjson)
    }

    private fun measureLua(
        products: Int,
        decode: (Long, ByteArray) -> IngestResult?,
    ) {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val dkjsonDir = context.codeCacheDir.resolve("dkjson").also(File::mkdirs)
        context.assets.open("dkjson.lua").use { asset ->
            dkjsonDir.resolve("dkjson.lua").outputStream().use(asset::copyTo)
        }
        val state = LuaWorkloads.open(LuaSources(context).directory(), dkjsonDir)
        try {
            measure(products, DecodeWorkload(products, SEED) { decode(state, it) })
        } finally {
            LuaWorkloads.close(state)
        }
    }

    /** Checks the workload decodes every product once, then times it. */
    private fun measure(
        products: Int,
        workload: DecodeWorkload,
    ) {
        assertEquals(IngestResult.Decoded(products, rejected = 0), workload.decode())
        benchmark.measureRepeated { workload.decode() }
    }

    private companion object {
        const val SEED = 17L
    }
}
