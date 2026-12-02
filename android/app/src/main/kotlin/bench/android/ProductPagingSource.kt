package bench.android

import androidx.paging.PagingSource
import androidx.paging.PagingState
import bench.android.core.FetchRequest
import bench.android.core.IngestResult
import bench.android.core.PageResult
import bench.android.core.ProductSummary
import bench.android.core.Query
import bench.android.core.SharedCore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.coroutines.CoroutineContext

/** Pages products out of the core, fetching and ingesting remote pages when local ones run out. */
class ProductPagingSource(
    private val core: SharedCore,
    private val fetch: (FetchRequest) -> FetchResult,
    private val query: Query,
    private val background: CoroutineContext = Dispatchers.IO,
    private val loaded: () -> Unit = {},
) : PagingSource<Long, ProductSummary>() {
    override suspend fun load(params: LoadParams<Long>): LoadResult<Long, ProductSummary> =
        withContext(background) { load(params.key, params.loadSize) }

    // The storage-failure guard is a third return; folding the fetch tail to avoid it would restructure that tail.
    @Suppress("ReturnCount")
    private tailrec fun load(
        cursor: Long?,
        size: Int,
    ): LoadResult<Long, ProductSummary> {
        val result = core.page(cursor, size, query)
        if (result == PageResult.StorageFailed) return LoadResult.Error(StorageReadException())
        // Paging rejects a non-positive page size in PagingConfig, so InvalidSize cannot come back.
        val page = result as PageResult.Page
        val request = if (page.nextCursor == null) core.nextFetch() else null
        if (request == null) return page.toLoadResult().also { loaded() }
        val failure = fetchAndIngest(request)
        return if (failure != null) LoadResult.Error(failure) else load(cursor, size)
    }

    private fun fetchAndIngest(request: FetchRequest): RemoteLoadException? =
        when (val response = fetch(request)) {
            is FetchResult.NetworkError -> {
                RemoteLoadException("Network error: ${response.reason}")
            }

            is FetchResult.Response -> {
                core
                    .ingest(request.requestId, response.status, response.body)
                    .takeUnless { it is IngestResult.Ingested }
                    ?.let { RemoteLoadException("Remote load failed: $it") }
            }
        }

    override fun getRefreshKey(state: PagingState<Long, ProductSummary>): Long? = null
}

class RemoteLoadException(
    message: String,
) : Exception(message)

class StorageReadException : Exception("Couldn't load products")

private fun PageResult.Page.toLoadResult() = PagingSource.LoadResult.Page(items, prevKey = null, nextKey = nextCursor)
