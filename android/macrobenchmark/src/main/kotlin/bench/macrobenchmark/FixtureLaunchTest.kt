package bench.macrobenchmark

import android.os.Bundle
import androidx.test.ext.junit.runners.AndroidJUnit4
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class FixtureLaunchTest {
    @Test
    fun aCoreArgumentBecomesTheLaunchsCoreExtra() {
        val arguments = Bundle().apply { putString("core", "rust") }

        assertEquals("rust", fixtureIntent(RECORDS, arguments).getStringExtra("core"))
    }

    @Test
    fun noCoreArgumentLaunchesWithoutACoreExtra() {
        assertEquals(setOf("fixtureRecords"), fixtureIntent(RECORDS, Bundle()).extras?.keySet())
    }
}
