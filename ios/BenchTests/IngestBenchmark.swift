import Foundation
@testable import SharedCoreBench
import XCTest

/// SPEC.md benchmark 7; each name ends in the number of products ingested.
final class IngestBenchmark: XCTestCase {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "ingest-bench.db").path()

    func testIngest1000Products() throws {
        let workload = IngestWorkload(storage: .embedded, dbPath: dbPath, count: 1_000, seed: 17)
        XCTAssertEqual(workload.ingest(into: workload.freshCore()), .ingested(accepted: 1_000, rejected: 0))

        let runs = (0..<BenchRun.repetitions).map { _ in
            let core = workload.freshCore()
            return BenchRun.nanoseconds { _ = workload.ingest(into: core) }
        }
        try BenchRun.report(suite: "core", workload: "ingest1000Products", runsNs: runs)
    }
}
