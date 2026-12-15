import Foundation
import Testing
@testable import SharedCoreBench

/// The app ends its cold-start signpost interval on `onFirstPage`, so it must fire once, when the first page shows.
@MainActor
struct FirstPageTests {
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!

    @Test func theFirstPageIsReportedOnceThoughARefreshLoadsItAgain() async {
        var reports = 0
        let model = AppModel(
            settings: AppSettings(defaults: defaults),
            open: { _, _, _ in FakeSharedCore(stored: [summary(id: 1, title: "Essence Mascara", price: 9.99)]) },
            fetch: { _ in .networkError(reason: "offline") },
            now: Date.init,
            onFirstPage: { reports += 1 }
        )

        await model.list?.loadMore()
        let afterTheFirstPage = reports
        await model.list?.refresh()

        #expect(afterTheFirstPage == 1)
        #expect(reports == 1)
    }
}
