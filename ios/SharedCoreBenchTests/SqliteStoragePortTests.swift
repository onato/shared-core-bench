import Foundation
import SharedCore
import SQLite3
import Testing
@testable import SharedCoreBench

final class SqliteStoragePortTests {
    private let dbPath = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).db").path()

    deinit {
        try? FileManager.default.removeItem(atPath: dbPath)
    }

    @Test func aWriteSQLiteFailsReturnsSQLitesMessage() throws {
        let port = try #require(SqliteStoragePort(dbPath: dbPath))
        _ = port.upsertOne(item: product(id: 1), generation: 1)
        otherConnection { exec($0, """
            CREATE TRIGGER fail_insert BEFORE INSERT ON product BEGIN SELECT RAISE(ABORT, 'disk full'); END;
            CREATE TRIGGER fail_update BEFORE UPDATE ON product BEGIN SELECT RAISE(ABORT, 'disk full'); END;
            """) }

        let results = [
            port.upsert(items: [product(id: 2)], generation: 2),
            port.upsertOne(item: product(id: 2), generation: 2),
            port.markMissingDeleted(generation: 2)
        ]

        #expect(results.map { $0 as? StorageError } == Array(repeating: StorageError(message: "disk full"), count: 3))
    }

    @Test func aReadSQLiteFailsReturnsSQLitesMessage() throws {
        let port = try #require(SqliteStoragePort(dbPath: dbPath))

        let results = otherConnection { writer in
            // An exclusive lock keeps every other connection from reading.
            exec(writer, "BEGIN EXCLUSIVE")
            return [
                port.query(query: anyQuery, cursor: nil, size: 20), port.get(id: 1), port.categories(), port.stats()
            ]
        }

        #expect(
            results.map { $0 as? StorageError }
                == Array(repeating: StorageError(message: "database is locked"), count: 4))
    }

    @Test func aTransactionWhoseBlockReturnsAnErrorKeepsNoneOfItsWritesAndTheNextOneCommits() throws {
        let port = try #require(SqliteStoragePort(dbPath: dbPath))

        let failed = port.transaction {
            _ = port.upsertOne(item: self.product(id: 1), generation: 1)
            return StorageError(message: "disk full")
        }
        _ = port.transaction { port.upsertOne(item: self.product(id: 2), generation: 1) }

        #expect(failed as? StorageError == StorageError(message: "disk full"))
        #expect([1, 2].map { storedId(port, $0) } == [nil, 2])
    }

    @Test func aCommitThatFailsKeepsNoneOfTheTransactionsWritesAndTheNextOneCommits() throws {
        let port = try #require(SqliteStoragePort(dbPath: dbPath))
        _ = port.transaction { port.upsertOne(item: self.product(id: 1), generation: 1) }

        let failed = otherConnection { reader in
            // A reader mid-query holds a shared lock, so the port's COMMIT can't take the exclusive one.
            var query: OpaquePointer?
            sqlite3_prepare_v2(reader, "SELECT id FROM product", -1, &query, nil)
            defer { sqlite3_finalize(query) }
            sqlite3_step(query)
            return port.transaction { port.upsertOne(item: self.product(id: 2), generation: 1) }
        }
        let next = port.transaction { port.upsertOne(item: self.product(id: 3), generation: 1) }

        #expect([failed, next].map { $0 as? StorageError } == [StorageError(message: "database is locked"), nil])
        #expect([1, 2, 3].map { storedId(port, $0) } == [1, nil, 3])
    }

    private func storedId(_ port: SqliteStoragePort, _ id: Int64) -> Int64? {
        ((port.get(id: id) as? Stored<SharedCore::ProductDetail>)?.value)?.id
    }

    private func otherConnection<T>(_ use: (OpaquePointer?) -> T) -> T {
        var connection: OpaquePointer?
        sqlite3_open(dbPath, &connection)
        defer { sqlite3_close(connection) }
        return use(connection)
    }

    private func exec(_ connection: OpaquePointer?, _ sql: String) {
        sqlite3_exec(connection, sql, nil, nil, nil)
    }

    private let anyQuery = SharedCore::Query(text: "", category: nil, minPrice: nil, maxPrice: nil, sort: .id)

    private func product(id: Int64) -> SharedCore::ProductDetail {
        SharedCore::ProductDetail(
            id: id, title: "Mascara", description: "Lash mascara", category: "beauty", brand: nil, price: 9.99,
            discountPercentage: 7.5, rating: 4.5, stock: 5, thumbnail: "https://cdn/1.png", tags: [])
    }
}
