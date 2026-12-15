import Testing
@testable import SharedCoreBench

struct AppBenchLaunchTests {
    @Test func theAppLaunchesOnTheCoreMakeBenchNames() throws {
        let launch = try AppBenchLaunch(benchEnvironment: ["BENCH_CORE": "rust"])

        #expect(
            launch.arguments(records: 1000, emptyCache: true)
                == ["-fixtureRecords", "1000", "-emptyCache", "YES", "-core", "rust"])
    }

    @Test func aRunThatNamesNoCoreFailsSayingHowToNameOne() {
        let error = #expect(throws: (any Error).self) {
            try AppBenchLaunch(benchEnvironment: [:])
        }

        let message =
            "set TEST_RUNNER_BENCH_CORE to kmp, rust or lua: without it the app opens the core its Settings hold"
        #expect(error.map { "\($0)" } == message)
    }

    @Test func aCoreNameNoCoreHasFailsTheRunRatherThanMeasureAnother() {
        let error = #expect(throws: (any Error).self) {
            try AppBenchLaunch(benchEnvironment: ["BENCH_CORE": "rsut"])
        }

        #expect(error.map { "\($0)" } == "TEST_RUNNER_BENCH_CORE=rsut names no core: set it to kmp, rust or lua")
    }
}
