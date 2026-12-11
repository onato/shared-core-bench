import Foundation
@testable import SharedCoreBench
import XCTest

/// SPEC.md benchmarks 8 and 9 on a database of `rows` products; each name carries that row count.
final class CatalogueBenchmark: XCTestCase {
    private static let rows = 10_000
    private static let pageSize = 20
    // Generated titles are "Product <random number>", so this keeps those whose number starts with 1.
    private static let search = Query(text: "Product 1")

    private func makeWorkload() throws -> CatalogueWorkload {
        let storage = try BenchRun.storage()
        let dbPath = FileManager.default.temporaryDirectory.appending(path: "catalogue-bench.db").path()
        return CatalogueWorkload(rows: Self.rows, seed: 17, pageSize: Self.pageSize) {
            KmpSharedCore.open(storage, dbPath: dbPath, empty: true)
        }
    }

    func testPage10000RowsBy20() throws {
        let workload = try makeWorkload()
        XCTAssertEqual(workload.pageThrough(Query()).count, Self.rows)
        try benchmark("page10000RowsBy20") { _ = workload.pageThrough(Query()) }
    }

    func testPage10000RowsBy20WithSearch() throws {
        let workload = try makeWorkload()
        let matches = workload.pageThrough(Self.search)
        XCTAssertFalse(matches.isEmpty)
        XCTAssertEqual(Set(matches).count, matches.count)
        try benchmark("page10000RowsBy20WithSearch") { _ = workload.pageThrough(Self.search) }
    }

    func testSearch10000Rows() throws {
        let workload = try makeWorkload()
        XCTAssertEqual(workload.firstPage(Self.search).count, Self.pageSize)
        try benchmark("search10000Rows") { _ = workload.firstPage(Self.search) }
    }

    private func benchmark(_ name: String, run: () -> Void) throws {
        let runs = (0..<BenchRun.repetitions).map { _ in BenchRun.nanoseconds(run) }
        try BenchRun.report(suite: "core", workload: name, runsNs: runs)
    }
}
