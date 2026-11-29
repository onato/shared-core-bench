import Foundation

/// Benchmark 7: ingest one generated page of `count` products into a fresh database.
struct IngestWorkload {
    let storage: StorageVariant
    let dbPath: String
    private let body: Data

    init(storage: StorageVariant, dbPath: String, count: Int, seed: Int64) {
        self.storage = storage
        self.dbPath = dbPath
        body = ProductFixtures.page(count: count, seed: seed, skip: 0, total: count)
    }

    func freshCore() -> KmpSharedCore {
        KmpSharedCore.open(storage, dbPath: dbPath, empty: true)
    }

    func ingest(into core: SharedCore) -> IngestResult {
        core.ingest(requestId: 1, status: 200, body: body)
    }
}
