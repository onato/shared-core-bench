mod support;

use std::path::Path;

use contract_runner::{run_all, ContractCore};
use serde_json::{json, Value};
use shared_core::{
    CategoriesResult, Core, CoreConfig, DetailResult, IngestResult, OpenFailed, PageResult,
    PortCalls, ProductDetail, ProductSummary, Query, RatingBucket, Sort, StatsResult, StockStatus,
};
use support::rusqlite_test_port;

/// Maps the contract's JSON onto the Rust core: the twin of core-kmp's `KmpContractCore`.
struct RustContractCore {
    core: Core,
}

fn config() -> CoreConfig {
    CoreConfig {
        base_url: "https://dummyjson.com/products".into(),
        page_size: 20,
    }
}

impl RustContractCore {
    fn embedded() -> Self {
        RustContractCore {
            core: Core::open(Path::new(":memory:"), config()).expect("an in-memory database opens"),
        }
    }

    fn on_port(calls: PortCalls) -> Self {
        RustContractCore {
            core: Core::with_port(config(), rusqlite_test_port(), calls),
        }
    }
}

fn error_result(code: &str) -> Value {
    json!({ "error": code })
}

/// A page's query; older cases omit it or any of its fields.
fn query(args: &Value) -> Query {
    let text = |field: &str| args[field].as_str().map(String::from);
    Query {
        text: text("text"),
        category: text("category"),
        min_price: args["minPrice"].as_f64(),
        max_price: args["maxPrice"].as_f64(),
        sort: match args["sort"].as_str() {
            Some("price-asc") => Sort::PriceAsc,
            Some("price-desc") => Sort::PriceDesc,
            Some("rating-desc") => Sort::RatingDesc,
            _ => Sort::Id,
        },
    }
}

fn summary_json(summary: ProductSummary) -> Value {
    json!({
        "id": summary.id,
        "title": summary.title,
        "price": summary.price,
        "discountedPrice": summary.discounted_price,
        "rating": summary.rating,
        "thumbnail": summary.thumbnail,
    })
}

fn detail_json(detail: ProductDetail) -> Value {
    json!({
        "id": detail.id,
        "title": detail.title,
        "description": detail.description,
        "category": detail.category,
        "brand": detail.brand,
        "price": detail.price,
        "discountPercentage": detail.discount_percentage,
        "discountedPrice": detail.discounted_price,
        "rating": detail.rating,
        "ratingBucket": match detail.rating_bucket {
            RatingBucket::Excellent => "excellent",
            RatingBucket::Good => "good",
            RatingBucket::Fair => "fair",
            RatingBucket::Poor => "poor",
        },
        "stock": detail.stock,
        "stockStatus": match detail.stock_status {
            StockStatus::InStock => "in-stock",
            StockStatus::LowStock => "low-stock",
            StockStatus::OutOfStock => "out-of-stock",
        },
        "thumbnail": detail.thumbnail,
        "tags": detail.tags,
    })
}

impl ContractCore for RustContractCore {
    fn ingest(&mut self, args: &Value) -> Value {
        let request_id = args["requestId"].as_u64().expect("an integer requestId");
        let status = args["status"].as_u64().expect("an integer status");
        let body = args["body"].as_str().expect("a string body");
        let status = u16::try_from(status).expect("an HTTP status");
        match self.core.ingest(request_id, status, body.as_bytes()) {
            IngestResult::Ingested { accepted, rejected } => {
                json!({ "accepted": accepted, "rejected": rejected })
            }
            IngestResult::HttpStatus(status) => json!({ "error": "http-status", "status": status }),
            IngestResult::UnknownRequest => error_result("unknown-request"),
            IngestResult::InvalidJson => error_result("invalid-json"),
            IngestResult::NotAProductPage => error_result("not-a-product-page"),
            IngestResult::StorageFailed => error_result("storage-failed"),
        }
    }
    fn page(&mut self, args: &Value) -> Value {
        let cursor = args["cursor"].as_i64();
        let size = args["size"].as_i64().expect("an integer size");
        let size = i32::try_from(size).expect("a size that fits an i32");
        match self.core.page(&query(&args["query"]), cursor, size) {
            PageResult::Page { items, next_cursor } => json!({
                "items": items.into_iter().map(summary_json).collect::<Vec<_>>(),
                "nextCursor": next_cursor,
            }),
            PageResult::InvalidSize => error_result("invalid-page-size"),
            PageResult::StorageFailed => error_result("storage-failed"),
        }
    }
    fn next_fetch(&mut self, _args: &Value) -> Value {
        match self.core.next_fetch() {
            Some(request) => json!({ "requestId": request.request_id, "url": request.url }),
            None => Value::Null,
        }
    }
    fn detail(&mut self, args: &Value) -> Value {
        let id = args["id"].as_i64().expect("an integer id");
        match self.core.detail(id) {
            DetailResult::Found(detail) => detail_json(detail),
            DetailResult::NotFound => Value::Null,
            DetailResult::StorageFailed => error_result("storage-failed"),
        }
    }
    fn stats(&mut self, _args: &Value) -> Value {
        match self.core.stats() {
            StatsResult::Stats {
                product_count,
                deleted_count,
            } => json!({ "productCount": product_count, "deletedCount": deleted_count }),
            StatsResult::StorageFailed => error_result("storage-failed"),
        }
    }
    fn refresh(&mut self, _args: &Value) -> Value {
        self.core.refresh();
        Value::Null
    }
    fn categories(&mut self, _args: &Value) -> Value {
        match self.core.categories() {
            CategoriesResult::Categories(names) => json!(names),
            CategoriesResult::StorageFailed => error_result("storage-failed"),
        }
    }
}

fn assert_cases_pass(new_core: impl FnMut() -> RustContractCore) {
    let crate_dir = Path::new(env!("CARGO_MANIFEST_DIR"));
    let result = run_all(
        &crate_dir.join("../contract/cases"),
        &crate_dir.join("contract-pending"),
        |db_path| match Core::open(db_path, config()) {
            Ok(_) => todo!("no contract case opens a core yet"),
            Err(OpenFailed) => error_result("open-failed"),
        },
        new_core,
    );
    if let Err(failures) = result {
        panic!("{failures}");
    }
}

#[test]
fn every_contract_case_passes_but_the_pending_ones() {
    assert_cases_pass(RustContractCore::embedded);
}

#[test]
fn every_contract_case_passes_on_the_batched_storage_port() {
    assert_cases_pass(|| RustContractCore::on_port(PortCalls::Batched));
}

#[test]
fn every_contract_case_passes_on_the_chatty_storage_port() {
    assert_cases_pass(|| RustContractCore::on_port(PortCalls::Chatty));
}
