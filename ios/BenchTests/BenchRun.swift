import Foundation

/// Times a workload and prints one `BENCH {json}` line per measurement, which `scripts/bench_collect.py
/// --platform ios` reads from xcodebuild's output.
enum BenchRun {
    static let repetitions = 30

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
