import Foundation
import SharedCoreRust
import SQLite3
import Testing
@testable import SharedCoreBench

final class RustStoragePortTests {
    private let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    init() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    @Test func aRustCoreOnThePortPagesBackAnIngestedPageAsTheEmbeddedCoreDoes() throws {
        let embedded = try #require(RustSharedCore.open(.embedded, dbPath: path("embedded.db"), empty: false))
        let onThePort = try #require(RustSharedCore.create(swiftPortAt: path("port.db"), calls: .batched))

        #expect(ingestAndPage(onThePort) == ingestAndPage(embedded))
    }

    @Test func aWriteTheSqlitePortFailsIsAStorageErrorCarryingSqlitesReasonWithNothingStored() throws {
        let dbPath = path("port.db")
        let port = RustStoragePort(port: try #require(SqliteStoragePort(dbPath: dbPath)))
        let writer = try Connection(dbPath: dbPath)
        try writer.execute("BEGIN IMMEDIATE")
        port.begin()
        port.upsert(items: [Self.row], generation: 1)

        #expect(throws: StorageError.Failed(reason: "database is locked")) { try port.commit() }
        try writer.execute("ROLLBACK")
        #expect(try port.stats() == CoreStats(productCount: 0, deletedCount: 0))
    }

    @Test func writesRolledBackAreLeftOutOfTheNextCommit() throws {
        let port = RustStoragePort(port: try #require(SqliteStoragePort(dbPath: path("port.db"))))

        port.begin()
        port.upsert(items: [Self.row], generation: 1)
        port.rollback()
        port.begin()
        try port.commit()

        #expect(try port.stats() == CoreStats(productCount: 0, deletedCount: 0))
    }

    @Test func aQueryWithoutTextPagesEveryProduct() throws {
        let port = RustStoragePort(port: try #require(SqliteStoragePort(dbPath: path("port.db"))))
        port.upsert(items: [Self.row], generation: 1)
        try port.commit()

        let rows = try port.query(
            query: SharedCoreRust::Query(sort: .id, text: nil, category: nil, minPrice: nil, maxPrice: nil),
            cursor: nil, limit: 20)

        #expect(rows == [SharedCoreRust::ProductSummary(
            id: 1, title: "Phone", price: 100, discountedPrice: 90, rating: 4.5, thumbnail: "1.png")])
    }

    private static let row = ProductRow(
        id: 1, title: "Phone", description: "A phone", category: "phones", brand: nil, price: 100,
        discountPercentage: 10, rating: 4.5, stock: 5, thumbnail: "1.png", tags: [])

    private func ingestAndPage(_ core: SharedCore) -> IngestAndPage {
        IngestAndPage(
            ingest: core.ingest(
                requestId: 1, status: 200, body: ProductFixtures.page(count: 3, seed: 7, skip: 0, total: 3)),
            page: core.page(cursor: nil, size: 20, query: SharedCoreBench::Query()))
    }

    private func path(_ name: String) -> String {
        directory.appending(path: name).path()
    }
}

private struct IngestAndPage: Equatable {
    let ingest: SharedCoreBench::IngestResult
    let page: SharedCoreBench::PageResult
}

/// A second connection to the port's database, to hold its write lock.
private final class Connection {
    private var database: OpaquePointer?

    init(dbPath: String) throws {
        let opened = sqlite3_open(dbPath, &database)
        guard opened == SQLITE_OK else { throw SQLiteError(code: opened) }
    }

    deinit {
        sqlite3_close(database)
    }

    func execute(_ sql: String) throws {
        let executed = sqlite3_exec(database, sql, nil, nil, nil)
        guard executed == SQLITE_OK else { throw SQLiteError(code: executed) }
    }
}

private struct SQLiteError: Error {
    let code: Int32
}
