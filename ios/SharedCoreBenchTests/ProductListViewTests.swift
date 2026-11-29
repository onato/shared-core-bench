import SwiftUI
import Testing
import ViewInspector
@testable import SharedCoreBench

@MainActor
struct ProductListViewTests {
    private let mascara = summary(id: 1, title: "Essence Mascara", price: 9.99)
    private let palette = summary(id: 2, title: "Eyeshadow Palette", price: 19.0)

    @Test func whileTheFirstPageLoadsTheScreenShowsAProgressIndicator() throws {
        let view = listView(FakeSharedCore(stored: [mascara]))

        #expect(throws: Never.self) { try view.inspect().find(ViewType.ProgressView.self) }
    }

    @Test func aLoadedPageShowsEachProductsTitle() async throws {
        let view = listView(FakeSharedCore(stored: [mascara, palette]))

        try await loadTheNextPage(view)

        let titles = try [mascara, palette].map { try view.inspect().find(text: $0.title).string() }
        #expect(titles == ["Essence Mascara", "Eyeshadow Palette"])
    }

    @Test func aDiscountedProductShowsBothPricesStruckThroughAndAnUndiscountedOneShowsOne() async throws {
        let discounted = ProductSummary(
            id: 1, title: "Essence Mascara", price: 10, discountedPrice: 9, rating: 0, thumbnail: ""
        )
        let view = listView(FakeSharedCore(stored: [discounted, palette]))

        try await loadTheNextPage(view)

        let prices = try view.inspect().findAll(ViewType.Text.self).filter { try $0.string().hasPrefix("$") }
        #expect(try prices.map { try $0.string() } == ["$9.00", "$10.00", "$19.00"])
        let struck = prices.filter { (try? $0.attributes().isStrikethrough()) == true }
        #expect(try struck.map { try $0.string() } == ["$10.00"])
    }

    @Test func aCellShowsTheRatingWithOneDecimal() async throws {
        let rated = ProductSummary(
            id: 1, title: "Essence Mascara", price: 9.99, discountedPrice: 9.99, rating: 4.94, thumbnail: ""
        )
        let view = listView(FakeSharedCore(stored: [rated]))

        try await loadTheNextPage(view)

        #expect(try view.inspect().find(text: "4.9").string() == "4.9")
    }

    @Test func aFailedLoadShowsAnErrorRowWhoseRetryLoadsThePage() async throws {
        let core = FakeSharedCore(stored: [mascara])
        let view = listView(core)
        core.storageFailing = true
        try await loadTheNextPage(view)
        core.storageFailing = false

        let message = try view.inspect().find(text: "Couldn't load products").string()
        try view.inspect().find(button: "Retry").tap()
        for _ in 0..<1_000 where view.model.products.isEmpty { await Task.yield() }

        #expect(message == "Couldn't load products")
        #expect(try view.inspect().find(text: "Essence Mascara").string() == "Essence Mascara")
    }

    @Test func anEmptyCatalogueShowsNoProducts() async throws {
        let view = listView(FakeSharedCore())

        try await loadTheNextPage(view)

        #expect(try view.inspect().find(text: "No products").string() == "No products")
    }

    @Test func aSearchWithNoMatchShowsNoProductsMatch() async throws {
        let view = listView(FakeSharedCore(stored: [mascara, palette]))

        view.model.query.text = "lipstick"
        try await loadTheNextPage(view)

        #expect(try view.inspect().find(text: "No products match").string() == "No products match")
    }

    @Test func pullingToRefreshKeepsTheListShownUntilTheServersFirstPageReplacesIt() async throws {
        let core = FakeSharedCore(stored: [mascara])
        let fetcher = FakeFetcher()
        let view = listView(core, fetcher: fetcher)
        try await loadTheNextPage(view)
        core.remotePages = [[summary(id: 1, title: "Lash Princess Mascara", price: 9.99)]]
        fetcher.holdsFirstResponse = true

        let refresh = Task { try await view.inspect().find(ViewType.List.self).callRefreshable() }
        for _ in 0..<1_000 where fetcher.requestedURLs.isEmpty { await Task.yield() }
        let titlesWhileFetching = try view.inspect().findAll(ViewType.Text.self).map { try $0.string() }
        fetcher.releaseHeldResponse()
        try await refresh.value

        #expect(titlesWhileFetching.contains("Essence Mascara"))
        #expect(try view.inspect().find(text: "Lash Princess Mascara").string() == "Lash Princess Mascara")
        #expect(throws: (any Error).self) { try view.inspect().find(text: "Essence Mascara") }
    }

    /// Runs the loading row's task, as SwiftUI does when the row scrolls into view.
    private func loadTheNextPage(_ view: ProductListView) async throws {
        try await view.inspect().find(ViewType.ProgressView.self).callTask(id: view.model.products.count)
    }

    private func listView(_ core: FakeSharedCore, fetcher: FakeFetcher = FakeFetcher()) -> ProductListView {
        ProductListView(model: ProductListModel(core: core, fetch: fetcher.fetch, pageSize: 2))
    }
}
