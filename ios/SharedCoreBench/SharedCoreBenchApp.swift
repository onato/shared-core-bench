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
            open: openCore,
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

/// Stops the app when a core can't open its database, until #528 decides what the app shows instead.
private func openCore(_ core: CoreKind, _ storage: StorageVariant, empty: Bool) -> SharedCore {
    guard let opened = AppCores(directory: .documentsDirectory).open(core, storage, empty: empty) else {
        fatalError("The \(core.label) core couldn't open its database")
    }
    return opened
}

/// Generated pages when launched with `-fixtureRecords N`, dummyjson otherwise.
private func fetcher(_ fixtures: FixtureFetcher?) -> (FetchRequest) async -> FetchResult {
    if let fixtures {
        return fixtures.fetch
    }
    return URLSessionFetcher(session: .shared).fetch
}
