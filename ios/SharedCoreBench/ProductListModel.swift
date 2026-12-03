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
    /// When the list last loaded a page, by the clock it was given.
    private(set) var lastUpdated: Date?
    /// Changing it starts the list again from the first page.
    var query = Query() {
        didSet { restart() }
    }
    /// The price bounds as typed; text that is not a number leaves its bound unset.
    var minPriceText = "" {
        didSet { query.minPrice = Double(minPriceText) }
    }
    var maxPriceText = "" {
        didSet { query.maxPrice = Double(maxPriceText) }
    }
    private let core: SharedCore
    private let fetch: (FetchRequest) async -> FetchResult
    private let pageSize: Int
    private let now: () -> Date
    private var cursor: Int64?
    /// `@MainActor` is re-entrant across `await`, so a second call arriving while a fetch is out would read the
    /// same cursor and append the same page again.
    private var isLoading = false
    /// Set while a refresh has failed: `cursor` already points at the first page while `products` still holds the
    /// old list, so paging on from it would repeat rows.
    private var refreshFailed = false
    /// Counts refreshes, so a load whose fetch was out when one started can tell its page no longer follows the list.
    private var refreshes = 0
    /// Called with the first page this list shows, and never again.
    private var onFirstPage: (() -> Void)?

    init(
        core: SharedCore, fetch: @escaping (FetchRequest) async -> FetchResult, pageSize: Int,
        now: @escaping () -> Date, onFirstPage: (() -> Void)? = nil
    ) {
        self.core = core
        self.fetch = fetch
        self.pageSize = pageSize
        self.now = now
        self.onFirstPage = onFirstPage
    }

    func loadMore() async {
        guard !endReached, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        // Typing restarts the search, which changes the view's `.task` id, so SwiftUI cancels the task. A fetch
        // cancelled with it reports a network error; run apart from the caller, it finishes and the load goes on
        // to the new search.
        await Task { await load(replacingTheList: false) }.value
    }

    /// Starts the core's remote walk again and replaces the list with its first page once that page is loaded.
    func refresh() async {
        failure = nil
        core.refresh()
        refreshes += 1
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
            let refreshesBefore = refreshes
            let ingested = await fetchAndIngest(request)
            guard refreshes == refreshesBefore else { return }
            guard ingested else {
                failure = .remoteLoadFailed
                return
            }
            return await load(replacingTheList: replacingTheList)
        }
        products = replacingTheList ? items : products + items
        cursor = nextCursor
        endReached = nextCursor == nil
        lastUpdated = now()
        if !products.isEmpty {
            onFirstPage?()
            onFirstPage = nil
        }
    }

    private func restart() {
        products = []
        cursor = nil
        endReached = false
        failure = nil
    }

    /// Drops the category, price and sort choices; the search text stays.
    func clearFilters() {
        minPriceText = ""
        maxPriceText = ""
        query = Query(text: query.text)
    }

    /// The categories the category menu offers; none when the read fails, leaving the list as it is.
    func categoryNames() -> [String] {
        guard case let .categories(names) = core.categories() else { return [] }
        return names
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
