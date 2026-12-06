package bench.android

import bench.android.core.CoreStats
import bench.android.core.FakeSharedCore
import bench.android.core.KmpSharedCore
import bench.android.core.StatsResult
import bench.fixtures.ProductFixtures
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import java.time.LocalTime

// The core the app creates pages remotely 20 products at a time.
@RunWith(RobolectricTestRunner::class)
class FixtureModeTest {
    private val core = KmpSharedCore.create(RuntimeEnvironment.getApplication(), dbPath = "products.db")

    @Test
    fun theFirstFetchReturnsTheGeneratorsFirstPageForTheSeed() {
        val fetcher = OkHttpFetcher(fixtureClient(records = 20, seed = 7))

        val response = fetcher.fetch(checkNotNull(core.nextFetch())) as FetchResult.Response

        assertEquals(200, response.status)
        assertEquals(ProductFixtures.page(count = 20, seed = 7).decodeToString(), response.body.decodeToString())
    }

    @Test
    fun pagingStopsAtTheFixtureRecordCount() {
        val fetcher = OkHttpFetcher(fixtureClient(records = 50, seed = 7))

        val statsAfterEachPage =
            generateSequence { core.nextFetch() }
                .map { request ->
                    val response = fetcher.fetch(request) as FetchResult.Response
                    core.ingest(request.requestId, response.status, response.body)
                    core.stats()
                }.toList()

        assertEquals(
            listOf(20L, 40L, 50L).map { StatsResult.Stats(CoreStats(productCount = it, deletedCount = 0)) },
            statsAfterEachPage,
        )
    }

    @Test
    fun theFixtureClockReadsASecondLaterEachTime() {
        val now = fixtureClock(start = LocalTime.of(10, 0, 0))

        val reads = List(3) { now() }

        assertEquals(listOf(LocalTime.of(10, 0, 0), LocalTime.of(10, 0, 1), LocalTime.of(10, 0, 2)), reads)
    }

    @Test
    fun aRustCoreExtraOpensTheRustCoreWhateverSettingsHold() {
        val settings = Settings(RuntimeEnvironment.getApplication())
        settings.choice = CoreChoice(CoreKind.Kmp, Storage.Chatty)
        val opened = mutableListOf<CoreChoice>()

        CoreSession(settings, { choice, _ ->
            FakeSharedCore().also {
                opened += choice
            }
        }, launchChoice("rust", settings.choice))

        assertEquals(listOf(CoreChoice(CoreKind.Rust, Storage.Chatty)), opened)
    }

    @Test
    fun anUnknownCoreExtraKeepsTheStoredChoice() {
        val stored = CoreChoice(CoreKind.Rust, Storage.Batched)

        assertEquals(stored, launchChoice("lua", stored))
    }
}
