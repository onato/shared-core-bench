import Foundation
import SwiftUI
import Testing
import ViewInspector
@testable import SharedCoreBench

/// The core picker on the real cores, each on its own database in a temporary directory.
@MainActor
final class CorePickerTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    private let suite = UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private lazy var cores = AppCores(directory: directory)
    private lazy var fixtures = FixtureFetcher(records: 100, seed: 7, in: defaults)

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
        UserDefaults().removePersistentDomain(forName: suite)
    }

    @Test func choosingRustOpensARustCoreOnAnEmptyDatabaseAndTheListLoadsItsFirstPageFromTheFetcher() async throws {
        await storeFirstPage(try #require(cores.open(.rust, .embedded, empty: false)))
        var opened: [SharedCore] = []
        let model = model { opened.append($0) }
        let view = RootView(model: model)

        try view.inspect().find(button: "Settings").tap()
        try view.inspect().find(button: "Rust (UniFFI)").tap()
        let statsOnOpening = opened.last?.stats()
        await model.list.loadMore()

        #expect(opened.map { "\(type(of: $0))" } == ["KmpSharedCore", "RustSharedCore"])
        #expect(statsOnOpening == .stats(CoreStats(productCount: 0, deletedCount: 0)))
        #expect(model.list.products.first?.title == "Product 51115168352422038")
        #expect(model.list.products.count == 20)
        #expect(try view.inspect().find(text: "Core: Rust (UniFFI)").string() == "Core: Rust (UniFFI)")
        #expect(AppSettings(defaults: defaults).core == .rust)
    }

    @Test func choosingKmpAgainReturnsToAnEmptyKmpDatabaseAndLeavesRustsAlone() async throws {
        var opened: [SharedCore] = []
        let model = model { opened.append($0) }
        let view = RootView(model: model)
        try view.inspect().find(button: "Settings").tap()
        try view.inspect().find(button: "Rust (UniFFI)").tap()
        await model.list.loadMore()

        try view.inspect().find(button: "KMP").tap()

        #expect(opened.map { "\(type(of: $0))" } == ["KmpSharedCore", "RustSharedCore", "KmpSharedCore"])
        #expect(opened.last?.stats() == .stats(CoreStats(productCount: 0, deletedCount: 0)))
        // The list fetches until its first page has a next cursor, so it stored two pages.
        let rust = try #require(cores.open(.rust, .embedded, empty: false))
        #expect(rust.stats() == .stats(CoreStats(productCount: 40, deletedCount: 0)))
        #expect(try view.inspect().find(text: "Core: KMP").string() == "Core: KMP")
    }

    private func model(onOpen: @escaping (SharedCore) -> Void) -> AppModel {
        let cores = cores
        return AppModel(
            settings: AppSettings(defaults: defaults),
            open: { core, storage, empty in
                let opened = cores.open(core, storage, empty: empty)!
                onOpen(opened)
                return opened
            },
            fetch: fixtures.fetch,
            now: Date.init
        )
    }

    private func storeFirstPage(_ core: SharedCore) async {
        let request = core.nextFetch()!
        guard case let .response(status, body) = await fixtures.fetch(request) else { return }
        _ = core.ingest(requestId: request.requestId, status: status, body: body)
    }
}

private extension FixtureFetcher {
    init(records: Int, seed: Int64, in defaults: UserDefaults) {
        defaults.set(records, forKey: "fixtureRecords")
        defaults.set(seed, forKey: "fixtureSeed")
        self.init(launchArguments: defaults)!
    }
}
