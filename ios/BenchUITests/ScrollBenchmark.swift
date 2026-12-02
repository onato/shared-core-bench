import XCTest

/// Workload 11: swipe through the whole list from an empty cache, timing every deceleration, paging included.
final class ScrollBenchmark: AppBenchmark {
    private let maxSwipes = 300

    func testScroll1000Products() {
        measure(metrics: [XCTOSSignpostMetric.scrollDecelerationMetric], options: measureOptions(.manuallyStart)) {
            launch(emptyCache: true)
            startMeasuring()
            XCTAssertTrue(scrolledToTheEnd(), "the list never stopped moving")
        }
    }

    /// The list has ended once a swipe leaves the last title where it was and no page is loading.
    private func scrolledToTheEnd() -> Bool {
        var lastShown = ""
        for _ in 0..<maxSwipes {
            app.swipeUp(velocity: .fast)
            let titles = app.staticTexts.matching(productTitle)
            let shown = titles.element(boundBy: titles.count - 1).label
            if shown == lastShown, !app.activityIndicators.firstMatch.exists { return true }
            lastShown = shown
        }
        return false
    }
}
