use std::path::Path;

use serde_json::{json, Value};
use shared_core::{Core, CoreConfig, IngestResult};

fn valid_product() -> Value {
    json!({
        "id": 1,
        "title": "Essence Mascara",
        "description": "Lash mascara",
        "category": "beauty",
        "brand": "Essence",
        "price": 9.99,
        "discountPercentage": 7.5,
        "rating": 4.5,
        "stock": 5,
        "thumbnail": "https://cdn.dummyjson.com/1.png",
        "tags": ["beauty"]
    })
}

/// Ingests a page of one valid product and one whose `field` holds `value`.
fn ingest_with(field: &str, value: Value) -> IngestResult {
    let mut mistyped = valid_product();
    mistyped[field] = value;
    let page = json!({ "products": [valid_product(), mistyped], "total": 2 });
    let mut core = Core::open(
        Path::new(":memory:"),
        CoreConfig {
            base_url: "https://example.com/products".into(),
            page_size: 10,
        },
    )
    .expect("an in-memory database opens");
    core.ingest(1, 200, page.to_string().as_bytes())
}

const ONE_REJECTED: IngestResult = IngestResult::Ingested {
    accepted: 1,
    rejected: 1,
};

#[test]
fn a_product_with_a_fractional_id_is_rejected() {
    assert_eq!(ingest_with("id", json!(3.5)), ONE_REJECTED);
}

#[test]
fn a_product_with_a_numeric_title_is_rejected() {
    assert_eq!(ingest_with("title", json!(5)), ONE_REJECTED);
}

#[test]
fn a_product_with_a_numeric_description_is_rejected() {
    assert_eq!(ingest_with("description", json!(12)), ONE_REJECTED);
}

#[test]
fn a_product_with_a_category_that_is_not_text_is_rejected() {
    assert_eq!(ingest_with("category", json!(["beauty"])), ONE_REJECTED);
}

#[test]
fn a_product_with_a_null_thumbnail_is_rejected() {
    assert_eq!(ingest_with("thumbnail", json!(null)), ONE_REJECTED);
}

#[test]
fn a_product_with_a_string_discount_percentage_is_rejected() {
    assert_eq!(
        ingest_with("discountPercentage", json!("7.5")),
        ONE_REJECTED
    );
}

#[test]
fn a_product_with_a_string_rating_is_rejected() {
    assert_eq!(ingest_with("rating", json!("4.5")), ONE_REJECTED);
}

#[test]
fn a_product_with_a_string_stock_is_rejected() {
    assert_eq!(ingest_with("stock", json!("5")), ONE_REJECTED);
}

#[test]
fn a_product_whose_tags_are_not_an_array_is_rejected() {
    assert_eq!(ingest_with("tags", json!("beauty")), ONE_REJECTED);
}

#[test]
fn a_product_whose_tags_hold_a_number_is_rejected() {
    assert_eq!(ingest_with("tags", json!(["beauty", 7])), ONE_REJECTED);
}
