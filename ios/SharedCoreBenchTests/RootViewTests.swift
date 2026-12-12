import Foundation
import SwiftUI
import Testing
import ViewInspector
@testable import SharedCoreBench

@MainActor
struct RootViewTests {
    @Test func showsTheProductsTitle() throws {
        let model = AppModel(
            settings: AppSettings(defaults: UserDefaults(suiteName: UUID().uuidString)!),
            open: { _, _, _ in FakeSharedCore() },
            fetch: { _ in .networkError(reason: "offline") },
            now: Date.init
        )

        let title = try RootView(model: model).inspect().find(text: "Products").string()

        #expect(title == "Products")
    }
}
