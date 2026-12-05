//! What UniFFI exports: the core's own types, declared again as `remote` so the bindings need no
//! conversions, a `Core` object that a foreign thread can share, and the benchmarks' entry points.

use std::path::Path;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use crate::{boundary, workloads};
use crate::{
    CategoriesResult, CoreConfig, DetailResult, FetchRequest, IngestResult, PageResult,
    ProductDetail, ProductSummary, Query, RatingBucket, Sort, StatsResult, StockStatus,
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
