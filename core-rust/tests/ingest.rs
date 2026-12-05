use std::path::Path;

use shared_core::{Core, CoreConfig, FetchRequest, IngestResult};

const PAGE: &[u8] = br#"{"products": [], "total": 194}"#;

fn core() -> Core {
    Core::open(
        Path::new(":memory:"),
        CoreConfig {
            base_url: "https://example.com/products".into(),
            page_size: 10,
        },
    )
    .expect("an in-memory database opens")
}

fn first_request() -> Option<FetchRequest> {
    Some(FetchRequest {
        request_id: 1,
        url: "https://example.com/products?limit=10&skip=0".into(),
    })
}

#[test]
fn ingest_rejects_a_request_id_it_did_not_issue_and_keeps_the_request_pending() {
    let mut core = core();

    assert_eq!(core.ingest(7, 200, PAGE), IngestResult::UnknownRequest);
    assert_eq!(core.next_fetch(), first_request());
}

#[test]
fn ingest_reports_a_non_2xx_status_and_keeps_the_request_pending() {
    let mut core = core();

    assert_eq!(core.ingest(1, 503, PAGE), IngestResult::HttpStatus(503));
    assert_eq!(core.next_fetch(), first_request());
}
