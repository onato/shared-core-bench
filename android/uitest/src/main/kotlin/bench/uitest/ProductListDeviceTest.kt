package bench.uitest

import android.content.Intent
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.util.regex.Pattern

@RunWith(AndroidJUnit4::class)
class ProductListDeviceTest {
    private val device = UiDevice.getInstance(InstrumentationRegistry.getInstrumentation())
    private val core = InstrumentationRegistry.getArguments().getString("core", "kmp")

    @Before
    fun launchInFixtureMode() {
        device.executeShellCommand("pm clear $APP")
        // Named outright: since Android 11 the test package can't look the app up without a <queries> entry.
        val intent =
            Intent()
                .setClassName(APP, "$APP.MainActivity")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
                .putExtra("fixtureRecords", RECORDS)
                .putExtra("fixtureSeed", SEED)
                .putExtra("core", core)
        InstrumentationRegistry.getInstrumentation().context.startActivity(intent)
    }

    @Test
    fun theFirstPageOfFixtureProductsShows() {
        assertNotNull(firstTitle())
    }

    @Test
    fun theAppRunsOnTheCoreTheArgumentNames() {
        firstTitle()

        device.findObject(By.text("Settings")).click()

        assertNotNull(device.wait(Until.findObject(By.text("Core: ${CORE_LABELS.getValue(core)}")), TIMEOUT_MS))
    }

    @Test
    fun scrollingToTheEndLoadsEveryPage() {
        firstTitle()
        assertTrue("product $RECORDS never showed", scrollUntilShown(LAST_TITLE))
    }

    @Test
    fun pullingToRefreshKeepsTheListAndReloadsIt() {
        val first = firstTitle()
        val beforeThePull = device.wait(Until.findObject(By.textStartsWith("Updated ")), TIMEOUT_MS).text

        swipe(fromY = device.displayHeight / 3, toY = device.displayHeight)

        val reloaded = By.text(Pattern.compile("(?!${Pattern.quote(beforeThePull)}$)Updated .*"))
        assertTrue("still $beforeThePull", device.wait(Until.hasObject(reloaded), TIMEOUT_MS))
        assertTrue("the list emptied on refresh", device.hasObject(By.text(first)))
    }

    private fun firstTitle(): String = device.wait(Until.findObject(By.text(PRODUCT_TITLE)), TIMEOUT_MS).text

    private fun scrollUntilShown(title: String): Boolean =
        (1..MAX_SWIPES).any {
            device.waitForIdle()
            device.hasObject(By.text(title)).also { shown ->
                if (!shown) swipe(fromY = device.displayHeight * 3 / 4, toY = device.displayHeight / 4)
            }
        }

    private fun swipe(
        fromY: Int,
        toY: Int,
    ) = device.swipe(device.displayWidth / 2, fromY, device.displayWidth / 2, toY, STEPS)

    private companion object {
        const val APP = "bench.android"
        const val RECORDS = 100
        const val SEED = 7L

        // Product 100's title for seed 7. Only the last page (skip 80) gives it, since each page has titles of its own.
        const val LAST_TITLE = "Product 16309089497050970934"
        const val TIMEOUT_MS = 90_000L
        const val STEPS = 20
        const val MAX_SWIPES = 60
        val CORE_LABELS = mapOf("kmp" to "KMP", "rust" to "Rust (UniFFI)", "lua" to "Lua")
        val PRODUCT_TITLE: Pattern = Pattern.compile("Product \\d+")
    }
}
