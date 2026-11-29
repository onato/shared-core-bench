import Foundation
import Testing
@testable import SharedCoreBench

struct FakeSharedCoreTests {
    private let mascara = summary(id: 1, title: "Essence Mascara", price: 9.99)
    private let palette = summary(id: 2, title: "Eyeshadow Palette", price: 19.0)
    private let canister = summary(id: 3, title: "Powder Canister", price: 14.99)

    @Test func pagesOfStoredProductsFollowNextCursorInIdOrder() {
        let core = FakeSharedCore(stored: [canister, mascara, palette])

        let first = core.page(cursor: nil, size: 2, query: Query())
        let second = core.page(cursor: 2, size: 2, query: Query())

        #expect(first == .page(items: [mascara, palette], nextCursor: 2))
        #expect(second == .page(items: [canister], nextCursor: nil))
    }

    @Test func aPageWithQueryTextHoldsOnlyProductsWhoseTitleContainsItIgnoringCase() {
        let core = FakeSharedCore(stored: [mascara, palette, canister])

        let page = core.page(cursor: nil, size: 5, query: Query(text: "MASCARA"))

        #expect(page == .page(items: [mascara], nextCursor: nil))
    }

    @Test func ingestingTheFetchedRequestStoresTheNextRemotePage() {
        let core = FakeSharedCore(stored: [mascara], remotePages: [[palette], [canister]])

        let request = core.nextFetch()
        let result = core.ingest(requestId: 1, status: 200, body: Data())

        #expect(request == FetchRequest(requestId: 1, url: "https://fake.test/products?page=1"))
        #expect(result == .ingested(accepted: 1, rejected: 0))
        #expect(core.page(cursor: nil, size: 5, query: Query()) == .page(items: [mascara, palette], nextCursor: nil))
        #expect(core.nextFetch() == FetchRequest(requestId: 2, url: "https://fake.test/products?page=2"))
    }

    @Test func thereIsNothingToFetchOnceEveryRemotePageIsIngested() {
        let core = FakeSharedCore(remotePages: [[palette]])

        _ = core.ingest(requestId: 1, status: 200, body: Data())

        #expect(core.nextFetch() == nil)
    }

    @Test func aNon2xxStatusLeavesTheSameRequestPending() {
        let core = FakeSharedCore(remotePages: [[palette]])

        let result = core.ingest(requestId: 1, status: 503, body: Data())

        #expect(result == .httpStatus(503))
        #expect(core.nextFetch() == FetchRequest(requestId: 1, url: "https://fake.test/products?page=1"))
    }

    @Test func ingestingARequestItDidNotIssueFailsAndStoresNothing() {
        let core = FakeSharedCore(remotePages: [[palette]])

        let result = core.ingest(requestId: 7, status: 200, body: Data())

        #expect(result == .failed(.unknownRequest))
        #expect(core.stats() == .stats(CoreStats(productCount: 0, deletedCount: 0)))
    }

    @Test func detailFindsAStoredProductByIdAndNothingForAnUnknownId() {
        let paletteDetail = ProductDetail(
            id: 2, title: "Eyeshadow Palette", description: "Twelve shades", category: "beauty",
            brand: "Glamour Beauty", price: 19.5, discountPercentage: 5.5, discountedPrice: 18.43, rating: 3.5,
            ratingBucket: .fair, stock: 44, stockStatus: .inStock, thumbnail: "https://cdn.dummyjson.com/2.png",
            tags: ["beauty", "eyeshadow"]
        )
        let core = FakeSharedCore(details: [paletteDetail])

        #expect(core.detail(id: 2) == .found(paletteDetail))
        #expect(core.detail(id: 3) == .notFound)
    }

    @Test func aPageReadFailsWhileStorageIsFailing() {
        let core = FakeSharedCore(stored: [mascara])

        core.storageFailing = true

        #expect(core.page(cursor: nil, size: 5, query: Query()) == .storageFailed)
    }

    @Test func aDetailReadFailsWhileDetailStorageIsFailing() {
        let core = FakeSharedCore()

        core.detailFailing = true

        #expect(core.detail(id: 2) == .storageFailed)
    }

    @Test func aFinishedRefreshWalkSoftDeletesTheProductsItDidNotSee() {
        let core = FakeSharedCore(stored: [mascara, palette], remotePages: [[palette], [canister]])

        core.refresh()
        _ = core.ingest(requestId: 1, status: 200, body: Data())
        _ = core.ingest(requestId: 2, status: 200, body: Data())

        #expect(core.page(cursor: nil, size: 5, query: Query()) == .page(items: [palette, canister], nextCursor: nil))
        #expect(core.stats() == .stats(CoreStats(productCount: 3, deletedCount: 1)))
    }

    @Test func aLaterWalkThatSeesASoftDeletedProductAgainListsIt() {
        let core = FakeSharedCore(stored: [mascara], remotePages: [[palette]])
        core.refresh()
        _ = core.ingest(requestId: 1, status: 200, body: Data())
        core.remotePages = [[mascara, palette]]

        core.refresh()
        _ = core.ingest(requestId: 1, status: 200, body: Data())

        #expect(core.page(cursor: nil, size: 5, query: Query()) == .page(items: [mascara, palette], nextCursor: nil))
        #expect(core.stats() == .stats(CoreStats(productCount: 2, deletedCount: 0)))
    }

    @Test func categoriesAreTheDistinctCategoriesOfTheDetailsSorted() {
        let core = FakeSharedCore(details: [
            detail(id: 1, category: "beauty"), detail(id: 2, category: "fragrances"), detail(id: 3, category: "beauty")
        ])

        #expect(core.categories() == .categories(["beauty", "fragrances"]))
    }
}

func detail(id: Int64, category: String) -> ProductDetail {
    ProductDetail(
        id: id, title: "", description: "", category: category, brand: nil, price: 0, discountPercentage: 0,
        discountedPrice: 0, rating: 0, ratingBucket: .poor, stock: 0, stockStatus: .outOfStock, thumbnail: "",
        tags: []
    )
}

/// A summary for tests that only look at a product's id, title and price.
func summary(id: Int64, title: String, price: Double) -> ProductSummary {
    ProductSummary(id: id, title: title, price: price, discountedPrice: price, rating: 0, thumbnail: "")
}
