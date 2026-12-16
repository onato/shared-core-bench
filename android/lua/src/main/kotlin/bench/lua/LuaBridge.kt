package bench.lua

import bench.core.StoragePort

/**
 * The Lua core's C bridge; its native side is `core-lua/bridge/jni`. A state is the address of a `lua_State`
 * that holds the core at stack index 1.
 */
internal object LuaBridge {
    init {
        System.loadLibrary("shared_core_lua")
    }

    /** 0 when the database can't be opened; throws Lua's message when no core loads from [coreDir]. */
    external fun open(
        coreDir: String,
        dbPath: String,
    ): Long

    /** [calls] is the core's name for how it hands over a page: "batched" or "chatty". */
    external fun openOnPort(
        coreDir: String,
        port: StoragePort,
        calls: String,
    ): Long

    external fun nextFetch(state: Long): FetchRequest?

    external fun ingest(
        state: Long,
        requestId: Long,
        status: Int,
        body: ByteArray,
    ): IngestResult

    external fun refresh(state: Long)

    /** [text], [category] and [sort] are UTF-8. */
    @Suppress("LongParameterList")
    external fun page(
        state: Long,
        cursor: Long?,
        size: Int,
        text: ByteArray?,
        category: ByteArray?,
        minPrice: Double?,
        maxPrice: Double?,
        sort: ByteArray,
    ): PageResult

    external fun detail(
        state: Long,
        id: Long,
    ): DetailResult?

    external fun categories(state: Long): CategoriesResult

    external fun stats(state: Long): StatsResult

    external fun close(state: Long)
}
