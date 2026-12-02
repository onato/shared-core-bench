import SwiftUI
import Testing
import ViewInspector
@testable import SharedCoreBench

@MainActor
struct ProductDetailViewTests {
    private let mascara = ProductDetail(
        id: 1, title: "Essence Mascara", description: "Lengthens and volumises lashes", category: "beauty",
        brand: "Essence", price: 10, discountPercentage: 10, discountedPrice: 9, rating: 4.94,
        ratingBucket: .excellent, stock: 3, stockStatus: .lowStock, thumbnail: "", tags: ["mascara", "lashes"]
    )

    @Test func tappingAProductShowsItsDescriptionBrandAndStockLabel() async throws {
        let view = try await loadedList(stocked(mascara))

        try view.inspect().find(button: "Essence Mascara").tap()

        #expect(try detailTexts(view) == [
            "Essence Mascara", "Lengthens and volumises lashes", "Brand: Essence", "Category: beauty",
            "$9.00, was $10.00", "Rating: Excellent", "Low stock", "Tags: mascara, lashes"
        ])
    }

    @Test(arguments: [(StockStatus.inStock, "In stock"), (.outOfStock, "Out of stock")])
    func eachStockStatusShowsItsLabel(status: StockStatus, label: String) async throws {
        let product = detail(id: 1, title: "Essence Mascara", stockStatus: status)
        let view = try await loadedList(stocked(product))

        try view.inspect().find(button: "Essence Mascara").tap()

        #expect(try detailTexts(view).filter { $0.hasSuffix("stock") } == [label])
    }

    @Test func aProductWithNoBrandShowsNoBrandLine() async throws {
        let view = try await loadedList(stocked(detail(id: 1, title: "Essence Mascara", brand: nil)))

        try view.inspect().find(button: "Essence Mascara").tap()

        #expect(try detailTexts(view).filter { $0.hasPrefix("Brand") } == [])
    }

    @Test func anIdTheCoreDoesNotKnowShowsProductNotFound() async throws {
        let core = FakeSharedCore(stored: [summary(id: 1, title: "Essence Mascara", price: 9.99)])
        let view = try await loadedList(core)

        try view.inspect().find(button: "Essence Mascara").tap()

        #expect(try detailTexts(view) == ["Product not found"])
    }

    @Test func aFailedReadShowsAnErrorNotProductNotFound() async throws {
        let core = stocked(mascara)
        core.detailFailing = true
        let view = try await loadedList(core)

        try view.inspect().find(button: "Essence Mascara").tap()

        #expect(try detailTexts(view) == ["Couldn't load this product"])
    }

    @Test func backReturnsToTheListWithTheTappedProductStillVisible() async throws {
        let view = try await loadedList(stocked(mascara))
        try view.inspect().find(button: "Essence Mascara").tap()

        try view.inspect().find(ViewType.NavigationDestination.self).set(isPresented: false)

        #expect(throws: InspectionError.self) { try view.inspect().find(ViewType.NavigationDestination.self) }
        #expect(try view.inspect().find(button: "Essence Mascara").labelView().find(text: "Essence Mascara").string()
            == "Essence Mascara")
    }

    private func detailTexts(_ view: ProductListView) throws -> [String] {
        try view.inspect().find(ViewType.NavigationDestination.self).findAll(ViewType.Text.self).map { try $0.string() }
    }

    private func stocked(_ details: ProductDetail...) -> FakeSharedCore {
        FakeSharedCore(stored: details.map { summary(id: $0.id, title: $0.title, price: $0.price) }, details: details)
    }

    private func loadedList(_ core: FakeSharedCore) async throws -> ProductListView {
        let model = ProductListModel(core: core, fetch: FakeFetcher().fetch, pageSize: 2, now: Date.init)
        let view = ProductListView(model: model)
        try await view.inspect().find(ViewType.ProgressView.self).callTask(id: 0)
        return view
    }
}

private func detail(
    id: Int64, title: String, brand: String? = nil, stockStatus: StockStatus = .inStock
) -> ProductDetail {
    ProductDetail(
        id: id, title: title, description: "", category: "", brand: brand, price: 0, discountPercentage: 0,
        discountedPrice: 0, rating: 0, ratingBucket: .poor, stock: 0, stockStatus: stockStatus, thumbnail: "",
        tags: []
    )
}
