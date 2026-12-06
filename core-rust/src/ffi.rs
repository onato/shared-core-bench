//! What UniFFI exports: the core's own types, declared again as `remote` so the bindings need no
//! conversions, a `Core` object that a foreign thread can share, the `StoragePort` an app
//! implements to keep the core's data in a database of its own, and the benchmarks' entry points.

use std::path::Path;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use crate::{boundary, workloads};
use crate::{
    CategoriesResult, CoreConfig, CoreStats, DetailResult, FetchRequest, IngestResult, PageResult,
    PortCalls, ProductDetail, ProductRow, ProductSummary, Query, RatingBucket, Sort, StatsResult,
    StockStatus,
};

#[uniffi::remote(Record)]
pub struct CoreConfig {
    pub base_url: String,
    pub page_size: u64,
}

#[uniffi::remote(Record)]
pub struct FetchRequest {
    pub request_id: u64,
    pub url: String,
}

#[uniffi::remote(Record)]
pub struct ProductSummary {
    pub id: i64,
    pub title: String,
    pub price: f64,
    pub discounted_price: f64,
    pub rating: f64,
    pub thumbnail: String,
}

#[uniffi::remote(Record)]
pub struct ProductDetail {
    pub id: i64,
    pub title: String,
    pub description: String,
    pub category: String,
    pub brand: Option<String>,
    pub price: f64,
    pub discount_percentage: f64,
    pub discounted_price: f64,
    pub rating: f64,
    pub rating_bucket: RatingBucket,
    pub stock: i64,
    pub stock_status: StockStatus,
    pub thumbnail: String,
    pub tags: Vec<String>,
}

#[uniffi::remote(Enum)]
pub enum RatingBucket {
    Excellent,
    Good,
    Fair,
    Poor,
}

#[uniffi::remote(Enum)]
pub enum StockStatus {
    InStock,
    LowStock,
    OutOfStock,
}

#[uniffi::remote(Record)]
pub struct Query {
    pub sort: Sort,
    pub text: Option<String>,
    pub category: Option<String>,
    pub min_price: Option<f64>,
    pub max_price: Option<f64>,
}

#[uniffi::remote(Enum)]
pub enum Sort {
    Id,
    PriceAsc,
    PriceDesc,
    RatingDesc,
}

#[uniffi::remote(Enum)]
pub enum IngestResult {
    Ingested { accepted: u64, rejected: u64 },
    HttpStatus(u16),
    UnknownRequest,
    InvalidJson,
    NotAProductPage,
    StorageFailed,
}

#[uniffi::remote(Enum)]
pub enum PageResult {
    Page {
        items: Vec<ProductSummary>,
        next_cursor: Option<i64>,
    },
    InvalidSize,
    StorageFailed,
}

#[uniffi::remote(Enum)]
pub enum StatsResult {
    Stats {
        product_count: u64,
        deleted_count: u64,
    },
    StorageFailed,
}

#[uniffi::remote(Enum)]
pub enum DetailResult {
    Found(ProductDetail),
    NotFound,
    StorageFailed,
}

#[uniffi::remote(Enum)]
pub enum CategoriesResult {
    Categories(Vec<String>),
    StorageFailed,
}

#[derive(uniffi::Object)]
pub struct Core(Mutex<crate::Core>);

#[derive(uniffi::Enum)]
pub enum OpenResult {
    Opened { core: Arc<Core> },
    OpenFailed,
}

#[uniffi::export]
pub fn open_core(db_path: String, config: CoreConfig) -> OpenResult {
    match crate::Core::open(Path::new(&db_path), config) {
        Ok(core) => OpenResult::Opened {
            core: Arc::new(Core(Mutex::new(core))),
        },
        Err(_) => OpenResult::OpenFailed,
    }
}

impl Core {
    /// The core never panics while it holds the lock, so a poisoned lock still guards a sound core.
    fn core(&self) -> MutexGuard<'_, crate::Core> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

#[uniffi::export]
impl Core {
    /// A core that sends its statements to the app's `port`, writing each page the way `calls` says.
    #[uniffi::constructor]
    pub fn with_port(
        config: CoreConfig,
        port: Box<dyn StoragePort>,
        calls: PortCalls,
    ) -> Arc<Self> {
        let core = crate::Core::with_port(config, Box::new(ForeignPort(port)), calls);
        Arc::new(Core(Mutex::new(core)))
    }

    pub fn next_fetch(&self) -> Option<FetchRequest> {
        self.core().next_fetch()
    }

    pub fn ingest(&self, request_id: u64, status: u16, body: Vec<u8>) -> IngestResult {
        self.core().ingest(request_id, status, &body)
    }

    pub fn page(&self, query: Query, cursor: Option<i64>, size: i32) -> PageResult {
        self.core().page(&query, cursor, size)
    }

    pub fn stats(&self) -> StatsResult {
        self.core().stats()
    }

    pub fn detail(&self, id: i64) -> DetailResult {
        self.core().detail(id)
    }

    pub fn categories(&self) -> CategoriesResult {
        self.core().categories()
    }

    pub fn refresh(&self) {
        self.core().refresh()
    }
}

#[uniffi::remote(Record)]
pub struct ProductRow {
    pub id: i64,
    pub title: String,
    pub description: String,
    pub category: String,
    pub brand: Option<String>,
    pub price: f64,
    pub discount_percentage: f64,
    pub rating: f64,
    pub stock: i64,
    pub thumbnail: String,
    pub tags: Vec<String>,
}

#[uniffi::remote(Record)]
pub struct CoreStats {
    pub product_count: u64,
    pub deleted_count: u64,
}

#[uniffi::remote(Enum)]
pub enum PortCalls {
    Batched,
    Chatty,
}

/// `crate::StorageError` as UniFFI carries it: an error crosses only as an enum.
#[derive(Debug, PartialEq, uniffi::Error)]
pub enum StorageError {
    Failed { message: String },
}

impl std::fmt::Display for StorageError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let StorageError::Failed { message } = self;
        f.write_str(message)
    }
}

impl From<StorageError> for crate::StorageError {
    fn from(StorageError::Failed { message }: StorageError) -> Self {
        crate::StorageError { message }
    }
}

impl From<crate::StorageError> for StorageError {
    fn from(crate::StorageError { message }: crate::StorageError) -> Self {
        StorageError::Failed { message }
    }
}

impl From<uniffi::UnexpectedUniFFICallbackError> for StorageError {
    fn from(error: uniffi::UnexpectedUniFFICallbackError) -> Self {
        StorageError::Failed {
            message: error.reason,
        }
    }
}

/// Storage the app owns, implemented in the app's language; `crate::StoragePort` says what each
/// method does. A transaction crosses as `begin`, then `commit` or `rollback`, so no closure that
/// borrows the core has to outlive the call that lent it.
#[uniffi::export(callback_interface)]
pub trait StoragePort: Send + Sync {
    fn begin(&self) -> Result<(), StorageError>;
    /// Makes the writes since `begin` durable; when that fails, none of them stay.
    fn commit(&self) -> Result<(), StorageError>;
    /// Discards the writes since `begin`.
    fn rollback(&self) -> Result<(), StorageError>;
    fn upsert(&self, items: Vec<ProductRow>, generation: i64) -> Result<(), StorageError>;
    fn upsert_one(&self, item: ProductRow, generation: i64) -> Result<(), StorageError>;
    fn mark_missing_deleted(&self, generation: i64) -> Result<(), StorageError>;
    fn query(
        &self,
        query: Query,
        cursor: Option<i64>,
        limit: u32,
    ) -> Result<Vec<ProductSummary>, StorageError>;
    fn get(&self, id: i64) -> Result<Option<ProductDetail>, StorageError>;
    fn categories(&self) -> Result<Vec<String>, StorageError>;
    fn stats(&self) -> Result<CoreStats, StorageError>;
}

/// The core's `StoragePort` over the app's.
struct ForeignPort(Box<dyn StoragePort>);

impl crate::StoragePort for ForeignPort {
    fn transaction(
        &self,
        block: &mut dyn FnMut() -> Result<(), crate::StorageError>,
    ) -> Result<(), crate::StorageError> {
        self.0.begin()?;
        match block() {
            Ok(()) => Ok(self.0.commit()?),
            Err(error) => {
                self.0.rollback()?;
                Err(error)
            }
        }
    }
    fn upsert(&self, items: &[ProductRow], generation: i64) -> Result<(), crate::StorageError> {
        Ok(self.0.upsert(items.to_vec(), generation)?)
    }
    fn upsert_one(&self, item: &ProductRow, generation: i64) -> Result<(), crate::StorageError> {
        Ok(self.0.upsert_one(item.clone(), generation)?)
    }
    fn mark_missing_deleted(&self, generation: i64) -> Result<(), crate::StorageError> {
        Ok(self.0.mark_missing_deleted(generation)?)
    }
    fn query(
        &self,
        query: &Query,
        cursor: Option<i64>,
        limit: u32,
    ) -> Result<Vec<ProductSummary>, crate::StorageError> {
        Ok(self.0.query(query.clone(), cursor, limit)?)
    }
    fn get(&self, id: i64) -> Result<Option<ProductDetail>, crate::StorageError> {
        Ok(self.0.get(id)?)
    }
    fn categories(&self) -> Result<Vec<String>, crate::StorageError> {
        Ok(self.0.categories()?)
    }
    fn stats(&self) -> Result<CoreStats, crate::StorageError> {
        Ok(self.0.stats()?)
    }
}

#[uniffi::export]
pub fn no_op() {
    boundary::no_op();
}

#[uniffi::export]
pub fn echo(text: String) -> String {
    boundary::echo(text)
}

#[uniffi::export]
pub fn bytes_in(bytes: Vec<u8>) -> u64 {
    boundary::bytes_in(bytes)
}

#[uniffi::export]
pub fn records(count: u32) -> Vec<ProductSummary> {
    boundary::records(count)
}

/// `boundary::BoundaryCallback` again, with the `Send + Sync` a callback interface requires.
#[uniffi::export(callback_interface)]
pub trait BoundaryCallback: Send + Sync {
    fn on_call(&self, index: i32);
}

#[uniffi::export]
pub fn callback(times: i32, on_call: Box<dyn BoundaryCallback>) {
    boundary::callback(times, &on_call);
}

impl boundary::BoundaryCallback for Box<dyn BoundaryCallback> {
    fn on_call(&self, index: i32) {
        (**self).on_call(index);
    }
}

#[uniffi::export]
pub fn decode(body: Vec<u8>) -> IngestResult {
    workloads::decode(&body)
}
