import Foundation

/// The device a benchmark runs on. BenchUITests compiles this file without BenchRun.swift: a UI-testing bundle
/// isn't hosted in the app, so it can't link the app's types, and nothing here may use them.
enum BenchDevice {
    /// Prints the device as one `BENCH-CONTEXT {json}` line; `bench_collect.py` labels the `measured` lines XCTest
    /// prints for BenchUITests with it.
    static func reportContext() throws {
        let context = BenchContext(device: device, osVersion: osVersion, simulator: isSimulator)
        print("BENCH-CONTEXT " + (String(bytes: try JSONEncoder().encode(context), encoding: .utf8) ?? ""))
    }

    /// The model identifier, such as `iPhone17,1`; a simulator reports the model it simulates.
    static var device: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: system.machine) { String(bytes: $0.prefix { $0 != 0 }, encoding: .utf8) ?? "" }
    }

    static var osVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "iOS \(version.majorVersion).\(version.minorVersion)"
    }

    static var isSimulator: Bool {
        #if targetEnvironment(simulator)
            true
        #else
            false
        #endif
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
