import Foundation
import SharedCoreRust
import SQLite3
import Testing

final class RustBindingsTests {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()

    deinit {
        try? FileManager.default.removeItem(atPath: dbPath)
    }

    @Test func aRustCoreOpenedOnANewDatabaseCountsNoProducts() {
        let config = CoreConfig(baseUrl: "https://dummyjson.com", pageSize: 20)
        guard case let .opened(core) = openCore(dbPath: dbPath, config: config) else {
            Issue.record("the Rust core failed to open \(dbPath)")
            return
        }

        #expect(core.stats() == .stats(productCount: 0, deletedCount: 0))
    }

    /// The Rust library carries a SQLite of its own, and its `sqlite3_*` symbols would win over the OS's at link time.
    /// The test bundle links what the app links, so its SQLite is the one `SqliteStoragePort` gets.
    @Test func linkingTheRustCoreLeavesSwiftOnTheOperatingSystemsSQLite() throws {
        typealias LibVersion = @convention(c) () -> UnsafePointer<CChar>
        let system = try #require(dlopen("/usr/lib/libsqlite3.dylib", RTLD_LAZY))
        let systemVersion = unsafeBitCast(try #require(dlsym(system, "sqlite3_libversion")), to: LibVersion.self)

        #expect(String(cString: sqlite3_libversion()) == String(cString: systemVersion()))
    }
}
