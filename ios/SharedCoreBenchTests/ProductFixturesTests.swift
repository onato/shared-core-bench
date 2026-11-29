import Foundation
import Testing
@testable import SharedCoreBench

/// The golden pages come from Android's `ProductFixtures` (`contract/README.md` → Fixture pages), so both apps
/// benchmark the same bytes.
struct ProductFixturesTests {
    @Test func theFirstPageForSeed7Of100RecordsMatchesTheKotlinGenerator() throws {
        let page = ProductFixtures.page(count: 20, seed: 7, skip: 0, total: 100)

        #expect(String(bytes: page, encoding: .utf8) == (try golden("seed-7-records-100-skip-0")))
    }

    @Test func aLaterPageMatchesTheKotlinGeneratorToo() throws {
        let page = ProductFixtures.page(count: 20, seed: 7, skip: 20, total: 100)

        #expect(String(bytes: page, encoding: .utf8) == (try golden("seed-7-records-100-skip-20")))
    }

    private func golden(_ name: String) throws -> String {
        let file = Bundle(for: BundleToken.self).bundleURL.appending(path: "fixtures/\(name).json")
        return try String(contentsOf: file, encoding: .utf8)
    }

    private final class BundleToken {}
}
