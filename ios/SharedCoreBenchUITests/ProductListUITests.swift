import XCTest

/// The product list in fixture mode, driven like Android's `ProductListDeviceTest`.
@MainActor
final class ProductListUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-fixtureRecords", "100", "-fixtureSeed", "7"]
        app.launch()
    }

    func testTheFirstPageOfFixtureProductsShows() {
        waitForFirstPage()
    }

    func testScrollingToTheEndLoadsEveryPage() {
        waitForFirstPage()
        XCTAssertTrue(scrollUntilShown(lastTitle), "product 100 never showed")
    }

    func testPullingToRefreshKeepsTheListAndReloadsIt() {
        waitForFirstPage()
        let lastUpdated = app.staticTexts["lastUpdated"]
        let beforeThePull = lastUpdated.label

        point(height: 0.3).press(forDuration: 0.1, thenDragTo: point(height: 0.9))

        let changed = NSPredicate(format: "label != %@", beforeThePull)
        let reloaded = expectation(for: changed, evaluatedWith: lastUpdated)
        XCTAssertEqual(XCTWaiter.wait(for: [reloaded], timeout: timeout), .completed, "still \(beforeThePull)")
        XCTAssertTrue(title(firstTitle).exists, "the list emptied on refresh")
    }

    private func waitForFirstPage() {
        XCTAssertTrue(title(firstTitle).waitForExistence(timeout: timeout), "\(firstTitle) never showed")
    }

    private func point(height: Double) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: height))
    }

    private func scrollUntilShown(_ text: String) -> Bool {
        for _ in 0..<maxSwipes {
            if title(text).exists { return true }
            app.swipeUp()
        }
        return title(text).exists
    }

    private func title(_ text: String) -> XCUIElement {
        app.staticTexts[text]
    }

    /// Products 1 and 100 for seed 7, from `ProductFixtures`; product 100 only arrives with the last page.
    private let firstTitle = "Product 51115168352422038"
    private let lastTitle = "Product 16309089497050970934"
    private let maxSwipes = 60
    private let timeout: TimeInterval = 10
}
