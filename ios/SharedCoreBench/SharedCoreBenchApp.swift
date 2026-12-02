import os
import SwiftUI

@main
struct SharedCoreBenchApp: App {
    @State private var model: AppModel

    /// `BenchUITests` times a cold start to the first page by the `firstPage` interval.
    init() {
        let signposter = OSSignposter(subsystem: "bench.ios.SharedCoreBench", category: "launch")
        let firstPage = signposter.beginInterval("firstPage")
        let fixtures = FixtureFetcher(launchArguments: .standard)
        model = AppModel(
            settings: AppSettings(defaults: .standard),
            open: { KmpSharedCore.open($0, dbPath: dbPath, empty: $1) },
            fetch: fetcher(fixtures),
            now: fixtures == nil ? Date.init : FixtureClock(startingAt: Date()).now,
            onFirstPage: { signposter.endInterval("firstPage", firstPage) }
        )
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}

private let dbPath = URL.documentsDirectory.appending(path: "products.db").path()

/// Generated pages when launched with `-fixtureRecords N`, dummyjson otherwise.
private func fetcher(_ fixtures: FixtureFetcher?) -> (FetchRequest) async -> FetchResult {
    if let fixtures {
        return fixtures.fetch
    }
    return URLSessionFetcher(session: .shared).fetch
}
