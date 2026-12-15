import Foundation
import SQLite3
import Testing
@testable import SharedCoreBench

final class LuaSharedCoreTests {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()

    deinit {
        try? FileManager.default.removeItem(atPath: dbPath)
    }

    @Test func aNewCoreAsksForTheFirstPage() throws {
        let core = try openedCore()

        #expect(core.nextFetch() == FetchRequest(requestId: 1, url: "https://dummyjson.com/products?limit=20&skip=0"))
    }

    @Test func ingestingAPageStoresItsProducts() throws {
        let core = try openedCore()

        let result = core.ingest(requestId: 1, status: 200, body: page(count: 3))

        #expect(result == .ingested(accepted: 3, rejected: 0))
        #expect(core.stats() == .stats(CoreStats(productCount: 3, deletedCount: 0)))
    }

    @Test(arguments: [
        IngestCall(requestId: 1, status: 500, body: "{}", expected: .httpStatus(500)),
        IngestCall(requestId: 99, status: 200, body: "{}", expected: .failed(.unknownRequest)),
        IngestCall(requestId: 1, status: 200, body: "not json", expected: .failed(.invalidJson)),
        IngestCall(requestId: 1, status: 200, body: #"{"items": []}"#, expected: .failed(.notAProductPage))
    ])
    func eachIngestFailureMapsToItsOwnResult(call: IngestCall) throws {
        let core = try openedCore()
        let result = core.ingest(requestId: call.requestId, status: call.status, body: Data(call.body.utf8))

        #expect(result == call.expected)
    }

    @Test func aStorageFailureInTheCoreReachesTheAppAsAFailedIngest() throws {
        let core = try openedCore()
        try execute("CREATE TRIGGER fail_insert BEFORE INSERT ON product BEGIN SELECT RAISE(ABORT, 'disk full'); END")

        #expect(core.ingest(requestId: 1, status: 200, body: page(count: 1)) == .failed(.storageFailed))
    }

    @Test func aStorageFailureInTheCoreReachesTheAppAsFailedStats() throws {
        let core = try openedCore()
        try execute("DROP TABLE product")

        #expect(core.stats() == .storageFailed)
    }

    @Test func aStorageFailureInTheCoreReachesTheAppAsAFailedPage() throws {
        let core = try openedCore()
        try execute("DROP TABLE product")

        #expect(core.page(cursor: nil, size: 20, query: Query()) == .storageFailed)
    }

    @Test func aStorageFailureInTheCoreReachesTheAppAsAFailedDetail() throws {
        let core = try openedCore()
        try execute("DROP TABLE product")

        #expect(core.detail(id: 1) == .storageFailed)
    }

    @Test func aStorageFailureInTheCoreReachesTheAppAsFailedCategories() throws {
        let core = try openedCore()
        try execute("DROP TABLE product")

        #expect(core.categories() == .storageFailed)
    }

    @Test func afterARefreshTheCoreAsksForTheFirstPageAgainUnderANewId() throws {
        let core = try openedCore()
        _ = core.ingest(requestId: 1, status: 200, body: page(count: 20, total: 40))

        core.refresh()

        #expect(core.nextFetch() == FetchRequest(requestId: 3, url: "https://dummyjson.com/products?limit=20&skip=0"))
    }

    @Test func openingACoreInADirectoryThatDoesNotExistReturnsNil() {
        let missing = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/core.db").path()

        #expect(LuaSharedCore.open(dbPath: missing) == nil)
    }

    @Test func onceTheLastPageIsIngestedTheCoreAsksForNothing() throws {
        let core = try openedCore()
        _ = core.ingest(requestId: 1, status: 200, body: page(count: 3))

        #expect(core.nextFetch() == nil)
    }

    private func page(count: Int, total: Int? = nil) -> Data {
        ProductFixtures.page(count: count, seed: 7, skip: 0, total: total ?? count)
    }

    private func openedCore() throws -> LuaSharedCore {
        try #require(LuaSharedCore.open(dbPath: dbPath))
    }

    /// Breaks the core's database behind its back, the way a full disk or a corrupt file would.
    private func execute(_ sql: String) throws {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        let opened = sqlite3_open(dbPath, &database)
        guard opened == SQLITE_OK else { throw SQLiteError(code: opened) }
        let executed = sqlite3_exec(database, sql, nil, nil, nil)
        guard executed == SQLITE_OK else { throw SQLiteError(code: executed) }
    }
}

private struct SQLiteError: Error {
    let code: Int32
}
