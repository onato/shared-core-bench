import Foundation
@testable import SharedCoreBench
import XCTest

/// SPEC.md benchmark 7's peak memory. `make bench` runs it alone, in a process of its own, because the peak it reads
/// spans the process's life.
final class PeakMemoryBenchmark: XCTestCase {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "peak-memory-bench.db").path()

    func testIngest10000Products() throws {
        let workload = try IngestWorkload(count: 10_000, seed: 17, open: BenchRun.open(dbPath: dbPath))
        let core = try XCTUnwrap(workload.freshCore())
        let beforeIngest = BenchRun.peakFootprintBytes()

        XCTAssertEqual(workload.ingest(into: core), .ingested(accepted: 10_000, rejected: 0))

        let peak = BenchRun.peakFootprintBytes()
        XCTAssertGreaterThan(peak, beforeIngest, "the ingest didn't raise the process's peak, so it isn't the ingest's")
        try BenchRun.report(workload: "ingest10000Products", peakBytes: peak)
    }
}
