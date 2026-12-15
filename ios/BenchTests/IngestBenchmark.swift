import Foundation
@testable import SharedCoreBench
import XCTest

/// SPEC.md benchmark 7; each name carries the number of products ingested.
final class IngestBenchmark: XCTestCase {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "ingest-bench.db").path()

    func testTheNamedCoreCountsEveryProductOfATinyPage() throws {
        let workload = try IngestWorkload(count: 10, seed: 17, open: BenchRun.open(dbPath: dbPath))
        let core = try XCTUnwrap(workload.freshCore())

        XCTAssertEqual(workload.ingest(into: core), .ingested(accepted: 10, rejected: 0))
        XCTAssertEqual(core.stats(), .stats(CoreStats(productCount: 10, deletedCount: 0)))
    }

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
        let workload = try IngestWorkload(count: products, seed: 17, open: BenchRun.open(dbPath: dbPath))
        XCTAssertEqual(
            workload.ingest(into: try XCTUnwrap(workload.freshCore())), .ingested(accepted: products, rejected: 0))

        let runs = try (0..<BenchRun.repetitions).map { _ in
            let core = try XCTUnwrap(workload.freshCore())
            return BenchRun.nanoseconds { _ = workload.ingest(into: core) }
        }
        try BenchRun.report(suite: "core", workload: "ingest\(products)Products", runsNs: runs)
    }
}
