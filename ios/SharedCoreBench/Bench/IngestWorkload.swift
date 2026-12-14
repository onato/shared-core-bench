import Foundation

/// Benchmark 7: ingest one generated page of `count` products into the fresh database `open` gives.
struct IngestWorkload {
    private let body: Data
    private let open: () -> SharedCore?

    /// `open` returns a core on an empty database each time it is called, or nil when the core can't open one.
    init(count: Int, seed: Int64, open: @escaping () -> SharedCore?) {
        body = ProductFixtures.page(count: count, seed: seed, skip: 0, total: count)
        self.open = open
    }

    func freshCore() -> SharedCore? {
        open()
    }

    func ingest(into core: SharedCore) -> IngestResult {
        core.ingest(requestId: 1, status: 200, body: body)
    }
}
