import Foundation
import Testing
@testable import SharedCoreBench

@MainActor
struct ProductListModelTests {
    private let mascara = summary(id: 1, title: "Essence Mascara", price: 9.99)
    private let palette = summary(id: 2, title: "Eyeshadow Palette", price: 19.0)
    private let canister = summary(id: 3, title: "Powder Canister", price: 14.99)
    private let fetcher = FakeFetcher()

    @Test func theFirstPageOfProductsIsLoaded() async {
        let model = model(FakeSharedCore(stored: [mascara, palette, canister]))

        await model.loadMore()

        #expect(model.products == [mascara, palette])
    }

    @Test func loadingMoreAppendsTheNextPageUsingThePreviousPagesCursor() async {
        let model = model(FakeSharedCore(stored: [mascara, palette, canister]))

        await model.loadMore()
        await model.loadMore()

        #expect(model.products == [mascara, palette, canister])
    }

    @Test func whenLocalPagesRunOutTheNextRemotePageIsFetchedIngestedAndShown() async {
        let model = model(FakeSharedCore(stored: [mascara], remotePages: [[palette]]))

        await model.loadMore()

        #expect(fetcher.requestedURLs == ["https://fake.test/products?page=1"])
        #expect(model.products == [mascara, palette])
    }

    @Test func whenTheRemoteHasNoMorePagesLoadingMoreDoesNothing() async {
        let model = model(FakeSharedCore(stored: [mascara], remotePages: [[palette]]))

        await model.loadMore()
        await model.loadMore()

        #expect(model.products == [mascara, palette])
        #expect(fetcher.requestedURLs == ["https://fake.test/products?page=1"])
    }

    @Test func aFailedPageReadLeavesAnErrorStateAndRetryLoadsThePage() async {
        let core = FakeSharedCore(stored: [mascara, palette, canister])
        let model = model(core)
        core.storageFailing = true

        await model.loadMore()
        let failure = model.failure
        core.storageFailing = false
        await model.retry()

        #expect(failure == .storageReadFailed)
        #expect(model.failure == nil)
        #expect(model.products == [mascara, palette])
    }

    @Test func aFailedFetchLeavesAnErrorStateAndRetryFetchesAgain() async {
        let model = model(FakeSharedCore(stored: [mascara], remotePages: [[palette]]))
        fetcher.results = [.networkError(reason: "offline")]

        await model.loadMore()
        let failure = model.failure
        await model.retry()

        #expect(failure == .remoteLoadFailed)
        #expect(fetcher.requestedURLs == ["https://fake.test/products?page=1", "https://fake.test/products?page=1"])
        #expect(model.products == [mascara, palette])
    }

    @Test func aResponseTheCoreCannotIngestLeavesAnErrorStateAndRetryFetchesAgain() async {
        let model = model(FakeSharedCore(stored: [mascara], remotePages: [[palette]]))
        fetcher.results = [.response(status: 503, body: Data())]

        await model.loadMore()
        let failure = model.failure
        await model.retry()

        #expect(failure == .remoteLoadFailed)
        #expect(fetcher.requestedURLs == ["https://fake.test/products?page=1", "https://fake.test/products?page=1"])
        #expect(model.products == [mascara, palette])
    }

    @Test func loadingMoreWhileALoadIsWaitingOnTheRemoteDoesNothing() async {
        let model = model(FakeSharedCore(stored: [mascara], remotePages: [[palette]]))
        fetcher.holdsFirstResponse = true

        let first = Task { await model.loadMore() }
        for _ in 0..<1_000 where fetcher.requestedURLs.isEmpty { await Task.yield() }
        await model.loadMore()
        fetcher.releaseHeldResponse()
        await first.value

        #expect(fetcher.requestedURLs == ["https://fake.test/products?page=1"])
        #expect(model.products == [mascara, palette])
    }

    @Test func typingATitleShowsOnlyTheMatchingProducts() async {
        let model = model(FakeSharedCore(stored: [mascara, palette, canister]))
        await model.loadMore()

        model.query.text = "mascara"
        await model.loadMore()

        #expect(model.products == [mascara])
    }

    @Test func typingWhileANextPageFetchIsOutShowsOnlyTheNewSearchsMatches() async {
        let lipstick = summary(id: 4, title: "Red Lipstick", price: 12.99)
        let model = model(FakeSharedCore(stored: [mascara, palette, canister], remotePages: [[lipstick]]))
        await model.loadMore()
        fetcher.holdsFirstResponse = true

        let second = Task { await model.loadMore() }
        for _ in 0..<1_000 where fetcher.requestedURLs.isEmpty { await Task.yield() }
        model.query.text = "palette"
        fetcher.releaseHeldResponse()
        await second.value

        #expect(model.products == [palette])
    }

    @Test func aFetchCancelledByASearchRestartLeavesNoErrorAndLoadsTheNewSearch() async {
        let lipstick = summary(id: 4, title: "Red Lipstick", price: 12.99)
        let model = model(FakeSharedCore(stored: [mascara, palette, canister], remotePages: [[lipstick]]))
        await model.loadMore()
        fetcher.holdsFirstResponse = true

        let second = Task { await model.loadMore() }
        for _ in 0..<1_000 where fetcher.requestedURLs.isEmpty { await Task.yield() }
        model.query.text = "lipstick"
        second.cancel()
        fetcher.releaseHeldResponse()
        await second.value

        #expect(model.failure == nil)
        #expect(model.products == [lipstick])
    }

    @Test func typingAfterAFailedLoadClearsTheErrorAndLoadsTheNewSearch() async {
        let core = FakeSharedCore(stored: [mascara, palette])
        let model = model(core)
        core.storageFailing = true
        await model.loadMore()
        core.storageFailing = false

        model.query.text = "palette"
        await model.loadMore()

        #expect(model.failure == nil)
        #expect(model.products == [palette])
    }

    @Test func aRefreshThatSucceedsAfterAFailedLoadClearsTheErrorState() async {
        let core = FakeSharedCore(stored: [mascara])
        let model = model(core)
        core.storageFailing = true
        await model.loadMore()
        core.storageFailing = false

        await model.refresh()

        #expect(model.failure == nil)
        #expect(model.products == [mascara])
    }

    @Test func retryAfterAFailedRefreshReplacesTheListWithTheServersFirstPage() async {
        let core = FakeSharedCore(stored: [mascara])
        let model = model(core)
        await model.loadMore()
        let renamed = summary(id: 1, title: "Lash Princess Mascara", price: 9.99)
        core.remotePages = [[renamed]]
        fetcher.results = [.networkError(reason: "offline")]

        await model.refresh()
        let failure = model.failure
        await model.retry()

        #expect(failure == .remoteLoadFailed)
        #expect(model.products == [renamed])
    }

    @Test func eachSuccessfulLoadSetsLastUpdatedFromTheClockAndAFailedOneLeavesIt() async {
        let core = FakeSharedCore(stored: [mascara])
        let clock = FakeClock(times: [100, 200, 300])
        let model = ProductListModel(core: core, fetch: fetcher.fetch, pageSize: 2, now: clock.now)

        await model.loadMore()
        let afterLoad = model.lastUpdated
        await model.refresh()
        let afterRefresh = model.lastUpdated
        core.remotePages = [[palette]]
        fetcher.results = [.networkError(reason: "offline")]
        await model.refresh()

        #expect(afterLoad == Date(timeIntervalSince1970: 100))
        #expect(afterRefresh == Date(timeIntervalSince1970: 200))
        #expect(model.failure == .remoteLoadFailed)
        #expect(model.lastUpdated == Date(timeIntervalSince1970: 200))
    }

    @Test func aRefreshThatCompletesWhileALoadIsFetchingLeavesOnlyTheRefreshedFirstPage() async {
        let lipstick = summary(id: 4, title: "Red Lipstick", price: 12.99)
        let catalogue = [mascara, palette, canister, lipstick]
        let model = model(FakeSharedCore(stored: [mascara, palette, canister], remotePages: [catalogue]))
        await model.loadMore()
        fetcher.holdsFirstResponse = true

        let second = Task { await model.loadMore() }
        for _ in 0..<1_000 where fetcher.requestedURLs.isEmpty { await Task.yield() }
        await model.refresh()
        fetcher.releaseHeldResponse()
        await second.value

        #expect(model.products == [mascara, palette])
    }

    private func model(_ core: FakeSharedCore) -> ProductListModel {
        ProductListModel(core: core, fetch: fetcher.fetch, pageSize: 2, now: Date.init)
    }
}

/// Answers requests with `results` in turn, then with an empty 200, recording the URLs it was asked for.
/// While `holdsFirstResponse` is set, the first answer waits for `releaseHeldResponse()`, and a held request whose
/// task was cancelled meanwhile answers `networkError`, as `URLSession` does.
@MainActor
final class FakeFetcher {
    var results: [FetchResult] = []
    var holdsFirstResponse = false
    private(set) var requestedURLs: [String] = []
    private var held: CheckedContinuation<Void, Never>?

    func fetch(_ request: FetchRequest) async -> FetchResult {
        requestedURLs.append(request.url)
        if holdsFirstResponse, requestedURLs.count == 1 {
            await withCheckedContinuation { held = $0 }
            if Task.isCancelled { return .networkError(reason: "cancelled") }
        }
        return results.isEmpty ? .response(status: 200, body: Data()) : results.removeFirst()
    }

    func releaseHeldResponse() {
        held?.resume()
    }
}

/// Answers each read with the next of `times`, as seconds since 1970.
final class FakeClock {
    private var times: [TimeInterval]

    init(times: [TimeInterval]) {
        self.times = times
    }

    func now() -> Date {
        Date(timeIntervalSince1970: times.removeFirst())
    }
}
