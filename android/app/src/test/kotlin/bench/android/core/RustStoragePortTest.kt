package bench.android.core

import bench.core.StorageError
import bench.core.Stored
import bench.fixtures.ProductFixtures
import bench.rust.Core
import bench.rust.CoreConfig
import bench.rust.OpenResult
import bench.rust.PortCalls
import bench.rust.ProductRow
import bench.rust.RustStoragePort
import bench.rust.StorageException
import bench.rust.openCore
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import java.io.File
import java.nio.file.Files
import bench.rust.CoreStats as RustCoreStats

class RustStoragePortTest {
    private val config = CoreConfig(baseUrl = "https://dummyjson.com/products", pageSize = 20uL)
    private val dbPath = File(Files.createTempDirectory("rust-storage-port").toFile(), "products.db").path
    private val sqlite = SqliteStoragePort.open(dbPath)

    private val row = ProductRow(1, "Phone", "A phone", "phones", null, 100.0, 10.0, 4.5, 5, "1.png", emptyList())

    private fun closedPortsReason(): String {
        sqlite.close()
        return (sqlite.transaction { Stored(Unit) } as StorageError).message
    }

    private fun onThePort(calls: PortCalls) = RustSharedCore(Core.withPort(config, RustStoragePort(sqlite), calls))

    private fun embedded() = RustSharedCore((openCore(":memory:", config) as OpenResult.Opened).core)

    private fun ingestAndPage(core: SharedCore): Pair<IngestResult, PageResult> =
        core.ingest(requestId = 1, status = 200, body = ProductFixtures.page(count = 3, seed = 7)) to
            core.page(cursor = null, size = 20)

    @Test
    fun aRustCoreOnThePortPagesBackAnIngestedPageAsTheEmbeddedCoreDoes() {
        assertEquals(ingestAndPage(embedded()), ingestAndPage(onThePort(PortCalls.BATCHED)))
    }

    @Test
    fun aWriteTheClosedSqlitePortFailsIsAStorageExceptionCarryingItsReason() {
        val reason = closedPortsReason()
        val port =
            RustStoragePort(sqlite).apply {
                begin()
                upsert(listOf(row), generation = 1)
            }

        assertEquals(reason, assertThrows<StorageException.Failed> { port.commit() }.reason)
    }

    @Test
    fun writesRolledBackAreLeftOutOfTheNextCommit() {
        val port = RustStoragePort(sqlite)

        port.begin()
        port.upsert(listOf(row), generation = 1)
        port.rollback()
        port.begin()
        port.commit()

        assertEquals(RustCoreStats(productCount = 0u, deletedCount = 0u), port.stats())
    }

    @Test
    fun aWriteTheSqlitePortFailsInsideTheTransactionIsAStorageExceptionWithNothingStored() {
        val port =
            RustStoragePort(sqlite).apply {
                begin()
                upsert(listOf(row), generation = 1)
            }
        val writer = SqliteStoragePort.open(dbPath)

        writer.transaction {
            writer.markMissingDeleted(generation = 0)
            assertThrows<StorageException.Failed> { port.commit() }
            StorageError("roll back the writer")
        }

        assertEquals(RustCoreStats(productCount = 0u, deletedCount = 0u), port.stats())
    }
}
