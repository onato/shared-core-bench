import Foundation
import SharedCore
import SQLite3

/// The app's storage for the KMP core: the schema and SQL of core-kmp's `Product.sq`, run on the OS's SQLite,
/// the copy the KMP native driver links.
final class SqliteStoragePort: NSObject, SharedCore::StoragePort {
    // The core has no close, so the connection lives as long as the core, as the embedded driver's does.
    private var connection: OpaquePointer?

    /// `nil` when SQLite can't open a database at `dbPath`.
    init?(dbPath: String) {
        super.init()
        guard sqlite3_open(dbPath, &connection) == SQLITE_OK else {
            // A failed open still allocates the connection.
            sqlite3_close(connection)
            return nil
        }
        sqlite3_exec(connection, ProductSql.schema, nil, nil, nil)
    }

    func transaction(block: @escaping () -> any StorageResult) -> any StorageResult {
        let begun = catching { try run("BEGIN") }
        guard !(begun is StorageError) else { return begun }
        let result = block()
        let committed = result is StorageError ? result : catching { try run("COMMIT") }
        // A failed COMMIT, such as one blocked by a reader, leaves the transaction open.
        if committed is StorageError { try? run("ROLLBACK") }
        return committed
    }

    func upsert(items: [SharedCore::ProductDetail], generation: Int64) -> any StorageResult {
        let results = items.lazy.map { self.upsertOne(item: $0, generation: generation) }
        return results.first { $0 is StorageError } ?? Stored(value: KotlinUnit.shared)
    }

    func upsertOne(item: SharedCore::ProductDetail, generation: Int64) -> any StorageResult {
        catching {
            try run(ProductSql.upsert, [
                .int(item.id), .text(item.title), .text(item.description_), .text(item.category), .text(item.brand),
                .real(item.price), .real(item.discountPercentage), .real(item.discountedPrice), .real(item.rating),
                .int(item.stock), .text(item.thumbnail), .int(generation)
            ])
            try run(ProductSql.deleteTagsOf, [.int(item.id)])
            for (position, tag) in item.tags.enumerated() {
                try run(ProductSql.insertTag, [.int(item.id), .int(Int64(position)), .text(tag)])
            }
        }
    }

    func markMissingDeleted(generation: Int64) -> any StorageResult {
        catching { try run(ProductSql.softDeleteUnseenBefore, [.int(generation)]) }
    }

    func query(query: SharedCore::Query, cursor: KotlinLong?, size: Int32) -> any StorageResult {
        // SQLite numbers named parameters in order of first appearance: :sort, :cursor, :text, :category,
        // :minPrice, :maxPrice, :limit.
        let values: [SqlValue] = [
            .text(sortKey(query.sort)), .int(cursor?.int64Value), .text(query.text), .text(query.category),
            .real(query.minPrice?.doubleValue), .real(query.maxPrice?.doubleValue), .int(Int64(size))
        ]
        return stored {
            try rows(ProductSql.pageAfter, values) {
                SharedCore::ProductSummary(
                    id: $0.int(0), title: $0.text(1), price: $0.real(2), discountedPrice: $0.real(3),
                    rating: $0.real(4), thumbnail: $0.text(5))
            } as NSArray
        }
    }

    func get(id: Int64) -> any StorageResult {
        stored {
            let tags = try rows(ProductSql.tagsOf, [.int(id)]) { $0.text(0) }
            return try rows(ProductSql.byId, [.int(id)]) {
                SharedCore::ProductDetail(
                    id: $0.int(0), title: $0.text(1), description: $0.text(2), category: $0.text(3),
                    brand: $0.optionalText(4), price: $0.real(5), discountPercentage: $0.real(6), rating: $0.real(7),
                    stock: $0.int(8), thumbnail: $0.text(9), tags: tags)
            }.first
        }
    }

    func categories() -> any StorageResult {
        stored { try rows(ProductSql.categories) { $0.text(0) } as NSArray }
    }

    func stats() -> any StorageResult {
        stored {
            SharedCore::CoreStats(
                productCount: try count(ProductSql.count), deletedCount: try count(ProductSql.deletedCount))
        }
    }

    private func catching(_ write: () throws -> Void) -> any StorageResult {
        stored {
            try write()
            return KotlinUnit.shared
        }
    }

    private func stored<T: AnyObject>(_ value: () throws -> T?) -> any StorageResult {
        do {
            return Stored(value: try value())
        } catch {
            return StorageError(message: String(describing: error))
        }
    }

    private func count(_ sql: String) throws -> Int64 {
        try rows(sql) { $0.int(0) }[0]
    }

    private func run(_ sql: String, _ values: [SqlValue] = []) throws {
        try prepared(sql, values) { statement in
            try check(sqlite3_step(statement), is: SQLITE_DONE)
        }
    }

    private func rows<T>(_ sql: String, _ values: [SqlValue] = [], _ read: (Row) -> T) throws -> [T] {
        try prepared(sql, values) { statement in
            var results: [T] = []
            var code = sqlite3_step(statement)
            while code == SQLITE_ROW {
                results.append(read(Row(statement: statement)))
                code = sqlite3_step(statement)
            }
            try check(code, is: SQLITE_DONE)
            return results
        }
    }

    private func check(_ code: Int32, is expected: Int32) throws {
        guard code == expected else { throw SqliteFailure(description: String(cString: sqlite3_errmsg(connection))) }
    }

    private func prepared<T>(
        _ sql: String, _ values: [SqlValue], _ use: (OpaquePointer?) throws -> T
    ) throws -> T {
        var statement: OpaquePointer?
        sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            value.bind(to: statement, at: Int32(index + 1))
        }
        return try use(statement)
    }
}

/// A failed SQLite call, described by SQLite's own message.
private struct SqliteFailure: Error, CustomStringConvertible {
    let description: String
}

private func sortKey(_ sort: SharedCore::Sort) -> String {
    switch sort {
    case .id: "id"
    case .priceAsc: "price-asc"
    case .priceDesc: "price-desc"
    case .ratingDesc: "rating-desc"
    }
}

private enum SqlValue {
    case int(Int64?)
    case real(Double?)
    case text(String?)

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    func bind(to statement: OpaquePointer?, at index: Int32) {
        switch self {
        case let .int(value?): sqlite3_bind_int64(statement, index, value)
        case let .real(value?): sqlite3_bind_double(statement, index, value)
        case let .text(value?): sqlite3_bind_text(statement, index, value, -1, Self.transient)
        case .int(nil), .real(nil), .text(nil): sqlite3_bind_null(statement, index)
        }
    }
}

private struct Row {
    let statement: OpaquePointer?

    func int(_ column: Int32) -> Int64 {
        sqlite3_column_int64(statement, column)
    }

    func real(_ column: Int32) -> Double {
        sqlite3_column_double(statement, column)
    }

    func text(_ column: Int32) -> String {
        String(cString: sqlite3_column_text(statement, column))
    }

    func optionalText(_ column: Int32) -> String? {
        sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : text(column)
    }
}

/// core-kmp's `Product.sq`, statement for statement, but for `pageAfter`: one query for every sort.
private enum ProductSql {
    static let schema = """
        CREATE TABLE product (
            id INTEGER NOT NULL PRIMARY KEY,
            title TEXT NOT NULL,
            description TEXT NOT NULL,
            category TEXT NOT NULL,
            brand TEXT,
            price REAL NOT NULL,
            discount_percentage REAL NOT NULL,
            discounted_price REAL NOT NULL,
            rating REAL NOT NULL,
            stock INTEGER NOT NULL,
            thumbnail TEXT NOT NULL,
            seen_generation INTEGER NOT NULL,
            deleted INTEGER NOT NULL
        );

        CREATE TABLE product_tag (
            product_id INTEGER NOT NULL,
            position INTEGER NOT NULL,
            tag TEXT NOT NULL,
            PRIMARY KEY (product_id, position)
        );
        """

    static let upsert = """
        INSERT OR REPLACE INTO product (
            id, title, description, category, brand, price, discount_percentage, discounted_price, rating, stock,
            thumbnail, seen_generation, deleted
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0);
        """

    static let softDeleteUnseenBefore = "UPDATE product SET deleted = 1 WHERE seen_generation < ?;"

    static let deleteTagsOf = "DELETE FROM product_tag WHERE product_id = ?;"

    static let insertTag = "INSERT INTO product_tag (product_id, position, tag) VALUES (?, ?, ?);"

    static let count = "SELECT count(*) FROM product;"

    static let deletedCount = "SELECT count(*) FROM product WHERE deleted = 1;"

    static let byId = """
        SELECT id, title, description, category, brand, price, discount_percentage, rating, stock, thumbnail
        FROM product WHERE id = ? AND deleted = 0;
        """

    static let categories = "SELECT DISTINCT category FROM product WHERE deleted = 0 ORDER BY category;"

    static let tagsOf = "SELECT tag FROM product_tag WHERE product_id = ? ORDER BY position;"

    static let pageAfter = """
        WITH keyed AS (
          SELECT *, CASE :sort
              WHEN 'price-asc' THEN discounted_price
              WHEN 'price-desc' THEN -discounted_price
              WHEN 'rating-desc' THEN -rating
              ELSE id
            END AS sort_key
          FROM product
        ),
        after AS (
          SELECT coalesce((SELECT sort_key FROM keyed WHERE id = :cursor), CASE :sort WHEN 'id' THEN :cursor END)
            AS cursor_key
        )
        SELECT id, title, price, discounted_price, rating, thumbnail FROM keyed
        WHERE (:cursor IS NULL OR sort_key > (SELECT cursor_key FROM after)
            OR (sort_key = (SELECT cursor_key FROM after) AND id > :cursor))
          AND deleted = 0
          AND (instr(lower(title), lower(:text)) > 0 OR instr(lower(brand), lower(:text)) > 0)
          AND (:category IS NULL OR category = :category)
          AND (:minPrice IS NULL OR discounted_price >= :minPrice)
          AND (:maxPrice IS NULL OR discounted_price <= :maxPrice)
        ORDER BY sort_key, id
        LIMIT :limit;
        """
}
