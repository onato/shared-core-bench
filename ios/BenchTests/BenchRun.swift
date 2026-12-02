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

    static func nanoseconds(_ work: () -> Void) -> UInt64 {
        let start = DispatchTime.now().uptimeNanoseconds
        work()
        return DispatchTime.now().uptimeNanoseconds - start
    }

    static func report(suite: String, workload: String, runsNs: [UInt64]) throws {
        let measurement = BenchMeasurement(
            suite: suite, workload: workload, device: device, osVersion: osVersion, simulator: isSimulator,
            runsNs: runsNs)
        let json = try JSONEncoder().encode(measurement)
        print("BENCH " + (String(bytes: json, encoding: .utf8) ?? ""))
    }

    /// Prints the device as one `BENCH-CONTEXT {json}` line; `bench_collect.py` labels the `measured` lines XCTest
    /// prints for BenchUITests with it.
    static func reportContext() throws {
        let context = BenchContext(device: device, osVersion: osVersion, simulator: isSimulator)
        print("BENCH-CONTEXT " + (String(bytes: try JSONEncoder().encode(context), encoding: .utf8) ?? ""))
    }

    /// The model identifier, such as `iPhone17,1`; a simulator reports the model it simulates.
    private static var device: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: system.machine) { String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8) ?? "" }
    }

    private static var osVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "iOS \(version.majorVersion).\(version.minorVersion)"
    }

    private static var isSimulator: Bool {
        #if targetEnvironment(simulator)
            true
        #else
            false
        #endif
    }
}

/// One `BENCH` line, in the keys `bench_collect.py` reads.
private struct BenchMeasurement: Encodable {
    let suite, workload, device, osVersion: String
    let simulator: Bool
    let runsNs: [UInt64]

    enum CodingKeys: String, CodingKey {
        case suite, workload, device, simulator
        case osVersion = "os"
        case runsNs = "runs_ns"
    }
}

private struct BenchContext: Encodable {
    let device, osVersion: String
    let simulator: Bool

    enum CodingKeys: String, CodingKey {
        case device, simulator
        case osVersion = "os"
    }
}
