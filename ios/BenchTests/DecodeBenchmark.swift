import Foundation
@testable import SharedCoreBench
import XCTest

/// SPEC.md benchmark 6; each name carries the number of products decoded. The Lua core's lua-cjson row shares its
/// name with the other cores' rows, and its dkjson row ends in `Dkjson`.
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
        let name = "decode\(products)Products"
        switch try BenchRun.core() {
        case .kmp: try benchmark(name, products: products, KmpDecodeWorkload(count: products, seed: 17))
        case .rust: try benchmark(name, products: products, RustDecodeWorkload(count: products, seed: 17))
        case .lua:
            let cjson = LuaDecodeWorkload(count: products, seed: 17, decoder: .cjson)
            try benchmark(name, products: products, cjson)
            let dkjson = LuaDecodeWorkload(count: products, seed: 17, decoder: .dkjson)
            try benchmark(name + "Dkjson", products: products, dkjson)
        }
    }

    /// Checks the workload decodes every product once, then times it.
    private func benchmark(_ name: String, products: Int, _ workload: DecodeWorkload) throws {
        XCTAssertEqual(workload.decode(), .ingested(accepted: products, rejected: 0))

        let runs = (0..<BenchRun.repetitions).map { _ in BenchRun.nanoseconds { _ = workload.decode() } }
        try BenchRun.report(suite: "core", workload: name, runsNs: runs)
    }
}
