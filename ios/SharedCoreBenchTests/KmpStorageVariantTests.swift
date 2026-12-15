import Foundation
import Testing
@testable import SharedCoreBench

final class KmpStorageVariantTests {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()

    deinit {
        try? FileManager.default.removeItem(atPath: dbPath)
    }

    @Test(arguments: StorageVariant.allCases)
    func eachVariantKeepsWhatItStoredUntilItIsOpenedEmpty(_ storage: StorageVariant) throws {
        storeOneProduct(try #require(KmpSharedCore.open(storage, dbPath: dbPath, empty: false)))

        let reopened = KmpSharedCore.open(storage, dbPath: dbPath, empty: false)?.stats()
        let emptied = KmpSharedCore.open(storage, dbPath: dbPath, empty: true)?.stats()

        #expect(reopened == .stats(CoreStats(productCount: 1, deletedCount: 0)))
        #expect(emptied == .stats(CoreStats(productCount: 0, deletedCount: 0)))
    }

    private func storeOneProduct(_ core: KmpSharedCore) {
        let body = """
            {"products": [{"id": 1, "title": "Mascara", "description": "Lash mascara", "category": "beauty",
              "brand": "Essence", "price": 9.99, "discountPercentage": 7.5, "rating": 4.5, "stock": 5,
              "thumbnail": "https://cdn.dummyjson.com/1.png", "tags": ["beauty"]}]}
            """
        let request = core.nextFetch()!
        #expect(core.ingest(requestId: request.requestId, status: 200, body: Data(body.utf8)) == .ingested(
            accepted: 1, rejected: 0))
    }
}
