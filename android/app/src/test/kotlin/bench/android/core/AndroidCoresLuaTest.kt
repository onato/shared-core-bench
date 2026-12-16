package bench.android.core

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import bench.android.BenchApp
import bench.android.CoreChoice
import bench.android.CoreKind
import bench.android.CoreSession
import bench.android.DrainMainLooper
import bench.android.Settings
import bench.android.Storage
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.RuleChain
import org.junit.runner.RunWith
import org.junit.runners.model.FrameworkMethod
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.internal.bytecode.InstrumentationConfiguration
import java.time.LocalTime

/**
 * The JVM loads a native library for one class loader only, so `LuaBridge` stays in the one the plain JUnit tests use.
 * Its result types don't match the sandbox's, so a test here can open a core but not call it.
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
class AndroidCoresLuaTest {
    val compose = createAndroidComposeRule<ComponentActivity>()

    @get:Rule
    val rules: RuleChain = RuleChain.outerRule(DrainMainLooper()).around(compose)

    private val app = RuntimeEnvironment.getApplication()
    private val embedded = CoreChoice(CoreKind.Lua, Storage.Embedded)

    @Test
    fun theAppsCoresOpenALuaCoreFromTheFilesInItsAssets() {
        val core = AndroidCores.create(app).open(embedded, empty = false).core()

        assertEquals(LuaSharedCore::class, core::class)
    }

    @Test
    fun aLuaCoreThatCannotOpenItsDatabaseSaysSoOnTheListScreen() {
        app.getDatabasePath("lua-products.db").mkdirs()
        val session = CoreSession(Settings(app), AndroidCores.create(app), launch = embedded)

        compose.setContent { BenchApp(session, { error("unexpected fetch of ${it.url}") }, { LocalTime.NOON }) }

        compose.onNodeWithText("Couldn't open Lua embedded").assertIsDisplayed()
    }
}
