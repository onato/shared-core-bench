use std::path::Path;

use rusqlite::Connection;
use shared_core::{
    CategoriesResult, Core, CoreConfig, DetailResult, FetchRequest, IngestResult, PageResult,
    Query, StatsResult,
};

const TWO_PRODUCTS: &str = r#"{"products": [
    {"id": 1, "title": "Essence Mascara", "description": "Lash mascara", "category": "beauty",
     "brand": "Essence", "price": 9.99, "discountPercentage": 7.5, "rating": 4.5, "stock": 5,
     "thumbnail": "https://cdn.dummyjson.com/1.png", "tags": ["beauty", "mascara"]},
    {"id": 2, "title": "Eyeshadow Palette", "description": "Palette", "category": "beauty",
     "price": 19, "discountPercentage": 5, "rating": 4, "stock": 12,
     "thumbnail": "https://cdn.dummyjson.com/2.png", "tags": ["beauty"]}
], "total": 194}"#;

const PRODUCT_3_ENDING_THE_WALK: &str = r#"{"products": [
    {"id": 3, "title": "Powder Canister", "description": "Powder", "category": "beauty",
     "price": 14.99, "discountPercentage": 10, "rating": 3.8, "stock": 0,
     "thumbnail": "https://cdn.dummyjson.com/3.png", "tags": []}
], "total": 1}"#;

fn open(db_path: &Path) -> Core {
    Core::open(
        db_path,
        CoreConfig {
            base_url: "https://example.com/products".into(),
            page_size: 10,
        },
    )
    .expect("the database opens")
}

#[test]
fn a_database_reopened_at_the_same_path_still_counts_the_products_ingested_before() {
    let dir = tempfile::tempdir().expect("a temp dir");
    let db_path = dir.path().join("products.db");
    let mut core = open(&db_path);
    assert_eq!(
        core.ingest(1, 200, TWO_PRODUCTS.as_bytes()),
        IngestResult::Ingested {
            accepted: 2,
            rejected: 0
        }
    );
    drop(core);

    let reopened = open(&db_path);

    assert_eq!(
        reopened.stats(),
        StatsResult::Stats {
            product_count: 2,
            deleted_count: 0
        }
    );
}

#[test]
fn an_ingest_whose_write_fails_stores_none_of_the_page_and_leaves_the_request_pending() {
    let dir = tempfile::tempdir().expect("a temp dir");
    let db_path = dir.path().join("products.db");
    let mut core = open(&db_path);
    // Each product's row is written before its tags, so the failure comes partway through the page.
    Connection::open(&db_path)
        .and_then(|other| other.execute_batch("DROP TABLE product_tag"))
        .expect("another connection drops the tag table");

    assert_eq!(
        core.ingest(1, 200, TWO_PRODUCTS.as_bytes()),
        IngestResult::StorageFailed
    );
    assert_eq!(
        core.stats(),
        StatsResult::Stats {
            product_count: 0,
            deleted_count: 0
        }
    );
    assert_eq!(
        core.next_fetch(),
        Some(FetchRequest {
            request_id: 1,
            url: "https://example.com/products?limit=10&skip=0".into()
        })
    );
}

#[test]
fn an_ingest_whose_soft_delete_fails_returns_storage_failed_and_stores_none_of_its_page() {
    let dir = tempfile::tempdir().expect("a temp dir");
    let db_path = dir.path().join("products.db");
    let mut core = open(&db_path);
    let two_products_ending_the_walk = TWO_PRODUCTS.replace("194", "2");
    assert_eq!(
        core.ingest(1, 200, two_products_ending_the_walk.as_bytes()),
        IngestResult::Ingested {
            accepted: 2,
            rejected: 0
        }
    );
    core.refresh();
    // The upsert replaces rows, so only the soft delete updates one.
    Connection::open(&db_path)
        .and_then(|other| {
            other.execute_batch(
                "CREATE TRIGGER no_updates BEFORE UPDATE ON product BEGIN SELECT RAISE(ABORT, 'no updates'); END",
            )
        })
        .expect("another connection forbids updates");

    assert_eq!(
        core.ingest(3, 200, PRODUCT_3_ENDING_THE_WALK.as_bytes()),
        IngestResult::StorageFailed
    );
    assert_eq!(core.detail(3), DetailResult::NotFound);
    assert_eq!(
        core.stats(),
        StatsResult::Stats {
            product_count: 2,
            deleted_count: 0
        }
    );
}

#[test]
fn stats_on_a_database_that_cannot_be_read_returns_storage_failed() {
    let dir = tempfile::tempdir().expect("a temp dir");
    let db_path = dir.path().join("products.db");
    let core = open(&db_path);
    Connection::open(&db_path)
        .and_then(|other| other.execute_batch("DROP TABLE product"))
        .expect("another connection drops the product table");

    assert_eq!(core.stats(), StatsResult::StorageFailed);
}

#[test]
fn detail_on_a_database_that_cannot_be_read_returns_storage_failed() {
    let dir = tempfile::tempdir().expect("a temp dir");
    let db_path = dir.path().join("products.db");
    let core = open(&db_path);
    Connection::open(&db_path)
        .and_then(|other| other.execute_batch("DROP TABLE product"))
        .expect("another connection drops the product table");

    assert_eq!(core.detail(1), DetailResult::StorageFailed);
}

#[test]
fn page_on_a_database_that_cannot_be_read_returns_storage_failed() {
    let dir = tempfile::tempdir().expect("a temp dir");
    let db_path = dir.path().join("products.db");
    let core = open(&db_path);
    Connection::open(&db_path)
        .and_then(|other| other.execute_batch("DROP TABLE product"))
        .expect("another connection drops the product table");

    assert_eq!(
        core.page(&Query::default(), None, 20),
        PageResult::StorageFailed
    );
}

#[test]
fn categories_on_a_database_that_cannot_be_read_returns_storage_failed() {
    let dir = tempfile::tempdir().expect("a temp dir");
    let db_path = dir.path().join("products.db");
    let core = open(&db_path);
    Connection::open(&db_path)
        .and_then(|other| other.execute_batch("DROP TABLE product"))
        .expect("another connection drops the product table");

    assert_eq!(core.categories(), CategoriesResult::StorageFailed);
}
