/// How `BenchUITests` launches the app: in fixture mode, on the core `make bench` names in `BENCH_CORE`.
/// BenchUITests compiles this file and `BenchCore.swift` in, as it can't link the app's types: they may use Swift's
/// standard library only.
struct AppBenchLaunch {
    let core: BenchCore

    init(benchEnvironment environment: [String: String]) throws {
        guard let name = environment["BENCH_CORE"] else { throw NoCoreNamed() }
        guard let core = BenchCore(rawValue: name) else { throw UnknownCore(name: name) }
        self.core = core
    }

    func arguments(records: Int, emptyCache: Bool) -> [String] {
        ["-fixtureRecords", "\(records)", "-emptyCache", emptyCache ? "YES" : "NO", "-core", core.rawValue]
    }
}

/// No default core: a run that measured one the environment didn't name would be labelled with a guess.
private struct NoCoreNamed: Error, CustomStringConvertible {
    let description =
        "set TEST_RUNNER_BENCH_CORE to kmp, rust or lua: without it the app opens the core its Settings hold"
}

/// The app would open KMP on a name it doesn't know, and the rows would carry the typo's label.
private struct UnknownCore: Error, CustomStringConvertible {
    let name: String
    var description: String { "TEST_RUNNER_BENCH_CORE=\(name) names no core: set it to kmp, rust or lua" }
}
