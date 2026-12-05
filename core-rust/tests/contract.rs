use std::path::Path;

use contract_runner::{run_all, ContractCore};
use serde_json::{json, Value};
use shared_core::{Core, CoreConfig, IngestResult, StatsResult};

/// Maps the contract's JSON onto the Rust core: the twin of core-kmp's `KmpContractCore`.
struct RustContractCore {
    core: Core,
}

impl RustContractCore {
    fn new() -> Self {
        RustContractCore {
            core: Core::open(
                Path::new(":memory:"),
                CoreConfig {
                    base_url: "https://dummyjson.com/products".into(),
                    page_size: 20,
                },
            )
            .expect("an in-memory database opens"),
        }
    }
}

fn error_result(code: &str) -> Value {
    json!({ "error": code })
}

fn not_implemented() -> Value {
    error_result("not-implemented")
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
    fn page(&mut self, _args: &Value) -> Value {
        not_implemented()
    }
    fn next_fetch(&mut self, _args: &Value) -> Value {
        match self.core.next_fetch() {
            Some(request) => json!({ "requestId": request.request_id, "url": request.url }),
            None => Value::Null,
        }
    }
    fn detail(&mut self, _args: &Value) -> Value {
        not_implemented()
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
        not_implemented()
    }
    fn categories(&mut self, _args: &Value) -> Value {
        not_implemented()
    }
}

#[test]
fn every_contract_case_passes_but_the_pending_ones() {
    let crate_dir = Path::new(env!("CARGO_MANIFEST_DIR"));
    let result = run_all(
        &crate_dir.join("../contract/cases"),
        &crate_dir.join("contract-pending"),
        RustContractCore::new,
    );
    if let Err(failures) = result {
        panic!("{failures}");
    }
}
