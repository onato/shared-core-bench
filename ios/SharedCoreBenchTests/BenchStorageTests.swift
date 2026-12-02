import Testing
@testable import SharedCoreBench

struct BenchStorageTests {
    @Test func benchmarksRunEmbeddedWhenMakeBenchNamesNoStorage() {
        #expect(StorageVariant(benchEnvironment: [:]) == .embedded)
    }

    @Test func benchmarksRunOnTheStorageMakeBenchNames() {
        #expect(StorageVariant(benchEnvironment: ["BENCH_STORAGE": "chatty"]) == .chatty)
    }

    @Test func aStorageMakeBenchMisspellsIsRefusedRatherThanRunEmbedded() {
        #expect(StorageVariant(benchEnvironment: ["BENCH_STORAGE": "chaty"]) == nil)
    }
}
