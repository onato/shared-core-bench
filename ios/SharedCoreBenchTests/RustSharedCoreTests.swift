import Foundation
import SQLite3
import Testing
@testable import SharedCoreBench

final class RustSharedCoreTests {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()

    deinit {
        try? FileManager.default.removeItem(atPath: dbPath)
    }

    @Test func aNewCoreAsksForTheFirstPage() throws {
        let core = try openedCore()

        #expect(core.nextFetch() == FetchRequest(requestId: 1, url: "https://dummyjson.com/products?limit=20&skip=0"))
    }

    @Test func ingestingAPageStoresItsProducts() throws {
        let core = try openedCore()

        let result = core.ingest(requestId: 1, status: 200, body: page(count: 3))

        #expect(result == .ingested(accepted: 3, rejected: 0))
        #expect(core.stats() == .stats(CoreStats(productCount: 3, deletedCount: 0)))
    }

    @Test(arguments: [
        IngestCall(requestId: 1, status: 500, body: "{}", expected: .httpStatus(500)),
        IngestCall(requestId: 99, status: 200, body: "{}", expected: .failed(.unknownRequest)),
        IngestCall(requestId: 1, status: 200, body: "not json", expected: .failed(.invalidJson)),
        IngestCall(requestId: 1, status: 200, body: #"{"items": []}"#, expected: .failed(.notAProductPage))
    ])
    func eachIngestFailureMapsToItsOwnResult(call: IngestCall) throws {
        let core = try openedCore()
        let result = core.ingest(requestId: call.requestId, status: call.status, body: Data(call.body.utf8))

        #expect(result == call.expected)
    }

    @Test func afterARefreshTheCoreAsksForTheFirstPageAgainUnderANewId() throws {
        let core = try openedCore()
        _ = core.ingest(requestId: 1, status: 200, body: page(count: 20, total: 40))

        core.refresh()

        #expect(core.nextFetch() == FetchRequest(requestId: 3, url: "https://dummyjson.com/products?limit=20&skip=0"))
    }

    @Test func aStorageFailureInTheCoreReachesTheAppAsAFailedIngest() throws {
        let core = try openedCore()
        try execute("CREATE TRIGGER fail_insert BEFORE INSERT ON product BEGIN SELECT RAISE(ABORT, 'disk full'); END")

        #expect(core.ingest(requestId: 1, status: 200, body: page(count: 1)) == .failed(.storageFailed))
    }

    @Test func aStorageFailureInTheCoreReachesTheAppAsFailedStats() throws {
        let core = try openedCore()
        try execute("DROP TABLE product")

        #expect(core.stats() == .storageFailed)
    }

    @Test func aQueryReachesTheCoreAndItsPagesMapEverySummaryFieldAndTheCursor() throws {
        let core = try openedCore()
        _ = core.ingest(requestId: 1, status: 200, body: Data(Self.queryProducts.utf8))
        let query = Query(text: "red", category: "beauty", minPrice: 10, maxPrice: 20, sort: .priceDesc)

        let first = core.page(cursor: nil, size: 1, query: query)
        let second = core.page(cursor: 1, size: 1, query: query)

        #expect(first == .page(items: [ProductSummary(
            id: 1, title: "Red Lipstick", price: 12.99, discountedPrice: 12.99, rating: 4.5,
            thumbnail: "https://cdn.dummyjson.com/1.png")], nextCursor: 1))
        #expect(second == .page(items: [ProductSummary(
            id: 4, title: "Red Blush", price: 15, discountedPrice: 12, rating: 4,
            thumbnail: "https://cdn.dummyjson.com/4.png")], nextCursor: nil))
    }

    @Test func detailMapsEveryFieldOfAStoredProductAndAnUnknownIdIsNotFound() throws {
        let core = try openedCore()
        let body = """
            {"products": [{"id": 1, "title": "Mascara", "description": "Lash mascara", "category": "beauty",
              "brand": "Essence", "price": 10, "discountPercentage": 25, "rating": 4.5, "stock": 5,
              "thumbnail": "https://cdn.dummyjson.com/1.png", "tags": ["beauty", "mascara"]}]}
            """
        _ = core.ingest(requestId: 1, status: 200, body: Data(body.utf8))

        #expect(core.detail(id: 1) == .found(ProductDetail(
            id: 1, title: "Mascara", description: "Lash mascara", category: "beauty", brand: "Essence",
            price: 10, discountPercentage: 25, discountedPrice: 7.5, rating: 4.5, ratingBucket: .excellent,
            stock: 5, stockStatus: .lowStock, thumbnail: "https://cdn.dummyjson.com/1.png",
            tags: ["beauty", "mascara"])))
        #expect(core.detail(id: 2) == .notFound)
    }

    @Test func categoriesAreTheCoresSortedList() throws {
        let core = try openedCore()
        _ = core.ingest(requestId: 1, status: 200, body: Data(Self.queryProducts.utf8))

        #expect(core.categories() == .categories(["beauty", "fragrances"]))
    }

    /// Of these, only 1 and 4 have "red" in the title, are beauty, and cost 10 to 20 after the discount.
    private static let queryProducts = """
        {"products": [
          \(product(id: 1, title: "Red Lipstick", category: "beauty", price: 12.99, discount: 0, rating: 4.5)),
          \(product(id: 2, title: "Red Nail Polish", category: "beauty", price: 8.99, discount: 0, rating: 4.5)),
          \(product(id: 3, title: "Red Rose", category: "fragrances", price: 15, discount: 0, rating: 4.5)),
          \(product(id: 4, title: "Red Blush", category: "beauty", price: 15, discount: 20, rating: 4)),
          \(product(id: 5, title: "Eyeliner", category: "beauty", price: 14, discount: 0, rating: 4.5))
        ]}
        """

    // swiftlint:disable:next function_parameter_count
    private static func product(
        id: Int, title: String, category: String, price: Double, discount: Double, rating: Double
    ) -> String {
        """
        {"id": \(id), "title": "\(title)", "description": "d", "category": "\(category)", "price": \(price),
         "discountPercentage": \(discount), "rating": \(rating), "stock": 5,
         "thumbnail": "https://cdn.dummyjson.com/\(id).png", "tags": []}
        """
    }

    @Test func aStorageFailureInTheCoreReachesTheAppAsAFailedPage() throws {
        let core = try openedCore()
        try execute("DROP TABLE product")

        #expect(core.page(cursor: nil, size: 20, query: Query()) == .storageFailed)
    }

    @Test func aStorageFailureInTheCoreReachesTheAppAsAFailedDetail() throws {
        let core = try openedCore()
        try execute("DROP TABLE product")

        #expect(core.detail(id: 1) == .storageFailed)
    }

    @Test func aStorageFailureInTheCoreReachesTheAppAsFailedCategories() throws {
        let core = try openedCore()
        try execute("DROP TABLE product")

        #expect(core.categories() == .storageFailed)
    }

    @Test func openingACoreInADirectoryThatDoesNotExistReturnsNil() {
        let missing = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/core.db").path()

        #expect(RustSharedCore.open(.embedded, dbPath: missing, empty: false) == nil)
    }

    private func page(count: Int, total: Int? = nil) -> Data {
        ProductFixtures.page(count: count, seed: 7, skip: 0, total: total ?? count)
    }

    private func openedCore() throws -> RustSharedCore {
        try #require(RustSharedCore.open(.embedded, dbPath: dbPath, empty: false))
    }

    /// Breaks the core's database behind its back, the way a full disk or a corrupt file would.
    private func execute(_ sql: String) throws {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        let opened = sqlite3_open(dbPath, &database)
        guard opened == SQLITE_OK else { throw SQLiteError(code: opened) }
        let executed = sqlite3_exec(database, sql, nil, nil, nil)
        guard executed == SQLITE_OK else { throw SQLiteError(code: executed) }
    }
}

struct IngestCall: Sendable {
    let requestId: Int64
    let status: Int
    let body: String
    let expected: IngestResult
}

private struct SQLiteError: Error {
    let code: Int32
}
