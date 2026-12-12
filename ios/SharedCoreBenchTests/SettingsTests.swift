import Foundation
import SwiftUI
import Testing
import ViewInspector
@testable import SharedCoreBench

@MainActor
final class SettingsTests {
    private let suite = UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: suite)!

    deinit {
        UserDefaults().removePersistentDomain(forName: suite)
    }

    @Test func theSettingsScreenShowsTheCoreAndTheCurrentStorageVariant() throws {
        let view = RootView(model: model { _, _ in FakeSharedCore() })

        try view.inspect().find(button: "Settings").tap()

        #expect(try view.inspect().find(text: "Core: KMP").string() == "Core: KMP")
        #expect(try view.inspect().find(text: "Storage: Embedded").string() == "Storage: Embedded")
    }

    @Test func theSettingsScreenListsKmpAndRustWithKmpSelectedOnFirstLaunch() throws {
        let view = RootView(model: model { _, _ in FakeSharedCore() })

        try view.inspect().find(button: "Settings").tap()

        #expect(try view.inspect().find(button: "KMP").labelView().text().string() == "KMP")
        #expect(try view.inspect().find(button: "Rust (UniFFI)").labelView().text().string() == "Rust (UniFFI)")
        #expect(try view.inspect().find(text: "Core: KMP").string() == "Core: KMP")
    }

    @Test func choosingBatchedReopensTheCoreOnThatVariantEmptyAndTheListStillLoads() async throws {
        var opened: [(storage: StorageVariant, empty: Bool)] = []
        let view = RootView(model: model { storage, empty in
            opened.append((storage, empty))
            return FakeSharedCore(stored: empty ? [summary(id: 1, title: "Essence Mascara", price: 9.99)] : [])
        })

        try view.inspect().find(button: "Settings").tap()
        try view.inspect().find(button: "Delegated, batched").tap()
        try view.inspect().find(button: "Done").tap()
        try await view.inspect().find(ViewType.ProgressView.self).callTask(id: 0)

        #expect(try view.inspect().find(text: "Essence Mascara").string() == "Essence Mascara")
        #expect(opened.map(\.storage) == [.embedded, .batched])
        #expect(opened.map(\.empty) == [false, true])
    }

    @Test func theChosenVariantSurvivesARestart() {
        model { _, _ in FakeSharedCore() }.choose(.chatty)

        var opened: [(storage: StorageVariant, empty: Bool)] = []
        let restarted = model { storage, empty in
            opened.append((storage, empty))
            return FakeSharedCore()
        }

        #expect(restarted.storage == .chatty)
        #expect(opened.map(\.storage) == [.chatty])
        #expect(opened.map(\.empty) == [false])
    }

    /// `-emptyCache YES` on the command line lands in the defaults' argument domain.
    @Test func launchedWithEmptyCacheTheCoreOpensOnAnEmptyDatabase() {
        defaults.set(true, forKey: "emptyCache")
        var opened: [Bool] = []

        _ = model { _, empty in
            opened.append(empty)
            return FakeSharedCore()
        }

        #expect(opened == [true])
    }

    @Test func rustIsOfferedOnlyWithEmbeddedStorageAndOnlyEmbeddedWithRust() throws {
        let view = RootView(model: model { _, _ in FakeSharedCore() })
        try view.inspect().find(button: "Settings").tap()

        try view.inspect().find(button: "Delegated, batched").tap()
        let withBatched = try buttonLabels(view)
        try view.inspect().find(button: "Embedded").tap()
        try view.inspect().find(button: "Rust (UniFFI)").tap()
        let withRust = try buttonLabels(view)

        #expect(withBatched == ["KMP", "Embedded", "Delegated, batched", "Delegated, chatty", "Done"])
        #expect(withRust == ["KMP", "Rust (UniFFI)", "Embedded", "Done"])
    }

    /// `-core rust` lands in the same argument domain.
    @Test func launchedWithCoreRustTheAppOpensRust() {
        defaults.set("rust", forKey: "core")
        var opened: [CoreKind] = []

        let model = AppModel(
            settings: AppSettings(defaults: defaults),
            open: { core, _, _ in
                opened.append(core)
                return FakeSharedCore()
            },
            fetch: { _ in .networkError(reason: "offline") }, now: Date.init
        )

        #expect(opened == [.rust])
        #expect(model.core == .rust)
    }

    /// Rust runs only embedded until #554, whatever storage an earlier KMP launch left in the settings.
    @Test func launchedWithCoreRustOverADelegatedVariantTheAppRunsRustEmbedded() {
        defaults.set("rust", forKey: "core")
        defaults.set("batched", forKey: "storage")
        var opened: [StorageVariant] = []

        let restarted = model { storage, _ in
            opened.append(storage)
            return FakeSharedCore()
        }

        #expect(opened == [.embedded])
        #expect(restarted.storage == .embedded)
    }

    private func buttonLabels(_ view: RootView) throws -> [String] {
        try view.inspect().findAll(ViewType.Button.self).map { try $0.labelView().text().string() }
    }

    private func model(_ open: @escaping (StorageVariant, Bool) -> SharedCore) -> AppModel {
        AppModel(
            settings: AppSettings(defaults: defaults), open: { open($1, $2) },
            fetch: { _ in .networkError(reason: "offline") }, now: Date.init
        )
    }
}
