import Foundation
@testable import SharedCoreBench
import XCTest

/// SPEC.md benchmark 7; each name carries the number of products ingested.
final class IngestBenchmark: XCTestCase {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "ingest-bench.db").path()

    func testIngest100Products() throws {
        try benchmark(products: 100)
    }

    func testIngest1000Products() throws {
        try benchmark(products: 1_000)
    }

    func testIngest10000Products() throws {
        try benchmark(products: 10_000)
    }

    private func benchmark(products: Int) throws {
        let storage = try BenchRun.storage()
        let workload = IngestWorkload(count: products, seed: 17) { [dbPath] in
            KmpSharedCore.open(storage, dbPath: dbPath, empty: true)
        }
        XCTAssertEqual(workload.ingest(into: workload.freshCore()), .ingested(accepted: products, rejected: 0))

        let runs = (0..<BenchRun.repetitions).map { _ in
            let core = workload.freshCore()
            return BenchRun.nanoseconds { _ = workload.ingest(into: core) }
        }
        try BenchRun.report(suite: "core", workload: "ingest\(products)Products", runsNs: runs)
    }
}
