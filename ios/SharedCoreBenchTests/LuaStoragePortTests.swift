import Foundation
import SQLite3
import Testing
@testable import SharedCoreBench

/// A Lua core on the app's `SqliteStoragePort`, whose database a second connection breaks.
final class LuaStoragePortTests {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()

    deinit {
        try? FileManager.default.removeItem(atPath: dbPath)
    }

    @Test(arguments: [PortCalls.batched, .chatty])
    func aWriteThePortFailsPartwayThroughAPageFailsTheIngestWithNothingStored(calls: PortCalls) throws {
        let core = try #require(LuaSharedCore.create(swiftPortAt: dbPath, calls: calls))
        try execute("""
            CREATE TRIGGER fail_insert BEFORE INSERT ON product WHEN (SELECT count(*) FROM product) = 1
            BEGIN SELECT RAISE(ABORT, 'disk full'); END
            """)

        #expect(core.ingest(requestId: 1, status: 200, body: page(count: 3)) == .failed(.storageFailed))
        #expect(core.stats() == .stats(CoreStats(productCount: 0, deletedCount: 0)))
    }

    @Test func aSoftDeleteThatFailsAtTheEndOfAWalkFailsTheIngestWithNoneOfItsPageStored() throws {
        let core = try #require(LuaSharedCore.create(swiftPortAt: dbPath, calls: .batched))
        _ = core.ingest(requestId: 1, status: 200, body: page(count: 1))
        core.refresh()
        let request = try #require(core.nextFetch())
        try execute("CREATE TRIGGER fail_update BEFORE UPDATE ON product BEGIN SELECT RAISE(ABORT, 'disk full'); END")

        #expect(
            core.ingest(requestId: request.requestId, status: 200, body: page(count: 1, skip: 1))
                == .failed(.storageFailed))
        #expect(core.stats() == .stats(CoreStats(productCount: 1, deletedCount: 0)))
    }

    @Test func aReadTheSqlitePortFailsIsAStorageFailureFromEachOfTheCoresReads() throws {
        let core = try #require(LuaSharedCore.create(swiftPortAt: dbPath, calls: .batched))
        try execute("DROP TABLE product")

        #expect(core.page(cursor: nil, size: 20, query: Query()) == .storageFailed)
        #expect(core.detail(id: 1) == .storageFailed)
        #expect(core.categories() == .storageFailed)
        #expect(core.stats() == .storageFailed)
    }

    @Test func openingTheCoreOnTheBatchedVariantStoresAPage() throws {
        let core = try #require(LuaSharedCore.open(.batched, dbPath: dbPath, empty: true))

        #expect(core.ingest(requestId: 1, status: 200, body: page(count: 3)) == .ingested(accepted: 3, rejected: 0))
        #expect(core.stats() == .stats(CoreStats(productCount: 3, deletedCount: 0)))
    }

    private func page(count: Int, skip: Int = 0) -> Data {
        ProductFixtures.page(count: count, seed: 7, skip: skip, total: skip + count)
    }

    private func execute(_ sql: String) throws {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        try #require(sqlite3_open(dbPath, &database) == SQLITE_OK)
        try #require(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK)
    }
}
