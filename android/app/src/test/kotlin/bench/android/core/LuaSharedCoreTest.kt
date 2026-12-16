package bench.android.core

import bench.fixtures.ProductFixtures
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import java.nio.file.Files
import java.sql.DriverManager
import java.util.concurrent.CyclicBarrier
import java.util.concurrent.Executors

class LuaSharedCoreTest {
    private val dbPath = Files.createTempDirectory("lua-shared-core").resolve("products.db").toString()
    private val core = LuaSharedCore.open(luaCoreDir, dbPath)!!

    @Test
    fun aStorageFailureInTheCoreReachesTheAppAsAFailedIngest() {
        executeOnTheDatabase(
            "CREATE TRIGGER fail_insert BEFORE INSERT ON product BEGIN SELECT RAISE(ABORT, 'disk full'); END",
        )

        val result = core.ingest(requestId = 1, status = 200, body = ProductFixtures.page(count = 1, seed = 7))

        assertEquals(IngestResult.Failed(IngestFailure.StorageFailed), result)
    }

    @Test
    fun aStorageFailureInTheCoreReachesTheAppAsAFailedPage() {
        executeOnTheDatabase("DROP TABLE product")

        assertEquals(PageResult.StorageFailed, core.page(cursor = null, size = 20))
    }

    @Test
    fun aStorageFailureInTheCoreReachesTheAppAsAFailedDetail() {
        executeOnTheDatabase("DROP TABLE product")

        assertEquals(DetailResult.StorageFailed, core.detail(1))
    }

    @Test
    fun aStorageFailureInTheCoreReachesTheAppAsFailedStats() {
        executeOnTheDatabase("DROP TABLE product")

        assertEquals(StatsResult.StorageFailed, core.stats())
    }

    @Test
    fun aStorageFailureInTheCoreReachesTheAppAsFailedCategories() {
        executeOnTheDatabase("DROP TABLE product")

        assertEquals(CategoriesResult.StorageFailed, core.categories())
    }

    @Test
    fun threadsPagingWhileAnotherIngestsEachGetWholePages() {
        fun ingestPage(number: Int) =
            core.ingest(
                requestId = number + 1L,
                status = 200,
                body = ProductFixtures.page(count = 20, seed = 7, skip = number * 20, total = 2_000),
            )
        ingestPage(0)
        val firstProducts = (core.page(cursor = null, size = 20) as PageResult.Page).items
        assertEquals((1L..20L).toList(), firstProducts.map { it.id })
        val start = CyclicBarrier(9)
        val threads = Executors.newFixedThreadPool(9)

        val ingests =
            threads.submit<List<IngestResult>> {
                start.await()
                (1..49).map(::ingestPage)
            }
        val pages =
            List(8) {
                threads.submit<List<PageResult>> {
                    start.await()
                    List(100) { core.page(cursor = null, size = 20) }
                }
            }

        assertEquals(List(49) { IngestResult.Ingested(accepted = 20, rejected = 0) }, ingests.get())
        assertEquals(setOf(firstProducts), pages.flatMap { it.get() }.map { (it as PageResult.Page).items }.toSet())
        threads.shutdown()
    }

    private fun executeOnTheDatabase(sql: String) =
        DriverManager.getConnection("jdbc:sqlite:$dbPath").use { it.createStatement().execute(sql) }
}
