use std::sync::{Arc, Mutex};

use shared_core::ffi::{self, open_core, Core, OpenResult};
use shared_core::{
    CategoriesResult, CoreConfig, DetailResult, IngestResult, PageResult, ProductDetail,
    ProductSummary, Query, RatingBucket, StatsResult, StockStatus,
};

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
