package bench.android.core

import bench.fixtures.ProductFixtures
import bench.rust.CoreConfig
import bench.rust.OpenResult
import bench.rust.openCore
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import java.io.File
import java.nio.file.Files
import java.sql.DriverManager

class RustSharedCoreTest {
    private val dbPath = File(Files.createTempDirectory("rust-shared-core").toFile(), "products.db").path

    private fun openRustCore(): RustSharedCore {
        val opened = openCore(dbPath, CoreConfig(baseUrl = "https://dummyjson.com/products", pageSize = 20uL))
        return RustSharedCore((opened as OpenResult.Opened).core)
    }

    @Test
    fun aNewCoreAsksForTheFirstPage() {
        val core = openRustCore()

        assertEquals(FetchRequest(1, "https://dummyjson.com/products?limit=20&skip=0"), core.nextFetch())
    }

    @Test
    fun ingestingAPageStoresItsProducts() {
        val core = openRustCore()

        val result = core.ingest(requestId = 1, status = 200, body = ProductFixtures.page(count = 3, seed = 7))

        assertEquals(IngestResult.Ingested(accepted = 3, rejected = 0), result)
        assertEquals(StatsResult.Stats(CoreStats(productCount = 3, deletedCount = 0)), core.stats())
    }

    @Test
    fun aServerErrorReachesTheAppAsItsStatus() {
        val core = openRustCore()

        assertEquals(IngestResult.HttpStatus(500), core.ingest(requestId = 1, status = 500, body = ByteArray(0)))
    }

    @Test
    fun anIngestForARequestTheCoreNeverMadeFails() {
        val core = openRustCore()

        val result = core.ingest(requestId = 99, status = 200, body = ProductFixtures.page(count = 1, seed = 7))

        assertEquals(IngestResult.Failed(IngestFailure.UnknownRequest), result)
    }

    @Test
    fun aBodyThatIsNotJsonFails() {
        val core = openRustCore()

        val result = core.ingest(requestId = 1, status = 200, body = "not json".encodeToByteArray())

        assertEquals(IngestResult.Failed(IngestFailure.InvalidJson), result)
    }

    @Test
    fun jsonThatIsNotAProductPageFails() {
        val core = openRustCore()

        val result = core.ingest(requestId = 1, status = 200, body = """{"users": []}""".encodeToByteArray())

        assertEquals(IngestResult.Failed(IngestFailure.NotAProductPage), result)
    }

    @Test
    fun refreshingStartsTheWalkAgainUnderANewRequest() {
        val core = openRustCore()
        core.ingest(
            requestId = 1,
            status = 200,
            body = ProductFixtures.page(count = 20, seed = 7, skip = 0, total = 40),
        )

        core.refresh()

        assertEquals(FetchRequest(3, "https://dummyjson.com/products?limit=20&skip=0"), core.nextFetch())
    }

    @Test
    fun aStorageFailureInTheCoreReachesTheAppAsAFailedIngest() {
        val core = openRustCore()
        DriverManager.getConnection("jdbc:sqlite:$dbPath").use { connection ->
            connection.createStatement().execute(
                "CREATE TRIGGER fail_insert BEFORE INSERT ON product BEGIN SELECT RAISE(ABORT, 'disk full'); END",
            )
        }

        val result = core.ingest(requestId = 1, status = 200, body = ProductFixtures.page(count = 1, seed = 7))

        assertEquals(IngestResult.Failed(IngestFailure.StorageFailed), result)
    }

    @Test
    fun aStorageFailureInTheCoreReachesTheAppAsFailedStats() {
        val core = openRustCore()
        DriverManager.getConnection("jdbc:sqlite:$dbPath").use { it.createStatement().execute("DROP TABLE product") }

        assertEquals(StatsResult.StorageFailed, core.stats())
    }

    @Test
    fun aStorageFailureInTheCoreReachesTheAppAsAFailedPage() {
        val core = openRustCore()
        DriverManager.getConnection("jdbc:sqlite:$dbPath").use { it.createStatement().execute("DROP TABLE product") }

        assertEquals(PageResult.StorageFailed, core.page(cursor = null, size = 20))
    }

    @Test
    fun aStorageFailureInTheCoreReachesTheAppAsAFailedDetail() {
        val core = openRustCore()
        DriverManager.getConnection("jdbc:sqlite:$dbPath").use { it.createStatement().execute("DROP TABLE product") }

        assertEquals(DetailResult.StorageFailed, core.detail(1))
    }

    @Test
    fun aStorageFailureInTheCoreReachesTheAppAsFailedCategories() {
        val core = openRustCore()
        DriverManager.getConnection("jdbc:sqlite:$dbPath").use { it.createStatement().execute("DROP TABLE product") }

        assertEquals(CategoriesResult.StorageFailed, core.categories())
    }
}
