import XCTest

/// SPEC.md benchmarks 10–11 drive the Release app in fixture mode, as Android's Macrobenchmark does (#204),
/// and are named like its tests so the table lines the two platforms up.
@MainActor
class AppBenchmark: XCTestCase {
    static let records = 1000
    let iterations = 5
    let firstPage = XCTOSSignpostMetric(subsystem: "bench.ios.SharedCoreBench", category: "launch", name: "firstPage")
    let app = XCUIApplication()
    /// Fixture titles are "Product <n>"; the "Products" header doesn't match.
    let productTitle = NSPredicate(format: "label MATCHES 'Product [0-9]+'")
    private var benchLaunch: AppBenchLaunch!

    override class func setUp() {
        super.setUp()
        // XCTest's `measured` lines don't say which device they came from.
        try? BenchDevice.reportContext()
    }

    override func setUp() async throws {
        benchLaunch = try AppBenchLaunch(benchEnvironment: ProcessInfo.processInfo.environment)
    }

    func launch(emptyCache: Bool) {
        app.launchArguments = benchLaunch.arguments(records: Self.records, emptyCache: emptyCache)
        app.launch()
        waitForFirstPage()
    }

    func measureOptions(_ invocation: XCTMeasureOptions.InvocationOptions = []) -> XCTMeasureOptions {
        let options = XCTMeasureOptions()
        options.iterationCount = iterations
        options.invocationOptions = invocation
        return options
    }

    private func waitForFirstPage() {
        let product = app.staticTexts.matching(productTitle).firstMatch
        XCTAssertTrue(product.waitForExistence(timeout: 30), "no product showed")
    }
}
