package bench.lua

import bench.core.PortCalls
import bench.core.StoragePort
import java.io.File

/** The Lua core on a state of its own, which is no more thread-safe than the core. */
class LuaCore private constructor(
    private val state: Long,
) : AutoCloseable {
    /** Null once the walk has reached the total the API reported. */
    fun nextFetch(): FetchRequest? = LuaBridge.nextFetch(state)

    /** Takes the API's response to the request with [requestId]: its HTTP [status] and its [body], UTF-8 JSON. */
    fun ingest(
        requestId: Long,
        status: Int,
        body: ByteArray,
    ): IngestResult = LuaBridge.ingest(state, requestId, status, body)

    /** Starts a new walk of the API from its first page. */
    fun refresh() = LuaBridge.refresh(state)

    /**
     * Up to [size] of the products [filters] keeps, in [sort] order, after the one with the id [cursor], or from the
     * first when it is null.
     */
    fun page(
        cursor: Long?,
        size: Int,
        filters: Filters = Filters(),
        sort: Sort = Sort.Id,
    ): PageResult =
        LuaBridge.page(
            state,
            cursor,
            size,
            filters.text?.encodeToByteArray(),
            filters.category?.encodeToByteArray(),
            filters.minPrice,
            filters.maxPrice,
            sort.luaName.encodeToByteArray(),
        )

    /** The stored product with [id]; null when there is none or it is soft-deleted. */
    fun detail(id: Long): DetailResult? = LuaBridge.detail(state, id)

    /** The categories of the products a page can show, sorted. */
    fun categories(): CategoriesResult = LuaBridge.categories(state)

    fun stats(): StatsResult = LuaBridge.stats(state)

    override fun close() = LuaBridge.close(state)

    companion object {
        /** Opens the core whose Lua files are in [coreDir] on the database at [dbPath]; null when it can't. */
        fun open(
            coreDir: File,
            dbPath: String,
        ): LuaCore? = LuaBridge.open(coreDir.path, dbPath).takeIf { it != 0L }?.let(::LuaCore)

        /** Opens the core on storage the app owns, [port], handing it each ingested page as [calls] says. */
        fun openOnPort(
            coreDir: File,
            port: StoragePort,
            calls: PortCalls,
        ): LuaCore = LuaCore(LuaBridge.openOnPort(coreDir.path, port, calls.name.lowercase()))
    }
}
