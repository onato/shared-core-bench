import Foundation
import Testing
@testable import SharedCoreBench

/// Launch arguments land in `UserDefaults`' argument domain, so a suite holding the same keys stands in for them.
@MainActor
final class FixtureModeTests {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()
    private let suite = UUID().uuidString

    deinit {
        try? FileManager.default.removeItem(atPath: dbPath)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    @Test func launchedWith100FixtureRecordsTheAppPagesThrough100ProductsAndThenStops() async throws {
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.set(100, forKey: "fixtureRecords")
        defaults.set(7, forKey: "fixtureSeed")
        let fetcher = try #require(FixtureFetcher(launchArguments: defaults))
        let core = try #require(KmpSharedCore.create(dbPath: dbPath))
        let model = ProductListModel(core: core, fetch: fetcher.fetch, pageSize: 20, now: Date.init)

        for _ in 0..<6 {
            await model.loadMore()
        }

        #expect(model.failure == nil)
        #expect(model.products.map(\.id) == Array(1...100))
        #expect(model.endReached == true)
    }

    @Test func theFixtureClockReadsASecondLaterEachTime() {
        let clock = FixtureClock(startingAt: Date(timeIntervalSince1970: 1_000))

        let reads = [clock.now(), clock.now(), clock.now()]

        #expect(reads == [1_000, 1_001, 1_002].map(Date.init(timeIntervalSince1970:)))
    }
}
