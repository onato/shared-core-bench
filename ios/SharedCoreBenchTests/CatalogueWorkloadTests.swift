import Foundation
import Testing
@testable import SharedCoreBench

final class CatalogueWorkloadTests {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()
    private lazy var workload = CatalogueWorkload(rows: 5, seed: 1, pageSize: 2) { [dbPath] in
        KmpSharedCore.open(.embedded, dbPath: dbPath, empty: true)
    }

    deinit {
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: dbPath + suffix) }
    }

    @Test func pagingWithoutAFilterVisitsEveryRowOnceInIdOrder() {
        #expect(workload.pageThrough(Query()) == [1, 2, 3, 4, 5])
    }

    @Test func aSearchReadsOnlyTheFirstPage() {
        #expect(workload.firstPage(Query(text: "Product")) == [1, 2])
    }
}
