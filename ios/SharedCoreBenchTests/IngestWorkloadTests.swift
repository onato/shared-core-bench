import Foundation
import Testing
@testable import SharedCoreBench

final class IngestWorkloadTests {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()

    deinit {
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: dbPath + suffix) }
    }

    @Test func theIngestWorkloadStoresEveryProductOfItsFixturePage() {
        let workload = IngestWorkload(storage: .embedded, dbPath: dbPath, count: 10, seed: 17)
        let core = workload.freshCore()

        #expect(workload.ingest(into: core) == .ingested(accepted: 10, rejected: 0))
        #expect(core.stats() == .stats(CoreStats(productCount: 10, deletedCount: 0)))
    }
}
