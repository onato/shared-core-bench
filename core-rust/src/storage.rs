use std::path::Path;

use rusqlite::{params, Connection, Transaction};

use crate::product::ProductRow;

const SCHEMA: &str = "
CREATE TABLE IF NOT EXISTS product (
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
CREATE TABLE IF NOT EXISTS product_tag (
    product_id INTEGER NOT NULL,
    position INTEGER NOT NULL,
    tag TEXT NOT NULL,
    PRIMARY KEY (product_id, position)
);
";

const UPSERT: &str = "
INSERT OR REPLACE INTO product (
    id, title, description, category, brand, price, discount_percentage, discounted_price, rating, stock, thumbnail,
    seen_generation, deleted
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)";
const DELETE_TAGS_OF: &str = "DELETE FROM product_tag WHERE product_id = ?";
const INSERT_TAG: &str = "INSERT INTO product_tag (product_id, position, tag) VALUES (?, ?, ?)";
const COUNT: &str = "SELECT count(*) FROM product";
const DELETED_COUNT: &str = "SELECT count(*) FROM product WHERE deleted = 1";

/// The products in a SQLite database the core opens itself, with the same schema and SQL as core-kmp's `Product.sq`.
pub(crate) struct EmbeddedStorage {
    connection: Connection,
}

impl EmbeddedStorage {
    pub(crate) fn open(db_path: &Path) -> rusqlite::Result<Self> {
        let connection = Connection::open(db_path)?;
        connection.execute_batch(SCHEMA)?;
        Ok(EmbeddedStorage { connection })
    }

    /// Upserts `rows` by id in one transaction, replacing their tags.
    pub(crate) fn upsert(&mut self, rows: &[ProductRow]) -> rusqlite::Result<()> {
        let transaction = self.connection.transaction()?;
        for row in rows {
            upsert_one(&transaction, row)?;
        }
        transaction.commit()
    }

    /// How many products are stored, and how many of them are soft-deleted.
    pub(crate) fn counts(&self) -> rusqlite::Result<(u64, u64)> {
        let count = |sql| {
            self.connection
                .query_row(sql, [], |row| row.get::<_, i64>(0))
                .map(i64::unsigned_abs)
        };
        Ok((count(COUNT)?, count(DELETED_COUNT)?))
    }
}

fn upsert_one(transaction: &Transaction, row: &ProductRow) -> rusqlite::Result<()> {
    transaction.execute(
        UPSERT,
        params![
            row.id,
            row.title,
            row.description,
            row.category,
            row.brand,
            row.price,
            row.discount_percentage,
            // The discounted price until #423 derives it.
            row.price,
            row.rating,
            row.stock,
            row.thumbnail,
            0,
        ],
    )?;
    transaction.execute(DELETE_TAGS_OF, [row.id])?;
    for (position, tag) in (0_i64..).zip(&row.tags) {
        transaction.execute(INSERT_TAG, params![row.id, position, tag])?;
    }
    Ok(())
}
