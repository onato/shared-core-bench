import Testing
@testable import SharedCoreBench

struct BenchCoreTests {
    @Test func benchmarksRunOnKmpWhenMakeBenchNamesNoCore() {
        #expect(BenchCore(benchEnvironment: [:]) == .kmp)
    }

    @Test func benchmarksRunOnTheCoreMakeBenchNames() {
        #expect(BenchCore(benchEnvironment: ["BENCH_CORE": "rust"]) == .rust)
    }

    @Test func benchmarksRunOnLuaWhenMakeBenchNamesIt() {
        #expect(BenchCore(benchEnvironment: ["BENCH_CORE": "lua"]) == .lua)
    }

    @Test func aCoreMakeBenchMisspellsIsRefusedRatherThanRunOnAnother() {
        #expect(BenchCore(benchEnvironment: ["BENCH_CORE": "rsut"]) == nil)
    }
}
