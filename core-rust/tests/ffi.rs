mod support;

use std::sync::{Arc, Mutex};

use shared_core::ffi::{self, open_core, Core, OpenResult};
use shared_core::{
    CategoriesResult, CoreConfig, CoreStats, DetailResult, IngestResult, PageResult, PortCalls,
    ProductDetail, ProductRow, ProductSummary, Query, RatingBucket, StatsResult, StockStatus,
    StoragePort,
};
use support::rusqlite_test_port;

const TWO_PRODUCTS: &str = r#"{"products": [
    {"id": 1, "title": "Essence Mascara", "description": "Lash mascara", "category": "beauty",
     "price": 9.99, "discountPercentage": 7.5, "rating": 4.5, "stock": 5,
     "thumbnail": "1.png", "tags": []},
    {"id": 2, "title": "Eyeshadow Palette", "description": "Palette", "category": "beauty",
     "price": 19, "discountPercentage": 5, "rating": 4, "stock": 12,
     "thumbnail": "2.png", "tags": []}
], "total": 194}"#;

fn config() -> CoreConfig {
    CoreConfig {
        base_url: "https://example.com/products".into(),
        page_size: 2,
    }
}

fn opened(result: OpenResult) -> Arc<Core> {
    match result {
        OpenResult::Opened { core } => core,
        OpenResult::OpenFailed => panic!("the core didn't open"),
    }
}

fn core_holding_two_products(dir: &tempfile::TempDir) -> Arc<Core> {
    let db_path = dir.path().join("products.db");
    let core = opened(open_core(db_path.to_string_lossy().into(), config()));
    let request = core.next_fetch().expect("a first page to fetch");
    core.ingest(request.request_id, 200, TWO_PRODUCTS.as_bytes().to_vec());
    core
}

#[test]
fn a_core_opened_on_a_temp_path_pages_the_products_it_ingested() {
    let dir = tempfile::tempdir().expect("a temp dir");
    let db_path = dir.path().join("products.db");
    let core = opened(open_core(db_path.to_string_lossy().into(), config()));

    let request = core.next_fetch().expect("a first page to fetch");
    let ingested = core.ingest(request.request_id, 200, TWO_PRODUCTS.as_bytes().to_vec());

    assert_eq!(
        ingested,
        IngestResult::Ingested {
            accepted: 2,
            rejected: 0
        }
    );
    assert_eq!(
        core.page(Query::default(), None, 1),
        PageResult::Page {
            items: vec![ProductSummary {
                id: 1,
                title: "Essence Mascara".into(),
                price: 9.99,
                discounted_price: 9.24,
                rating: 4.5,
                thumbnail: "1.png".into(),
            }],
            next_cursor: Some(1),
        }
    );
}

#[test]
fn opening_a_core_in_a_directory_that_does_not_exist_is_open_failed() {
    let dir = tempfile::tempdir().expect("a temp dir");
    let db_path = dir.path().join("missing").join("products.db");

    let result = open_core(db_path.to_string_lossy().into(), config());

    let OpenResult::OpenFailed = result else {
        panic!("expected OpenFailed, but the core opened");
    };
}

#[test]
fn stats_detail_and_categories_report_the_ingested_page() {
    let dir = tempfile::tempdir().expect("a temp dir");
    let core = core_holding_two_products(&dir);

    assert_eq!(
        core.stats(),
        StatsResult::Stats {
            product_count: 2,
            deleted_count: 0
        }
    );
    assert_eq!(
        core.detail(2),
        DetailResult::Found(ProductDetail {
            id: 2,
            title: "Eyeshadow Palette".into(),
            description: "Palette".into(),
            category: "beauty".into(),
            brand: None,
            price: 19.0,
            discount_percentage: 5.0,
            discounted_price: 18.05,
            rating: 4.0,
            rating_bucket: RatingBucket::Good,
            stock: 12,
            stock_status: StockStatus::InStock,
            thumbnail: "2.png".into(),
            tags: vec![],
        })
    );
    assert_eq!(
        core.categories(),
        CategoriesResult::Categories(vec!["beauty".into()])
    );
}

#[test]
fn refresh_restarts_the_walk_at_the_first_page() {
    let dir = tempfile::tempdir().expect("a temp dir");
    let core = core_holding_two_products(&dir);
    let first_page_url = "https://example.com/products?limit=2&skip=0";
    assert_ne!(
        core.next_fetch().map(|request| request.url).as_deref(),
        Some(first_page_url)
    );

    core.refresh();

    assert_eq!(
        core.next_fetch().map(|request| request.url).as_deref(),
        Some(first_page_url)
    );
}

/// The exported port, implemented in Rust over the rusqlite test port as the app implements it in
/// Kotlin. It logs the transaction calls instead of making them, since the rusqlite port takes a
/// transaction only as a block.
struct RustPort {
    port: Mutex<Box<dyn StoragePort>>,
    failing_upserts: bool,
    transaction_calls: Arc<Mutex<Vec<&'static str>>>,
}

impl Default for RustPort {
    fn default() -> Self {
        RustPort {
            port: Mutex::new(rusqlite_test_port()),
            failing_upserts: false,
            transaction_calls: Arc::default(),
        }
    }
}

impl RustPort {
    fn on_port<T>(&self, call: impl FnOnce(&dyn StoragePort) -> T) -> T {
        call(self.port.lock().expect("not poisoned").as_ref())
    }

    fn log(&self, call: &'static str) -> Result<(), ffi::StorageError> {
        self.transaction_calls
            .lock()
            .expect("not poisoned")
            .push(call);
        Ok(())
    }
}

fn failed(shared_core::StorageError { message }: shared_core::StorageError) -> ffi::StorageError {
    ffi::StorageError::Failed { reason: message }
}

impl ffi::StoragePort for RustPort {
    fn begin(&self) -> Result<(), ffi::StorageError> {
        self.log("begin")
    }
    fn commit(&self) -> Result<(), ffi::StorageError> {
        self.log("commit")
    }
    fn rollback(&self) -> Result<(), ffi::StorageError> {
        self.log("rollback")
    }
    fn upsert(&self, items: Vec<ProductRow>, generation: i64) -> Result<(), ffi::StorageError> {
        if self.failing_upserts {
            let reason = "disk full".into();
            return Err(ffi::StorageError::Failed { reason });
        }
        self.on_port(|port| port.upsert(&items, generation))
            .map_err(failed)
    }
    fn upsert_one(&self, item: ProductRow, generation: i64) -> Result<(), ffi::StorageError> {
        self.on_port(|port| port.upsert_one(&item, generation))
            .map_err(failed)
    }
    fn mark_missing_deleted(&self, generation: i64) -> Result<(), ffi::StorageError> {
        self.on_port(|port| port.mark_missing_deleted(generation))
            .map_err(failed)
    }
    fn query(
        &self,
        query: Query,
        cursor: Option<i64>,
        limit: u32,
    ) -> Result<Vec<ProductSummary>, ffi::StorageError> {
        self.on_port(|port| port.query(&query, cursor, limit))
            .map_err(failed)
    }
    fn get(&self, id: i64) -> Result<Option<ProductDetail>, ffi::StorageError> {
        self.on_port(|port| port.get(id)).map_err(failed)
    }
    fn categories(&self) -> Result<Vec<String>, ffi::StorageError> {
        self.on_port(|port| port.categories()).map_err(failed)
    }
    fn stats(&self) -> Result<CoreStats, ffi::StorageError> {
        self.on_port(|port| port.stats()).map_err(failed)
    }
}

fn summary(id: i64, title: &str, price: f64, discounted_price: f64, rating: f64) -> ProductSummary {
    ProductSummary {
        id,
        title: title.into(),
        price,
        discounted_price,
        rating,
        thumbnail: format!("{id}.png"),
    }
}

fn both_products_in_one_page() -> PageResult {
    PageResult::Page {
        items: vec![
            summary(1, "Essence Mascara", 9.99, 9.24, 4.5),
            summary(2, "Eyeshadow Palette", 19.0, 18.05, 4.0),
        ],
        next_cursor: None,
    }
}

fn core_on_port_holding_two_products(port: RustPort, calls: PortCalls) -> Arc<Core> {
    let core = Core::with_port(config(), Box::new(port), calls);
    let request = core.next_fetch().expect("a first page to fetch");
    core.ingest(request.request_id, 200, TWO_PRODUCTS.as_bytes().to_vec());
    core
}

fn page_of_two_stored_through(calls: PortCalls) -> PageResult {
    core_on_port_holding_two_products(RustPort::default(), calls).page(Query::default(), None, 2)
}

#[test]
fn a_core_on_a_foreign_port_stores_a_page_batched_and_pages_it() {
    assert_eq!(
        page_of_two_stored_through(PortCalls::Batched),
        both_products_in_one_page()
    );
}

#[test]
fn a_core_on_a_foreign_port_stores_a_page_chatty_and_pages_it() {
    assert_eq!(
        page_of_two_stored_through(PortCalls::Chatty),
        both_products_in_one_page()
    );
}

#[test]
fn a_page_stored_through_a_foreign_port_is_begun_and_committed() {
    let port = RustPort::default();
    let transaction_calls = Arc::clone(&port.transaction_calls);

    core_on_port_holding_two_products(port, PortCalls::Batched);

    assert_eq!(
        *transaction_calls.lock().expect("not poisoned"),
        ["begin", "commit"]
    );
}

#[test]
fn ingest_through_a_foreign_port_whose_transaction_block_fails_is_storage_failed() {
    let port = RustPort {
        failing_upserts: true,
        ..RustPort::default()
    };
    let transaction_calls = Arc::clone(&port.transaction_calls);
    let core = Core::with_port(config(), Box::new(port), PortCalls::Batched);
    let request = core.next_fetch().expect("a first page to fetch");

    let ingested = core.ingest(request.request_id, 200, TWO_PRODUCTS.as_bytes().to_vec());

    assert_eq!(ingested, IngestResult::StorageFailed);
    assert_eq!(
        *transaction_calls.lock().expect("not poisoned"),
        ["begin", "rollback"]
    );
}

#[test]
fn stats_detail_and_categories_through_a_foreign_port_report_the_ingested_page() {
    let core = core_on_port_holding_two_products(RustPort::default(), PortCalls::Batched);

    assert_eq!(
        core.stats(),
        StatsResult::Stats {
            product_count: 2,
            deleted_count: 0
        }
    );
    let DetailResult::Found(detail) = core.detail(2) else {
        panic!("expected product 2 to be found");
    };
    assert_eq!(detail.title, "Eyeshadow Palette");
    assert_eq!(
        core.categories(),
        CategoriesResult::Categories(vec!["beauty".into()])
    );
}

#[test]
fn a_walk_ending_through_a_foreign_port_soft_deletes_the_products_it_did_not_see() {
    let core = core_on_port_holding_two_products(RustPort::default(), PortCalls::Batched);
    core.refresh();
    let second_walk = core.next_fetch().expect("a first page to fetch");
    let only_the_mascara = r#"{"products": [
        {"id": 1, "title": "Essence Mascara", "description": "Lash mascara", "category": "beauty",
         "price": 9.99, "discountPercentage": 7.5, "rating": 4.5, "stock": 5,
         "thumbnail": "1.png", "tags": []}
    ], "total": 1}"#;

    core.ingest(
        second_walk.request_id,
        200,
        only_the_mascara.as_bytes().to_vec(),
    );

    assert_eq!(
        core.stats(),
        StatsResult::Stats {
            product_count: 2,
            deleted_count: 1
        }
    );
}

#[test]
fn an_unexpected_foreign_exception_is_a_storage_error_carrying_its_reason() {
    let unexpected = uniffi::UnexpectedUniFFICallbackError::new("NullPointerException");

    assert_eq!(
        ffi::StorageError::from(unexpected),
        ffi::StorageError::Failed {
            reason: "NullPointerException".into()
        }
    );
}

#[test]
fn a_storage_error_reads_as_its_message() {
    let error = ffi::StorageError::Failed {
        reason: "disk full".into(),
    };

    assert_eq!(error.to_string(), "disk full");
}

#[test]
fn the_boundary_probes_cross_the_ffi_and_return_what_they_were_given() {
    ffi::no_op();

    assert_eq!(ffi::echo("héllo".into()), "héllo");
    assert_eq!(ffi::bytes_in(vec![1, 2, 3, 4, 5]), 5);
    assert_eq!(
        ffi::records(3)
            .iter()
            .map(|record| record.id)
            .collect::<Vec<_>>(),
        vec![1, 2, 3]
    );
}

struct Recorder(Arc<Mutex<Vec<i32>>>);

impl ffi::BoundaryCallback for Recorder {
    fn on_call(&self, index: i32) {
        self.0.lock().expect("an unpoisoned lock").push(index);
    }
}

#[test]
fn callback_calls_a_rust_boundary_callback_once_per_index() {
    let calls = Arc::new(Mutex::new(Vec::new()));

    ffi::callback(3, Box::new(Recorder(Arc::clone(&calls))));

    assert_eq!(*calls.lock().expect("an unpoisoned lock"), vec![0, 1, 2]);
}

#[test]
fn decode_of_a_two_product_page_accepts_both() {
    assert_eq!(
        ffi::decode(TWO_PRODUCTS.as_bytes().to_vec()),
        IngestResult::Ingested {
            accepted: 2,
            rejected: 0
        }
    );
}
