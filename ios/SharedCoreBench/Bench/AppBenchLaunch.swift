/// How `BenchUITests` launches the app: in fixture mode, on the core `make bench` names in `BENCH_CORE`.
/// BenchUITests compiles this file in, as it can't link the app's types: it may use Swift's standard library only.
struct AppBenchLaunch {
    let core: String

    init(benchEnvironment environment: [String: String]) throws {
        guard let core = environment["BENCH_CORE"] else { throw NoCoreNamed() }
        self.core = core
    }

    func arguments(records: Int, emptyCache: Bool) -> [String] {
        ["-fixtureRecords", "\(records)", "-emptyCache", emptyCache ? "YES" : "NO", "-core", core]
    }
}

/// No default core: a run that measured one the environment didn't name would be labelled with a guess.
private struct NoCoreNamed: Error, CustomStringConvertible {
    let description = "set TEST_RUNNER_BENCH_CORE to kmp or rust: without it the app opens the core its Settings hold"
}
