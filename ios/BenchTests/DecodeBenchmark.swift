import Foundation
@testable import SharedCoreBench
import XCTest

/// SPEC.md benchmark 6; each name carries the number of products decoded.
final class DecodeBenchmark: XCTestCase {
    func testDecode100Products() throws {
        try benchmark(products: 100)
    }

    func testDecode1000Products() throws {
        try benchmark(products: 1_000)
    }

    func testDecode10000Products() throws {
        try benchmark(products: 10_000)
    }

    private func benchmark(products: Int) throws {
        let workload: DecodeWorkload = switch try BenchRun.core() {
        case .kmp: KmpDecodeWorkload(count: products, seed: 17)
        case .rust: RustDecodeWorkload(count: products, seed: 17)
        }
        XCTAssertEqual(workload.decode(), .ingested(accepted: products, rejected: 0))

        let runs = (0..<BenchRun.repetitions).map { _ in BenchRun.nanoseconds { _ = workload.decode() } }
        try BenchRun.report(suite: "core", workload: "decode\(products)Products", runsNs: runs)
    }
}
