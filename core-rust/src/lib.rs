#![forbid(unsafe_code)]

pub mod boundary;
pub mod ffi;
mod ingest;
mod product;
mod query;
mod remote_paging;
mod storage;
mod storage_port;
pub mod workloads;

use std::path::Path;

pub use product::{ProductDetail, ProductRow, ProductSummary, RatingBucket, StockStatus};
pub use query::{Query, Sort};
use remote_paging::RemotePaging;
pub use storage::EmbeddedStorage;
pub use storage_port::{CoreStats, PortCalls, StorageError, StoragePort};

pub fn core_version() -> &'static str {
    env!("CARGO_PKG_VERSION")
}

pub struct CoreConfig {
    pub base_url: String,
    pub page_size: u64,
}

#[derive(Debug, PartialEq)]
pub struct FetchRequest {
    pub request_id: u64,
    pub url: String,
}

#[derive(Debug, PartialEq)]
pub enum IngestResult {
    Ingested { accepted: u64, rejected: u64 },
    HttpStatus(u16),
    UnknownRequest,
    InvalidJson,
    NotAProductPage,
    StorageFailed,
}

#[derive(Debug, PartialEq)]
pub enum StatsResult {
    Stats {
        product_count: u64,
        deleted_count: u64,
    },
    StorageFailed,
}

#[derive(Debug, PartialEq)]
pub enum PageResult {
    Page {
        items: Vec<ProductSummary>,
        next_cursor: Option<i64>,
    },
    InvalidSize,
    StorageFailed,
}

#[derive(Debug, PartialEq)]
pub enum DetailResult {
    Found(ProductDetail),
    NotFound,
    StorageFailed,
}

#[derive(Debug, PartialEq)]
pub enum CategoriesResult {
    Categories(Vec<String>),
    StorageFailed,
}

/// The database at the path `Core::open` was given could not be opened.
#[derive(Debug, PartialEq)]
pub struct OpenFailed;

pub struct Core {
    paging: RemotePaging,
    storage: Box<dyn StoragePort>,
    calls: PortCalls,
}

impl Core {
    pub fn open(db_path: &Path, config: CoreConfig) -> Result<Self, OpenFailed> {
        let storage = EmbeddedStorage::open(db_path).map_err(|_| OpenFailed)?;
        Ok(Core::with_port(
            config,
            Box::new(storage),
            PortCalls::Batched,
        ))
    }

    /// A core that sends its statements to `port` instead of a database of its own, writing each
    /// ingested page the way `calls` says.
    pub fn with_port(config: CoreConfig, port: Box<dyn StoragePort>, calls: PortCalls) -> Self {
        Core {
            paging: RemotePaging::new(config.base_url, config.page_size),
            storage: port,
            calls,
        }
    }

    pub fn next_fetch(&self) -> Option<FetchRequest> {
        self.paging.next()
    }

    /// Starts a new walk of the remote API from its first page.
    pub fn refresh(&mut self) {
        self.paging.restart();
    }

    pub fn ingest(&mut self, request_id: u64, status: u16, body: &[u8]) -> IngestResult {
        if !self.paging.is_pending(request_id) {
            return IngestResult::UnknownRequest;
        }
        if !(200..300).contains(&status) {
            return IngestResult::HttpStatus(status);
        }
        let page = match ingest::decode_page(body) {
            Ok(page) => page,
            Err(error) => return error,
        };
        if self.store(&page.products, page.total).is_err() {
            return IngestResult::StorageFailed;
        }
        self.paging.advance(page.total);
        IngestResult::Ingested {
            accepted: page.products.len() as u64,
            rejected: page.rejected,
        }
    }

    pub fn stats(&self) -> StatsResult {
        match self.storage.stats() {
            Ok(CoreStats {
                product_count,
                deleted_count,
            }) => StatsResult::Stats {
                product_count,
                deleted_count,
            },
            Err(_) => StatsResult::StorageFailed,
        }
    }

    /// Up to `size` products after `cursor` in `query`'s order; `next_cursor` is set only when more follow.
    pub fn page(&self, query: &Query, cursor: Option<i64>, size: i32) -> PageResult {
        let Ok(limit @ 1..) = u32::try_from(size) else {
            return PageResult::InvalidSize;
        };
        // One row past the page tells whether another page follows.
        match self.storage.query(query, cursor, limit + 1) {
            Ok(mut items) => {
                let more = items.len() > limit as usize;
                items.truncate(limit as usize);
                let next_cursor = items.last().filter(|_| more).map(|item| item.id);
                PageResult::Page { items, next_cursor }
            }
            Err(_) => PageResult::StorageFailed,
        }
    }

    pub fn detail(&self, id: i64) -> DetailResult {
        match self.storage.get(id) {
            Ok(Some(detail)) => DetailResult::Found(detail),
            Ok(None) => DetailResult::NotFound,
            Err(_) => DetailResult::StorageFailed,
        }
    }

    /// The categories of the stored products, sorted and distinct.
    pub fn categories(&self) -> CategoriesResult {
        match self.storage.categories() {
            Ok(names) => CategoriesResult::Categories(names),
            Err(_) => CategoriesResult::StorageFailed,
        }
    }

    /// Writes `rows` as seen by the current walk in one transaction; the page that ends the walk
    /// also soft-deletes every product the walk didn't see.
    fn store(&self, rows: &[ProductRow], total: Option<u64>) -> Result<(), StorageError> {
        let generation = self.paging.generation();
        let ends_walk = self.paging.is_last_page(total);
        self.storage.transaction(&mut || {
            match self.calls {
                PortCalls::Batched => self.storage.upsert(rows, generation)?,
                PortCalls::Chatty => {
                    for row in rows {
                        self.storage.upsert_one(row, generation)?;
                    }
                }
            }
            if ends_walk {
                self.storage.mark_missing_deleted(generation)?;
            }
            Ok(())
        })
    }
}

uniffi::setup_scaffolding!();
