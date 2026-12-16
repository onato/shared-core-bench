package bench.lua

import bench.android.core.SqliteStoragePort
import bench.core.CoreStats
import bench.core.PortCalls
import bench.core.StorageError
import bench.core.StoragePort
import bench.core.StorageResult
import bench.core.Stored
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test
import java.lang.ref.WeakReference
import java.nio.file.Files
import bench.core.ProductDetail as Row
import bench.core.Query as PortQuery
import bench.core.Sort as PortSort

class LuaStoragePortTest {
    private val sqlite = SqliteStoragePort.open(":memory:")

    @Test
    fun anIngestedPageReachesTheBatchedPortAsOneUpsertWithEveryFieldInsideOneTransaction() {
        val port = RecordingPort(sqlite)

        val result = LuaCore.openOnPort(coreDir, port, PortCalls.BATCHED).use { it.ingest(1, 200, TWO_PRODUCTS) }

        assertEquals(IngestResult.Ingested(accepted = 2, rejected = 0), result)
        assertEquals(listOf(Begin, Upsert(listOf(LIPSTICK, PHONE), generation = 0), End(Stored(Unit))), port.calls)
    }

    @Test
    fun aWriteThePortFailsPartwayIsAStorageFailureThatRollsBackTheTransaction() {
        val port = RecordingPort(FailingOnPhones(sqlite))

        val result = LuaCore.openOnPort(coreDir, port, PortCalls.BATCHED).use { it.ingest(1, 200, TWO_PRODUCTS) }

        assertEquals(IngestResult.StorageFailed, result)
        assertEquals(End(StorageError("disk full 💾")), port.calls.last())
        assertEquals(Stored(CoreStats(productCount = 0, deletedCount = 0)), sqlite.stats())
    }

    @Test
    fun aChattyPageIsOneUpsertPerItemInOneTransactionWhichAFailurePartwayRollsBack() {
        val port = RecordingPort(FailingOnPhones(sqlite))

        val result = LuaCore.openOnPort(coreDir, port, PortCalls.CHATTY).use { it.ingest(1, 200, TWO_PRODUCTS) }

        assertEquals(IngestResult.StorageFailed, result)
        assertEquals(
            listOf(
                Begin,
                UpsertOne(LIPSTICK, generation = 0),
                UpsertOne(PHONE, generation = 0),
                End(StorageError("disk full 💾")),
            ),
            port.calls,
        )
        assertEquals(Stored(CoreStats(productCount = 0, deletedCount = 0)), sqlite.stats())
    }

    @Test
    fun thePageThatEndsAWalkMarksTheMissingDeletedAndFailsWhenThatDoes() {
        val port = RecordingPort(FailingToDelete(sqlite, failing = 1))

        val results =
            LuaCore.openOnPort(coreDir, port, PortCalls.BATCHED).use { core ->
                val first = core.ingest(1, 200, WHOLE_WALK)
                core.refresh()
                listOf(first, core.ingest(core.nextFetch()!!.requestId, 200, WHOLE_WALK))
            }

        assertEquals(listOf(IngestResult.Ingested(accepted = 1, rejected = 0), IngestResult.StorageFailed), results)
        assertEquals(
            listOf(
                Begin,
                Upsert(listOf(PHONE), generation = 0),
                MarkMissingDeleted(generation = 0),
                End(Stored(Unit)),
                Begin,
                Upsert(listOf(PHONE), generation = 1),
                MarkMissingDeleted(generation = 1),
                End(StorageError("disk full 💾")),
            ),
            port.calls,
        )
    }

    @Test
    fun aPortThatThrowsIsAStorageFailureFromInsideTheTransactionOrFromTheTransactionItself() {
        val inside =
            RecordingPort(
                object : StoragePort by sqlite {
                    override fun upsert(
                        items: List<Row>,
                        generation: Long,
                    ): StorageResult<Unit> = error("disk gone 💾")
                },
            )
        val itself =
            object : StoragePort by sqlite {
                override fun transaction(block: () -> StorageResult<Unit>): StorageResult<Unit> = error("disk gone 💾")
            }

        val results =
            listOf(inside, itself).map { port ->
                LuaCore.openOnPort(coreDir, port, PortCalls.BATCHED).use { it.ingest(1, 200, TWO_PRODUCTS) }
            }

        assertEquals(listOf(IngestResult.StorageFailed, IngestResult.StorageFailed), results)
        assertEquals(End(StorageError("java.lang.IllegalStateException: disk gone 💾")), inside.calls.last())
    }

    @Test
    fun aStoredPageReadsBackThroughThePortWithEveryField() {
        LuaCore.openOnPort(coreDir, sqlite, PortCalls.BATCHED).use { core ->
            core.ingest(1, 200, TWO_PRODUCTS)

            val lipstick = ProductSummary(1, "Rosé 💄", 10.0, 9.25, 4.5, "https://cdn/1.png")
            assertEquals(PageResult.Page(listOf(lipstick), nextCursor = 1), core.page(cursor = null, size = 1))
            assertEquals(
                listOf(
                    DetailResult.Found(
                        ProductDetail(
                            1,
                            "Rosé 💄",
                            "A lipstick",
                            "beauty",
                            "Essence",
                            10.0,
                            7.5,
                            9.25,
                            4.5,
                            RatingBucket.Excellent,
                            5,
                            StockStatus.LowStock,
                            "https://cdn/1.png",
                            listOf("lips", "💋"),
                        ),
                    ),
                    DetailResult.Found(
                        ProductDetail(
                            2,
                            "Phone",
                            "A phone",
                            "phones",
                            null,
                            99.99,
                            0.0,
                            99.99,
                            3.0,
                            RatingBucket.Fair,
                            0,
                            StockStatus.OutOfStock,
                            "https://cdn/2.png",
                            emptyList(),
                        ),
                    ),
                    null,
                ),
                listOf(core.detail(1), core.detail(2), core.detail(3)),
            )
            assertEquals(CategoriesResult.Categories(listOf("beauty", "phones")), core.categories())
            assertEquals(StatsResult.Stats(productCount = 2, deletedCount = 0), core.stats())
        }
    }

    @Test
    fun aReadThePortFailsIsAStorageFailureFromPageDetailCategoriesAndStats() {
        val port = FailingReads(sqlite)
        val filters = Filters(text = "rosé 💄", category = "beauty", minPrice = 1.5, maxPrice = 20.0)

        val results =
            LuaCore.openOnPort(coreDir, port, PortCalls.BATCHED).use { core ->
                listOf(
                    core.page(cursor = null, size = 20),
                    core.page(cursor = 7, size = 2, filters, Sort.PriceDesc),
                    core.detail(1),
                    core.categories(),
                    core.stats(),
                )
            }

        assertEquals(
            listOf(
                PageResult.StorageFailed,
                PageResult.StorageFailed,
                DetailResult.StorageFailed,
                CategoriesResult.StorageFailed,
                StatsResult.StorageFailed,
            ),
            results,
        )
        // Each page asks for one row more than its size, to tell whether more follow.
        assertEquals(
            listOf(
                Read("query", PortQuery(), null, 21),
                Read("query", PortQuery("rosé 💄", "beauty", 1.5, 20.0, PortSort.PriceDesc), 7L, 3),
                Read("get", 1L),
                Read("categories"),
                Read("stats"),
            ),
            port.reads,
        )
    }

    @Test
    fun aReadThatThrowsIsAStorageFailure() {
        var asked = 0
        val port =
            object : StoragePort by sqlite {
                override fun stats(): StorageResult<CoreStats> {
                    asked += 1
                    error("disk gone 💾")
                }
            }

        val result = LuaCore.openOnPort(coreDir, port, PortCalls.BATCHED).use { it.stats() }

        assertEquals(StatsResult.StorageFailed to 1, result to asked)
    }

    @Test
    fun aDirectoryWithoutTheCoreThrowsWithLuasMessage() {
        val emptyDir = Files.createTempDirectory("no-core").toFile()

        val error =
            assertThrows(IllegalStateException::class.java) {
                LuaCore.openOnPort(emptyDir, sqlite, PortCalls.BATCHED)
            }

        assertEquals("module 'shared_core' not found:", error.message!!.lines().first())
    }

    @Test
    fun aClosedCoreLetsGoOfItsPort() {
        val port = coreClosedOnAPort()

        // A collection or two is enough; a port still held outlives them all.
        repeat(10) { if (port.get() != null) System.gc() }

        assertNull(port.get())
    }

    /** Apart from the test, whose own frame would keep the port alive. */
    private fun coreClosedOnAPort(): WeakReference<StoragePort> {
        val port = RecordingPort(sqlite)
        LuaCore.openOnPort(coreDir, port, PortCalls.BATCHED).close()
        return WeakReference(port)
    }
}

private val LIPSTICK =
    Row(1, "Rosé 💄", "A lipstick", "beauty", "Essence", 10.0, 7.5, 4.5, 5, "https://cdn/1.png", listOf("lips", "💋"))
private val PHONE = Row(2, "Phone", "A phone", "phones", null, 99.99, 0.0, 3.0, 0, "https://cdn/2.png", emptyList())

/** [LIPSTICK] and [PHONE], the first page of a longer walk. */
private val TWO_PRODUCTS =
    """
    {"products": [
      {"id": 1, "title": "Rosé 💄", "description": "A lipstick", "category": "beauty", "brand": "Essence",
       "price": 10.0, "discountPercentage": 7.5, "rating": 4.5, "stock": 5, "thumbnail": "https://cdn/1.png",
       "tags": ["lips", "💋"]},
      {"id": 2, "title": "Phone", "description": "A phone", "category": "phones",
       "price": 99.99, "discountPercentage": 0.0, "rating": 3.0, "stock": 0, "thumbnail": "https://cdn/2.png",
       "tags": []}
    ], "total": 194}
    """.encodeToByteArray()

/** [PHONE], all there is to walk. */
private val WHOLE_WALK =
    """
    {"products": [
      {"id": 2, "title": "Phone", "description": "A phone", "category": "phones",
       "price": 99.99, "discountPercentage": 0.0, "rating": 3.0, "stock": 0, "thumbnail": "https://cdn/2.png",
       "tags": []}
    ], "total": 1}
    """.encodeToByteArray()

private sealed interface Call

private data object Begin : Call

private data class End(
    val result: StorageResult<Unit>,
) : Call

private data class Upsert(
    val items: List<Row>,
    val generation: Long,
) : Call

private data class UpsertOne(
    val item: Row,
    val generation: Long,
) : Call

private data class MarkMissingDeleted(
    val generation: Long,
) : Call

/** Logs the writes [port] is asked for, and where each transaction begins and how it ends. */
private class RecordingPort(
    private val port: StoragePort,
) : StoragePort by port {
    val calls = mutableListOf<Call>()

    override fun transaction(block: () -> StorageResult<Unit>): StorageResult<Unit> {
        calls += Begin
        return port.transaction(block).also { calls += End(it) }
    }

    override fun upsert(
        items: List<Row>,
        generation: Long,
    ): StorageResult<Unit> {
        calls += Upsert(items, generation)
        return port.upsert(items, generation)
    }

    override fun upsertOne(
        item: Row,
        generation: Long,
    ): StorageResult<Unit> {
        calls += UpsertOne(item, generation)
        return port.upsertOne(item, generation)
    }

    override fun markMissingDeleted(generation: Long): StorageResult<Unit> {
        calls += MarkMissingDeleted(generation)
        return port.markMissingDeleted(generation)
    }
}

/** [port], failing the write of [PHONE] once the products before it are written. */
private class FailingOnPhones(
    private val port: StoragePort,
) : StoragePort by port {
    override fun upsert(
        items: List<Row>,
        generation: Long,
    ): StorageResult<Unit> {
        port.upsert(items - PHONE, generation)
        return StorageError("disk full 💾")
    }

    override fun upsertOne(
        item: Row,
        generation: Long,
    ) = if (item == PHONE) StorageError("disk full 💾") else port.upsertOne(item, generation)
}

/** [port], failing the soft delete that ends the walk of generation [failing]. */
private class FailingToDelete(
    private val port: StoragePort,
    private val failing: Long,
) : StoragePort by port {
    override fun markMissingDeleted(generation: Long) =
        if (generation == failing) StorageError("disk full 💾") else port.markMissingDeleted(generation)
}

private data class Read(
    val method: String,
    val arguments: List<Any?>,
) {
    constructor(method: String, vararg arguments: Any?) : this(method, arguments.toList())
}

/** [port], logging each read it is asked for and failing it. */
private class FailingReads(
    private val port: StoragePort,
) : StoragePort by port {
    val reads = mutableListOf<Read>()

    override fun query(
        query: PortQuery,
        cursor: Long?,
        size: Int,
    ) = failed(Read("query", query, cursor, size))

    override fun get(id: Long) = failed(Read("get", id))

    override fun categories() = failed(Read("categories"))

    override fun stats() = failed(Read("stats"))

    private fun failed(read: Read): StorageError {
        reads += read
        return StorageError("disk gone 💾")
    }
}
