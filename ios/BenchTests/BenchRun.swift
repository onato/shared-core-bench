import Foundation
@testable import SharedCoreBench
import XCTest

/// Times a workload and prints one `BENCH {json}` line per measurement, which `scripts/bench_collect.py
/// --platform ios` reads from xcodebuild's output.
enum BenchRun {
    static let repetitions = 30

    /// The variant `make bench` passes the run as `TEST_RUNNER_BENCH_STORAGE`.
    static func storage() throws -> StorageVariant {
        let environment = ProcessInfo.processInfo.environment
        let name = environment["BENCH_STORAGE"] ?? ""
        return try XCTUnwrap(StorageVariant(benchEnvironment: environment), "unknown BENCH_STORAGE \(name)")
    }

    /// The core `make bench` passes the run as `TEST_RUNNER_BENCH_CORE`.
    static func core() throws -> BenchCore {
        let environment = ProcessInfo.processInfo.environment
        let name = environment["BENCH_CORE"] ?? ""
        return try XCTUnwrap(BenchCore(benchEnvironment: environment), "unknown BENCH_CORE \(name)")
    }

    /// Opens the core `make bench` names on the storage it names, on an empty database at `dbPath` each call.
    static func open(dbPath: String) throws -> () -> SharedCore? {
        let core = try core()
        let storage = try storage()
        return {
            switch core {
            case .kmp: KmpSharedCore.open(storage, dbPath: dbPath, empty: true)
            case .rust: RustSharedCore.open(storage, dbPath: dbPath, empty: true)
            case .lua: LuaSharedCore.open(storage, dbPath: dbPath, empty: true)
            }
        }
    }

    static func nanoseconds(_ work: () -> Void) -> UInt64 {
        let start = DispatchTime.now().uptimeNanoseconds
        work()
        return DispatchTime.now().uptimeNanoseconds - start
    }

    /// The process's peak physical footprint since it started; nothing public resets it.
    static func peakFootprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return UInt64(info.ledger_phys_footprint_peak)
    }

    static func report(suite: String, workload: String, runsNs: [UInt64]) throws {
        let measurement = BenchMeasurement(
            suite: suite, workload: workload, device: BenchDevice.device, osVersion: BenchDevice.osVersion,
            simulator: BenchDevice.isSimulator, runsNs: runsNs, peakBytes: nil)
        let json = try JSONEncoder().encode(measurement)
        print("BENCH " + (String(bytes: json, encoding: .utf8) ?? ""))
    }

    static func report(workload: String, peakBytes: UInt64) throws {
        let measurement = BenchMeasurement(
            suite: "core", workload: workload, device: BenchDevice.device, osVersion: BenchDevice.osVersion,
            simulator: BenchDevice.isSimulator, runsNs: nil, peakBytes: peakBytes)
        let json = try JSONEncoder().encode(measurement)
        print("BENCH " + (String(bytes: json, encoding: .utf8) ?? ""))
    }
}

/// One `BENCH` line, in the keys `bench_collect.py` reads: a timing's runs or a peak, whichever is set.
private struct BenchMeasurement: Encodable {
    let suite, workload, device, osVersion: String
    let simulator: Bool
    let runsNs: [UInt64]?
    let peakBytes: UInt64?

    enum CodingKeys: String, CodingKey {
        case suite, workload, device, simulator
        case osVersion = "os"
        case runsNs = "runs_ns"
        case peakBytes = "peak_bytes"
    }
}
