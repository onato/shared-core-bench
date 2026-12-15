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

    @Test(arguments: zip([CoreKind.rust, .lua], ["RustSharedCore", "LuaSharedCore"]))
    func choosingACoreOpensItOnAnEmptyDatabaseAndTheListLoadsItsFirstPageFromTheFetcher(
        core: CoreKind, type: String
    ) async throws {
        await storeFirstPage(try #require(cores.open(core, .embedded, empty: false)))
        var opened: [SharedCore] = []
        let model = model { opened.append($0) }
        let view = RootView(model: model)

        try view.inspect().find(button: "Settings").tap()
        try view.inspect().find(button: core.label).tap()
        let statsOnOpening = opened.last?.stats()
        await model.list?.loadMore()

        #expect(opened.map { "\(Swift.type(of: $0))" } == ["KmpSharedCore", type])
        #expect(statsOnOpening == .stats(CoreStats(productCount: 0, deletedCount: 0)))
        #expect(model.list?.products.first?.title == "Product 51115168352422038")
        #expect(model.list?.products.count == 20)
        #expect(try view.inspect().find(text: "Core: \(core.label)").string() == "Core: \(core.label)")
        #expect(AppSettings(defaults: defaults).core == core)
    }

    @Test(arguments: zip([CoreKind.rust, .lua], ["RustSharedCore", "LuaSharedCore"]))
    func choosingACoreWithDelegatedChattyStorageLoadsTheListFromTheFetcher(core: CoreKind, type: String) async throws {
        var opened: [SharedCore] = []
        let model = model { opened.append($0) }
        let view = RootView(model: model)

        try view.inspect().find(button: "Settings").tap()
        try view.inspect().find(button: "Delegated, chatty").tap()
        try view.inspect().find(button: core.label).tap()
        await model.list?.loadMore()

        #expect(opened.map { "\(Swift.type(of: $0))" } == ["KmpSharedCore", "KmpSharedCore", type])
        #expect(model.list?.products.first?.title == "Product 51115168352422038")
        #expect(model.list?.products.count == 20)
        #expect(try view.inspect().find(text: "Storage: Delegated, chatty").string() == "Storage: Delegated, chatty")
    }

    @Test(arguments: zip(
        [CoreKind.kmp, .rust, .lua],
        ["Couldn't open KMP embedded", "Couldn't open Rust embedded", "Couldn't open Lua embedded"]))
    func aCoreThatCannotOpenItsDatabaseShowsTheOpenErrorInPlaceOfTheList(core: CoreKind, error: String) throws {
        let view = RootView(model: launchedInAMissingDirectory(on: core))

        #expect(try view.inspect().find(textWhere: { text, _ in text.hasPrefix("Couldn't open") }).string()
            == error)
    }

    @Test(
        arguments: [(CoreKind.kmp, "KMP"), (.rust, "Rust"), (.lua, "Lua")],
        [(StorageVariant.batched, "delegated, batched"), (.chatty, "delegated, chatty")])
    func aCoreWhoseDelegatedStorageCannotOpenShowsTheOpenErrorInPlaceOfTheList(
        core: (kind: CoreKind, name: String), storage: (variant: StorageVariant, name: String)
    ) throws {
        let view = RootView(model: launchedInAMissingDirectory(on: core.kind, storage.variant))

        #expect(try view.inspect().find(textWhere: { text, _ in text.hasPrefix("Couldn't open") }).string()
            == "Couldn't open \(core.name) \(storage.name)")
    }

    @Test func settingsShowsThatTheLuaCoreCannotOpenItsDatabase() throws {
        let view = RootView(model: launchedInAMissingDirectory(on: .lua))

        try view.inspect().find(button: "Settings").tap()

        #expect(try view.inspect().find(textWhere: { text, _ in text.hasPrefix("Couldn't open") }).string()
            == "Couldn't open Lua embedded")
    }

    private func launchedInAMissingDirectory(
        on core: CoreKind, _ storage: StorageVariant = .embedded
    ) -> AppModel {
        defaults.set(core.rawValue, forKey: "core")
        defaults.set(storage.rawValue, forKey: "storage")
        return AppModel(
            settings: AppSettings(defaults: defaults),
            open: AppCores(directory: directory.appending(path: "missing")).open,
            fetch: fixtures.fetch,
            now: Date.init
        )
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
