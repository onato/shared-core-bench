import Foundation
@testable import SharedCoreBench
import XCTest

/// SPEC.md boundary micro-benchmarks 1–5 through the bridge of the core `BENCH_CORE` names: K/N → Objective-C,
/// UniFFI's Swift bindings or the Lua C API. Each name ends in the workload's size.
final class BoundaryBenchmark: XCTestCase {
    private static let kibibyte = 1_024

    func testNoOp100000Calls() throws {
        try benchmark("noOp100000Calls", size: 100_000) { $0.noOpCalls() }
    }

    func testStringRoundTrip16Bytes() throws {
        try benchmark("stringRoundTrip16Bytes", size: 16) { stringLength($0) }
    }

    func testStringRoundTrip1024Bytes() throws {
        try benchmark("stringRoundTrip1024Bytes", size: Self.kibibyte) { stringLength($0) }
    }

    func testStringRoundTrip102400Bytes() throws {
        try benchmark("stringRoundTrip102400Bytes", size: 100 * Self.kibibyte) { stringLength($0) }
    }

    func testBytesIn1024Bytes() throws {
        try benchmark("bytesIn1024Bytes", size: Self.kibibyte) { $0.bytesIn() }
    }

    func testBytesIn102400Bytes() throws {
        try benchmark("bytesIn102400Bytes", size: 100 * Self.kibibyte) { $0.bytesIn() }
    }

    func testBytesIn1048576Bytes() throws {
        try benchmark("bytesIn1048576Bytes", size: Self.kibibyte * Self.kibibyte) { $0.bytesIn() }
    }

    func testRecords20() throws {
        try benchmark("records20", size: 20) { $0.records() }
    }

    func testRecords200() throws {
        try benchmark("records200", size: 200) { $0.records() }
    }

    func testRecords2000() throws {
        try benchmark("records2000", size: 2_000) { $0.records() }
    }

    func testCallback10000Calls() throws {
        try benchmark("callback10000Calls", size: 10_000) { $0.callbacks() }
    }

    /// KMP's echo comes back as a bridged `NSString`, whose `length` is O(1); `utf8.count` would walk all 100 KB
    /// inside the timing. Rust's and Lua's come back as native ASCII `String`s, whose `length` is O(1) as well.
    private func stringLength(_ workload: BoundaryWorkload) -> Int {
        (workload.stringRoundTrip() as NSString).length
    }

    /// Checks the workload returns `size` once at full size, then times it.
    private func benchmark(_ name: String, size: Int, run: (BoundaryWorkload) -> Int) throws {
        let workload: BoundaryWorkload = switch try BenchRun.core() {
        case .kmp: KmpBoundaryWorkload(size: size)
        case .rust: RustBoundaryWorkload(size: size)
        case .lua: LuaBoundaryWorkload(size: size)
        }
        XCTAssertEqual(run(workload), size)

        let runs = (0..<BenchRun.repetitions).map { _ in BenchRun.nanoseconds { _ = run(workload) } }
        try BenchRun.report(suite: "boundary", workload: name, runsNs: runs)
    }
}
