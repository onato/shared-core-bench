import Foundation
import Testing
@testable import SharedCoreBench

final class IngestWorkloadTests {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()

    deinit {
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: dbPath + suffix) }
    }

    @Test func theIngestWorkloadStoresEveryProductOfItsFixturePage() throws {
        let workload = IngestWorkload(count: 10, seed: 17) { [dbPath] in
            KmpSharedCore.open(.embedded, dbPath: dbPath, empty: true)
        }
        let core = try #require(workload.freshCore())

        #expect(workload.ingest(into: core) == .ingested(accepted: 10, rejected: 0))
        #expect(core.stats() == .stats(CoreStats(productCount: 10, deletedCount: 0)))
    }

    @Test func onRustBatchedTheIngestWorkloadStoresEveryProductAndItsCoreCountsThem() throws {
        let workload = IngestWorkload(count: 10, seed: 17) { [dbPath] in
            RustSharedCore.open(.batched, dbPath: dbPath, empty: true)
        }
        let core = try #require(workload.freshCore())

        #expect(workload.ingest(into: core) == .ingested(accepted: 10, rejected: 0))
        #expect(core.stats() == .stats(CoreStats(productCount: 10, deletedCount: 0)))
    }
}
