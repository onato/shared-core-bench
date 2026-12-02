import XCTest

/// Workload 10: cold start to the first page, which the app marks by ending its `firstPage` signpost interval.
final class StartupBenchmark: AppBenchmark {
    private lazy var metrics: [XCTMetric] = [XCTApplicationLaunchMetric(waitUntilResponsive: true), firstPage]

    func testColdStartFromCache1000Products() {
        launch(emptyCache: true)
        measure(metrics: metrics, options: measureOptions()) {
            launch(emptyCache: false)
        }
    }

    func testColdStartEmptyCache1000Products() {
        measure(metrics: metrics, options: measureOptions()) {
            launch(emptyCache: true)
        }
    }
}
