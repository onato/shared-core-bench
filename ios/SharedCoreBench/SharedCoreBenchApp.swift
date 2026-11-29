import SwiftUI

@main
struct SharedCoreBenchApp: App {
    @State private var model = AppModel(
        settings: AppSettings(defaults: .standard),
        open: { KmpSharedCore.open($0, dbPath: dbPath, empty: $1) },
        fetch: fetcher()
    )

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}

private let dbPath = URL.documentsDirectory.appending(path: "products.db").path()

/// Generated pages when launched with `-fixtureRecords N`, dummyjson otherwise.
private func fetcher() -> (FetchRequest) async -> FetchResult {
    if let fixtures = FixtureFetcher(launchArguments: .standard) {
        return fixtures.fetch
    }
    return URLSessionFetcher(session: .shared).fetch
}
