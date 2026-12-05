mod support;

use std::sync::{Arc, Mutex};

use shared_core::{
    Core, CoreConfig, CoreStats, PortCalls, ProductDetail, ProductRow, ProductSummary, Query,
    StorageError, StoragePort,
};
use support::rusqlite_test_port;

const THREE_PRODUCTS: &str = r#"{"products": [
    {"id": 1, "title": "Essence Mascara", "description": "Lash mascara", "category": "beauty",
     "price": 9.99, "discountPercentage": 7.5, "rating": 4.5, "stock": 5, "thumbnail": "1.png", "tags": []},
    {"id": 2, "title": "Eyeshadow Palette", "description": "Palette", "category": "beauty",
     "price": 19, "discountPercentage": 5, "rating": 4, "stock": 12, "thumbnail": "2.png", "tags": []},
    {"id": 3, "title": "Powder Canister", "description": "Powder", "category": "beauty",
     "price": 14.99, "discountPercentage": 10, "rating": 3.8, "stock": 0, "thumbnail": "3.png", "tags": []}
], "total": 194}"#;

/// The rusqlite test port, logging each `upsert` and `upsert_one`, and where each transaction begins and ends.
struct CountingPort {
    port: Box<dyn StoragePort>,
    calls: Arc<Mutex<Vec<&'static str>>>,
}

impl CountingPort {
    fn log(&self, call: &'static str) {
        self.calls
            .lock()
            .expect("the log is not poisoned")
            .push(call);
    }
}

impl StoragePort for CountingPort {
    fn transaction(
        &self,
        block: &mut dyn FnMut() -> Result<(), StorageError>,
    ) -> Result<(), StorageError> {
        self.log("begin");
        let result = self.port.transaction(block);
        self.log("end");
        result
    }
    fn upsert(&self, items: &[ProductRow], generation: i64) -> Result<(), StorageError> {
        self.log("upsert");
        self.port.upsert(items, generation)
    }
    fn upsert_one(&self, item: &ProductRow, generation: i64) -> Result<(), StorageError> {
        self.log("upsert_one");
        self.port.upsert_one(item, generation)
    }
    fn mark_missing_deleted(&self, generation: i64) -> Result<(), StorageError> {
        self.port.mark_missing_deleted(generation)
    }
    fn query(
        &self,
        query: &Query,
        cursor: Option<i64>,
        limit: u32,
    ) -> Result<Vec<ProductSummary>, StorageError> {
        self.port.query(query, cursor, limit)
    }
    fn get(&self, id: i64) -> Result<Option<ProductDetail>, StorageError> {
        self.port.get(id)
    }
    fn categories(&self) -> Result<Vec<String>, StorageError> {
        self.port.categories()
    }
    fn stats(&self) -> Result<CoreStats, StorageError> {
        self.port.stats()
    }
}

#[test]
fn batched_ingest_of_a_three_product_page_makes_one_upsert_inside_one_transaction() {
    let log = Arc::new(Mutex::new(Vec::new()));
    let port = CountingPort {
        port: rusqlite_test_port(),
        calls: Arc::clone(&log),
    };
    let config = CoreConfig {
        base_url: "https://example.com/products".into(),
        page_size: 3,
    };
    let mut core = Core::with_port(config, Box::new(port), PortCalls::Batched);

    core.ingest(1, 200, THREE_PRODUCTS.as_bytes());

    assert_eq!(
        log.lock().expect("the log is not poisoned").split_off(0),
        vec!["begin", "upsert", "end"]
    );
}

#[test]
fn chatty_ingest_of_a_three_product_page_makes_three_upsert_ones_inside_one_transaction() {
    let log = Arc::new(Mutex::new(Vec::new()));
    let port = CountingPort {
        port: rusqlite_test_port(),
        calls: Arc::clone(&log),
    };
    let config = CoreConfig {
        base_url: "https://example.com/products".into(),
        page_size: 3,
    };
    let mut core = Core::with_port(config, Box::new(port), PortCalls::Chatty);

    core.ingest(1, 200, THREE_PRODUCTS.as_bytes());

    assert_eq!(
        log.lock().expect("the log is not poisoned").split_off(0),
        vec!["begin", "upsert_one", "upsert_one", "upsert_one", "end"]
    );
}
