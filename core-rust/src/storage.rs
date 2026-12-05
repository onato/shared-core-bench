use std::path::Path;

use rusqlite::types::Value;
use rusqlite::{params, Connection, OptionalExtension, Row};

use crate::product::{
    discounted_price, ProductDetail, ProductRow, ProductSummary, RatingBucket, StockStatus,
};
use crate::query::{Query, Sort};
use crate::storage_port::{CoreStats, StorageError, StoragePort};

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
const SOFT_DELETE_UNSEEN_BEFORE: &str = "UPDATE product SET deleted = 1 WHERE seen_generation < ?";
const DELETE_TAGS_OF: &str = "DELETE FROM product_tag WHERE product_id = ?";
const INSERT_TAG: &str = "INSERT INTO product_tag (product_id, position, tag) VALUES (?, ?, ?)";
const BY_ID: &str = "
SELECT id, title, description, category, brand, price, discount_percentage, discounted_price, rating, stock, thumbnail
FROM product WHERE id = ? AND deleted = 0";
const CATEGORIES: &str =
    "SELECT DISTINCT category FROM product WHERE deleted = 0 ORDER BY category";
const TAGS_OF: &str = "SELECT tag FROM product_tag WHERE product_id = ? ORDER BY position";
const COUNT: &str = "SELECT count(*) FROM product";
const DELETED_COUNT: &str = "SELECT count(*) FROM product WHERE deleted = 1";

/// The products in a SQLite database the core opens itself, with the same schema and SQL as core-kmp's `Product.sq`.
pub struct EmbeddedStorage {
    connection: Connection,
}

impl EmbeddedStorage {
    pub fn open(db_path: &Path) -> rusqlite::Result<Self> {
        let connection = Connection::open(db_path)?;
        connection.execute_batch(SCHEMA)?;
        Ok(EmbeddedStorage { connection })
    }
}

impl From<rusqlite::Error> for StorageError {
    fn from(error: rusqlite::Error) -> Self {
        StorageError {
            message: error.to_string(),
        }
    }
}

impl StoragePort for EmbeddedStorage {
    fn transaction(
        &self,
        block: &mut dyn FnMut() -> Result<(), StorageError>,
    ) -> Result<(), StorageError> {
        // Dropping the transaction when the block fails rolls back what the block wrote.
        let transaction = self.connection.unchecked_transaction()?;
        block()?;
        Ok(transaction.commit()?)
    }

    fn upsert(&self, items: &[ProductRow], generation: i64) -> Result<(), StorageError> {
        for item in items {
            upsert_one(&self.connection, item, generation)?;
        }
        Ok(())
    }

    fn upsert_one(&self, item: &ProductRow, generation: i64) -> Result<(), StorageError> {
        Ok(upsert_one(&self.connection, item, generation)?)
    }

    fn mark_missing_deleted(&self, generation: i64) -> Result<(), StorageError> {
        self.connection
            .execute(SOFT_DELETE_UNSEEN_BEFORE, [generation])?;
        Ok(())
    }

    /// The stored product with `id`, or `None` when there is none or it is soft-deleted.
    fn get(&self, id: i64) -> Result<Option<ProductDetail>, StorageError> {
        let Some(mut detail) = self
            .connection
            .query_row(BY_ID, [id], read_detail)
            .optional()?
        else {
            return Ok(None);
        };
        detail.tags = self
            .connection
            .prepare(TAGS_OF)?
            .query_map([id], |row| row.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        Ok(Some(detail))
    }

    /// Up to `limit` stored products after the product `cursor` names, in `query`'s order.
    fn query(
        &self,
        query: &Query,
        cursor: Option<i64>,
        limit: u32,
    ) -> Result<Vec<ProductSummary>, StorageError> {
        let key = sort_key(&query.sort);
        let cursor_key = match (cursor, &query.sort) {
            (None, _) => None,
            (Some(id), Sort::Id) => Some(Value::Integer(id)),
            (Some(id), _) => {
                let Some(stored) = self
                    .connection
                    .query_row(
                        &format!("SELECT {key} FROM product WHERE id = ?"),
                        [id],
                        |row| row.get(0),
                    )
                    .optional()?
                else {
                    // Only a stored product's id places a cursor in a key sort.
                    return Ok(Vec::new());
                };
                Some(stored)
            }
        };
        let filters = params![
            cursor,
            limit,
            query.text.as_deref().map(like_pattern),
            query.category,
            query.min_price,
            query.max_price,
            cursor_key,
        ];
        Ok(self
            .connection
            .prepare(&page_sql(key))?
            .query_map(filters, read_summary)?
            .collect::<rusqlite::Result<_>>()?)
    }

    /// The distinct categories of the stored products, sorted.
    fn categories(&self) -> Result<Vec<String>, StorageError> {
        Ok(self
            .connection
            .prepare(CATEGORIES)?
            .query_map([], |row| row.get(0))?
            .collect::<rusqlite::Result<_>>()?)
    }

    /// How many products are stored, and how many of them are soft-deleted.
    fn stats(&self) -> Result<CoreStats, StorageError> {
        let count = |sql| {
            self.connection
                .query_row(sql, [], |row| row.get::<_, i64>(0))
                .map(i64::unsigned_abs)
        };
        Ok(CoreStats {
            product_count: count(COUNT)?,
            deleted_count: count(DELETED_COUNT)?,
        })
    }
}

/// The SQL expression `sort` orders by, ascending; ties order by id.
fn sort_key(sort: &Sort) -> &'static str {
    match sort {
        Sort::Id => "id",
        Sort::PriceAsc => "discounted_price",
        Sort::PriceDesc => "-discounted_price",
        Sort::RatingDesc => "-rating",
    }
}

/// A page ordered by `sort_key` then id, starting after the row whose key and id are `?7` and `?1`.
fn page_sql(sort_key: &str) -> String {
    format!(
        "
SELECT id, title, price, discounted_price, rating, thumbnail
FROM product WHERE deleted = 0 AND (?1 IS NULL OR ({sort_key}, id) > (?7, ?1))
  AND (?3 IS NULL OR title LIKE ?3 ESCAPE '\\' OR brand LIKE ?3 ESCAPE '\\')
  AND (?4 IS NULL OR category = ?4)
  AND (?5 IS NULL OR discounted_price >= ?5)
  AND (?6 IS NULL OR discounted_price <= ?6)
ORDER BY {sort_key}, id LIMIT ?2"
    )
}

/// A `LIKE` pattern matching `text` anywhere, with its wildcards taken literally.
fn like_pattern(text: &str) -> String {
    format!(
        "%{}%",
        text.replace('\\', "\\\\")
            .replace('%', "\\%")
            .replace('_', "\\_")
    )
}

fn read_summary(row: &Row) -> rusqlite::Result<ProductSummary> {
    Ok(ProductSummary {
        id: row.get("id")?,
        title: row.get("title")?,
        price: row.get("price")?,
        discounted_price: row.get("discounted_price")?,
        rating: row.get("rating")?,
        thumbnail: row.get("thumbnail")?,
    })
}

fn read_detail(row: &Row) -> rusqlite::Result<ProductDetail> {
    let rating = row.get("rating")?;
    let stock = row.get("stock")?;
    Ok(ProductDetail {
        id: row.get("id")?,
        title: row.get("title")?,
        description: row.get("description")?,
        category: row.get("category")?,
        brand: row.get("brand")?,
        price: row.get("price")?,
        discount_percentage: row.get("discount_percentage")?,
        discounted_price: row.get("discounted_price")?,
        rating,
        rating_bucket: RatingBucket::of(rating),
        stock,
        stock_status: StockStatus::of(stock),
        thumbnail: row.get("thumbnail")?,
        tags: Vec::new(),
    })
}

fn upsert_one(connection: &Connection, row: &ProductRow, generation: i64) -> rusqlite::Result<()> {
    let product = params![
        row.id,
        row.title,
        row.description,
        row.category,
        row.brand,
        row.price,
        row.discount_percentage,
        discounted_price(row.price, row.discount_percentage),
        row.rating,
        row.stock,
        row.thumbnail,
        generation,
    ];
    connection.execute(UPSERT, product)?;
    connection.execute(DELETE_TAGS_OF, [row.id])?;
    for (position, tag) in (0_i64..).zip(&row.tags) {
        connection.execute(INSERT_TAG, params![row.id, position, tag])?;
    }
    Ok(())
}
