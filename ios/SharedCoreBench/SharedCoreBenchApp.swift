import SwiftUI

@main
struct SharedCoreBenchApp: App {
    @State private var model = AppModel(
        settings: AppSettings(defaults: .standard),
        open: { KmpSharedCore.open($0, dbPath: dbPath, empty: $1) },
        fetch: URLSessionFetcher(session: .shared).fetch
    )

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}

private let dbPath = URL.documentsDirectory.appending(path: "products.db").path()
