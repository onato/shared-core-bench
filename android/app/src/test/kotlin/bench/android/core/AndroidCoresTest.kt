package bench.android.core

import bench.android.CoreChoice
import bench.android.CoreKind
import bench.android.FetchResult
import bench.android.OkHttpFetcher
import bench.android.OpenedCore
import bench.android.Storage
import bench.android.fixtureClient
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File

class AndroidCoresTest {
    private val cores = AndroidCores(File.createTempFile("products", ".db").path, JvmDrivers, { luaCoreDir })
    private val unwritable = AndroidCores(unwritablePath(), JvmDrivers, { luaCoreDir })
    private val fetcher = OkHttpFetcher(fixtureClient(records = 20, seed = 7))

    private fun ingestFirstPage(core: SharedCore) {
        val request = checkNotNull(core.nextFetch())
        val response = fetcher.fetch(request) as FetchResult.Response
        core.ingest(request.requestId, response.status, response.body)
    }

    private fun statsAfterReopening(
        storage: Storage,
        empty: Boolean,
    ): StatsResult {
        val choice = CoreChoice(CoreKind.Kmp, storage)
        ingestFirstPage(cores.open(choice, empty = true).core())
        return cores.open(choice, empty).core().stats()
    }

    @Test
    fun everyStorageVariantKeepsItsProductsWhenReopened() {
        assertEquals(
            Storage.entries.associateWith { StatsResult.Stats(CoreStats(productCount = 20, deletedCount = 0)) },
            Storage.entries.associateWith { statsAfterReopening(it, empty = false) },
        )
    }

    @Test
    fun everyStorageVariantStartsWithNoProductsWhenReopenedEmpty() {
        assertEquals(
            Storage.entries.associateWith { StatsResult.Stats(CoreStats(productCount = 0, deletedCount = 0)) },
            Storage.entries.associateWith { statsAfterReopening(it, empty = true) },
        )
    }

    @Test
    fun choosingRustOpensARustCoreOnAnEmptyDatabaseThatLoadsItsFirstPageFromTheFetcher() {
        ingestFirstPage(cores.open(CoreChoice(CoreKind.Kmp, Storage.Embedded), empty = true).core())

        val core = cores.open(CoreChoice(CoreKind.Rust, Storage.Embedded), empty = true).core()
        ingestFirstPage(core)

        assertEquals(RustSharedCore::class, core::class)
        assertEquals(20, (core.page(cursor = null, size = 20) as PageResult.Page).items.size)
    }

    @Test
    fun choosingRustOnEveryStorageVariantLoadsItsFirstPageFromTheFetcher() {
        assertEquals(
            Storage.entries.associateWith { 20 },
            Storage.entries.associateWith { storage ->
                val core = cores.open(CoreChoice(CoreKind.Rust, storage), empty = true).core()
                ingestFirstPage(core)
                (core.page(cursor = null, size = 20) as PageResult.Page).items.size
            },
        )
    }

    @Test
    fun choosingKmpAgainReturnsToAnEmptyKmpDatabaseAndLeavesRustsDatabaseAlone() {
        val kmp = CoreChoice(CoreKind.Kmp, Storage.Embedded)
        val rust = CoreChoice(CoreKind.Rust, Storage.Embedded)
        ingestFirstPage(cores.open(kmp, empty = true).core())
        ingestFirstPage(cores.open(rust, empty = true).core())

        val core = cores.open(kmp, empty = true).core()

        assertEquals(KmpSharedCore::class, core::class)
        assertEquals(StatsResult.Stats(CoreStats(productCount = 0, deletedCount = 0)), core.stats())
        assertEquals(
            StatsResult.Stats(CoreStats(productCount = 20, deletedCount = 0)),
            cores.open(rust, empty = false).core().stats(),
        )
    }

    @Test
    fun choosingLuaLoadsTheFirstPageIntoAnEmptyDatabaseOfItsOwn() {
        val kmp = CoreChoice(CoreKind.Kmp, Storage.Embedded)
        ingestFirstPage(cores.open(kmp, empty = true).core())

        val core = cores.open(CoreChoice(CoreKind.Lua, Storage.Embedded), empty = true).core()

        assertEquals(StatsResult.Stats(CoreStats(productCount = 0, deletedCount = 0)), core.stats())
        ingestFirstPage(core)
        assertEquals(20, (core.page(cursor = null, size = 20) as PageResult.Page).items.size)
    }

    @Test
    fun choosingLuaOnEachDelegatedVariantOpensACoreThatStoresItsFirstPage() {
        val delegated = listOf(Storage.Batched, Storage.Chatty)

        assertEquals(
            delegated.associateWith { StatsResult.Stats(CoreStats(productCount = 20, deletedCount = 0)) },
            delegated.associateWith { storage ->
                val core = cores.open(CoreChoice(CoreKind.Lua, storage), empty = true).core()
                ingestFirstPage(core)
                core.stats()
            },
        )
    }

    @Test
    fun kmpEmbeddedAtAnUnwritablePathFailsToOpenNamingThatChoice() {
        val choice = CoreChoice(CoreKind.Kmp, Storage.Embedded)

        assertEquals(OpenedCore.OpenFailed(choice), unwritable.open(choice, empty = false))
    }

    @Test
    fun kmpBatchedAtAnUnwritablePathFailsToOpen() {
        val choice = CoreChoice(CoreKind.Kmp, Storage.Batched)

        assertEquals(OpenedCore.OpenFailed(choice), unwritable.open(choice, empty = false))
    }

    @Test
    fun rustEmbeddedAtAnUnwritablePathFailsToOpen() {
        val choice = CoreChoice(CoreKind.Rust, Storage.Embedded)

        assertEquals(OpenedCore.OpenFailed(choice), unwritable.open(choice, empty = false))
    }

    @Test
    fun rustBatchedAtAnUnwritablePathFailsToOpen() {
        val choice = CoreChoice(CoreKind.Rust, Storage.Batched)

        assertEquals(OpenedCore.OpenFailed(choice), unwritable.open(choice, empty = false))
    }
}

/** A path no database can be created at: its parent is a regular file. */
private fun unwritablePath(): String {
    val parent = File.createTempFile("not-a-directory", null).apply { deleteOnExit() }
    return File(parent, "products.db").path
}
