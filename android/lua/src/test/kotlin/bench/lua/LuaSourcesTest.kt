package bench.lua

import android.content.ContextWrapper
import android.content.res.AssetManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test
import org.junit.runner.RunWith
import org.junit.runners.model.FrameworkMethod
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.internal.bytecode.InstrumentationConfiguration
import java.io.File
import java.io.IOException
import java.nio.file.Files

/**
 * The JVM loads a native library for one class loader only, so [LuaBridge] stays in the one `LuaCoreTest` uses
 * rather than in Robolectric's.
 */
class LuaBridgeOutsideTheSandbox(
    testClass: Class<*>,
) : RobolectricTestRunner(testClass) {
    override fun createClassLoaderConfig(method: FrameworkMethod): InstrumentationConfiguration =
        InstrumentationConfiguration
            .Builder(super.createClassLoaderConfig(method))
            .doNotAcquireClass("bench.lua.LuaBridge")
            .build()
}

@RunWith(LuaBridgeOutsideTheSandbox::class)
class LuaSourcesTest {
    private val context = RuntimeEnvironment.getApplication()

    @Test
    fun everyFileOfTheCoreIsCopiedOutOfTheAssetsAndACoreOpensFromTheCopy() {
        val copy = LuaSources(context).directory()

        assertEquals(contents(coreDir), contents(copy))
        val dbPath = Files.createTempDirectory("lua-sources").resolve("products.db").toString()
        LuaCore.open(copy, dbPath)!!.close()
    }

    @Test
    fun aSecondStartReusesTheCopy() {
        val copied = LuaSources(context).directory().resolve("shared_core/init.lua")
        copied.writeText("the first start's copy")

        LuaSources(context).directory()

        assertEquals("the first start's copy", copied.readText())
    }

    @Test
    fun aCopyCutShortIsMadeAgain() {
        val dyingPartway =
            object : ContextWrapper(context) {
                private var reads = 0

                override fun getAssets(): AssetManager =
                    if (reads++ < 3) super.getAssets() else throw IOException("killed")
            }
        assertThrows(IOException::class.java) { LuaSources(dyingPartway).directory() }

        assertEquals(contents(coreDir), contents(LuaSources(context).directory()))
    }

    private fun contents(directory: File): Map<String, String> =
        directory.walk().filter { it.isFile }.associate { it.relativeTo(directory).path to it.readText() }
}
