import Foundation
import Observation

/// Pages products out of the core, fetching and ingesting remote pages when local ones run out.
@MainActor @Observable
final class ProductListModel {
    private(set) var products: [ProductSummary] = []
    /// Set once the last local page is shown and the core has nothing left to fetch.
    private(set) var endReached = false
    private(set) var failure: ProductListFailure?
    /// The detail of the product the list has opened, if any.
    private(set) var opened: DetailResult?
    /// Changing it starts the list again from the first page.
    var query = Query() {
        didSet { restart() }
    }
    private let core: SharedCore
    private let fetch: (FetchRequest) async -> FetchResult
    private let pageSize: Int
    private var cursor: Int64?
    /// `@MainActor` is re-entrant across `await`, so a second call arriving while a fetch is out would read the
    /// same cursor and append the same page again.
    private var isLoading = false
    /// Set while a refresh has failed: `cursor` already points at the first page while `products` still holds the
    /// old list, so paging on from it would repeat rows.
    private var refreshFailed = false

    init(core: SharedCore, fetch: @escaping (FetchRequest) async -> FetchResult, pageSize: Int) {
        self.core = core
        self.fetch = fetch
        self.pageSize = pageSize
    }

    func loadMore() async {
        guard !endReached, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        await load(replacingTheList: false)
    }

    /// Starts the core's remote walk again and replaces the list with its first page once that page is loaded.
    func refresh() async {
        failure = nil
        core.refresh()
        cursor = nil
        await load(replacingTheList: true)
        refreshFailed = failure != nil
    }

    private func load(replacingTheList: Bool) async {
        // A non-positive `pageSize` is a caller bug (Android's PagingConfig rejects it), so this is `storageFailed`.
        guard case let .page(items, nextCursor) = core.page(cursor: cursor, size: pageSize, query: query) else {
            failure = .storageReadFailed
            return
        }
        if nextCursor == nil, let request = core.nextFetch() {
            guard await fetchAndIngest(request) else {
                failure = .remoteLoadFailed
                return
            }
            return await load(replacingTheList: replacingTheList)
        }
        products = replacingTheList ? items : products + items
        cursor = nextCursor
        endReached = nextCursor == nil
    }

    private func restart() {
        products = []
        cursor = nil
        endReached = false
        failure = nil
    }

    func openDetail(_ id: Int64) {
        opened = core.detail(id: id)
    }

    func closeDetail() {
        opened = nil
    }

    func retry() async {
        guard !refreshFailed else { return await refresh() }
        failure = nil
        await loadMore()
    }

    private func fetchAndIngest(_ request: FetchRequest) async -> Bool {
        guard case let .response(status, body) = await fetch(request) else { return false }
        guard case .ingested = core.ingest(requestId: request.requestId, status: status, body: body) else {
            return false
        }
        return true
    }
}

enum ProductListFailure: Equatable {
    case storageReadFailed
    case remoteLoadFailed
}
