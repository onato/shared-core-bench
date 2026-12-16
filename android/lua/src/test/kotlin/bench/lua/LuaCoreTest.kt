package bench.lua

import bench.fixtures.ProductFixtures
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

internal val coreDir = File(checkNotNull(System.getProperty("lua.core")) { "lua.core is not set" })

class LuaCoreTest {
    private val dbPath = Files.createTempDirectory("lua-core").resolve("products.db").toFile()

    @Test
    fun aCoreOpensItsDatabaseAndCloses() {
        LuaCore.open(coreDir, dbPath.path)!!.close()

        assertTrue("no database at $dbPath", dbPath.exists())
    }

    @Test
    fun aDatabaseThatCannotBeOpenedIsNull() {
        assertNull(LuaCore.open(coreDir, dbPath.resolve("no-such-directory/products.db").path))
    }

    @Test
    fun aDirectoryWithoutTheCoreThrowsWithLuasMessage() {
        val emptyDir = Files.createTempDirectory("no-core").toFile()

        val error = assertThrows(IllegalStateException::class.java) { LuaCore.open(emptyDir, dbPath.path) }

        assertEquals("module 'shared_core' not found:", error.message!!.lines().first())
    }

    @Test
    fun aNewCoreAsksForTheFirstPage() =
        withCore { core ->
            assertEquals(FetchRequest(1, "https://dummyjson.com/products?limit=20&skip=0"), core.nextFetch())
        }

    @Test
    fun ingestingAPageCountsItsProductsAndStoresTheValidOnes() =
        withCore { core ->
            val page = ProductFixtures.page(count = 3, seed = 7).decodeToString()
            val pageWithAnInvalidProduct = page.replaceFirst("\"stock\":5", "\"stock\":null").encodeToByteArray()

            val result = core.ingest(requestId = 1, status = 200, body = pageWithAnInvalidProduct)

            assertEquals(IngestResult.Ingested(accepted = 2, rejected = 1), result)
            assertEquals(StatsResult.Stats(productCount = 2, deletedCount = 0), core.stats())
        }

    @Test
    fun eachIngestErrorIsItsOwnResult() =
        withCore { core ->
            assertEquals(IngestResult.HttpStatus(503), core.ingest(1, 503, ByteArray(0)))
            assertEquals(IngestResult.UnknownRequest, core.ingest(99, 200, ByteArray(0)))
            assertEquals(IngestResult.InvalidJson, core.ingest(1, 200, "not json".encodeToByteArray()))
            assertEquals(IngestResult.NotAProductPage, core.ingest(1, 200, """{"users": []}""".encodeToByteArray()))
            breakDatabase()
            assertEquals(IngestResult.StorageFailed, core.ingest(1, 200, ProductFixtures.page(count = 1, seed = 7)))
        }

    @Test
    fun onceTheLastPageIsIngestedTheCoreAsksForNothing() =
        withCore { core ->
            core.ingest(requestId = 1, status = 200, body = ProductFixtures.page(count = 3, seed = 7))

            assertNull(core.nextFetch())
        }

    @Test
    fun afterARefreshTheCoreAsksForTheFirstPageAgainUnderANewId() =
        withCore { core ->
            core.ingest(1, 200, ProductFixtures.page(count = 20, seed = 7, skip = 0, total = 40))

            core.refresh()

            assertEquals(FetchRequest(3, "https://dummyjson.com/products?limit=20&skip=0"), core.nextFetch())
        }

    @Test
    fun statsOfABrokenDatabaseAreAStorageFailure() =
        withCore { core ->
            breakDatabase()

            assertEquals(StatsResult.StorageFailed, core.stats())
        }

    private fun withCore(calls: (LuaCore) -> Unit) = LuaCore.open(coreDir, dbPath.path)!!.use(calls)

    /** Overwrites the open database behind the core's back, as a corrupted disk would. */
    private fun breakDatabase() = dbPath.writeText("not a database".repeat(1000))
}
