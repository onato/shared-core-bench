import Foundation

/// Answers every request with a generated product page instead of calling the network, like Android's
/// `fixtureClient`.
struct FixtureFetcher {
    let records: Int
    let seed: Int64

    /// Fixture mode is on when the app is launched with `-fixtureRecords N` (N > 0) and, optionally,
    /// `-fixtureSeed S`.
    init?(launchArguments defaults: UserDefaults) {
        records = defaults.integer(forKey: "fixtureRecords")
        guard records > 0 else { return nil }
        seed = Int64(defaults.integer(forKey: "fixtureSeed"))
    }

    func fetch(_ request: FetchRequest) async -> FetchResult {
        // The core builds every URL with `limit` and `skip`, so a missing one is a core bug.
        let query = URLComponents(string: request.url)!.queryItems!
        func value(_ name: String) -> Int { Int(query.first { $0.name == name }!.value!)! }
        let skip = value("skip")
        let count = min(value("limit"), records - skip)
        return .response(status: 200, body: ProductFixtures.page(count: count, seed: seed, skip: skip, total: records))
    }
}
