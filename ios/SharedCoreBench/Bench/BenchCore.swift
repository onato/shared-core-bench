/// A core the benchmarks run on.
enum BenchCore: String {
    case kmp, rust, lua

    /// The core `make bench` names in `BENCH_CORE`, KMP when it names none; nil for a name no core has, so a typo
    /// fails the run instead of measuring another core under the wrong label.
    init?(benchEnvironment environment: [String: String]) {
        self.init(rawValue: environment["BENCH_CORE"] ?? BenchCore.kmp.rawValue)
    }
}
