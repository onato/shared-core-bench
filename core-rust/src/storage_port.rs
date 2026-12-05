use crate::product::{ProductDetail, ProductRow, ProductSummary};
use crate::query::Query;

/// Why a storage port call failed; the core turns any of them into `StorageFailed`.
#[derive(Debug, PartialEq)]
pub struct StorageError {
    pub message: String,
}

#[derive(Debug, PartialEq)]
pub struct CoreStats {
    pub product_count: u64,
    pub deleted_count: u64,
}

/// How the core hands an ingested page to a `StoragePort`.
pub enum PortCalls {
    /// One `upsert(items)` per page.
    Batched,
    /// One `upsert_one(item)` per product.
    Chatty,
}

/// Storage the app owns, over the embedded schema and SQL. The core keeps every decision and only
/// asks the port to run statements. Every method fails by returning a `StorageError`, never by
/// panicking; `transaction` rolls back everything the block wrote and returns the error when the
/// block returns one or the commit fails.
pub trait StoragePort: Send {
    /// `block` is a `dyn FnMut` rather than a generic closure so a UniFFI callback interface can carry it.
    fn transaction(
        &self,
        block: &mut dyn FnMut() -> Result<(), StorageError>,
    ) -> Result<(), StorageError>;

    /// Writes `items` in one call, each marked as seen by the walk of `generation`.
    fn upsert(&self, items: &[ProductRow], generation: i64) -> Result<(), StorageError>;

    /// Writes `item` alone, marked as seen by the walk of `generation`.
    fn upsert_one(&self, item: &ProductRow, generation: i64) -> Result<(), StorageError>;

    /// Soft-deletes every product the walk of `generation` didn't see.
    fn mark_missing_deleted(&self, generation: i64) -> Result<(), StorageError>;

    /// Up to `limit` products after the product `cursor` names, under `query`'s filters and sort.
    fn query(
        &self,
        query: &Query,
        cursor: Option<i64>,
        limit: u32,
    ) -> Result<Vec<ProductSummary>, StorageError>;

    /// The stored product with `id`, or `None` when there is none or it is soft-deleted.
    fn get(&self, id: i64) -> Result<Option<ProductDetail>, StorageError>;

    /// The distinct categories of the stored products, sorted.
    fn categories(&self) -> Result<Vec<String>, StorageError>;

    fn stats(&self) -> Result<CoreStats, StorageError>;
}
