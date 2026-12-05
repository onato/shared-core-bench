use std::path::Path;

use shared_core::{Core, CoreConfig, IngestResult, PageResult, Query, Sort};

fn core_holding(titles: &[&str]) -> Core {
    let mut core = Core::open(
        Path::new(":memory:"),
        CoreConfig {
            base_url: "https://example.com/products".into(),
            page_size: 10,
        },
    )
    .expect("an in-memory database opens");
    let products: Vec<String> = (1..)
        .zip(titles)
        .map(|(id, title)| {
            format!(
                r#"{{"id": {id}, "title": {title:?}, "description": "d", "category": "beauty",
                   "price": 10, "discountPercentage": 0, "rating": 4, "stock": 5,
                   "thumbnail": "https://cdn.dummyjson.com/t.png", "tags": []}}"#
            )
        })
        .collect();
    let body = format!(r#"{{"products": [{}], "total": 1}}"#, products.join(","));
    assert_eq!(
        core.ingest(1, 200, body.as_bytes()),
        IngestResult::Ingested {
            accepted: titles.len() as u64,
            rejected: 0
        }
    );
    core
}

fn titles_matching(core: &Core, text: &str) -> Vec<String> {
    let query = Query {
        text: Some(text.into()),
        ..Query::default()
    };
    match core.page(&query, None, 20) {
        PageResult::Page { items, .. } => items.into_iter().map(|item| item.title).collect(),
        other => panic!("expected a page, got {other:?}"),
    }
}

#[test]
fn an_underscore_in_the_search_text_matches_only_a_literal_underscore() {
    let core = core_holding(&["snake_case", "snakeXcase"]);

    assert_eq!(titles_matching(&core, "e_c"), vec!["snake_case"]);
}

#[test]
fn a_backslash_in_the_search_text_matches_only_a_literal_backslash() {
    let core = core_holding(&[r"a\b", "ab"]);

    assert_eq!(titles_matching(&core, r"a\b"), vec![r"a\b"]);
}

#[test]
fn a_price_sorted_page_after_a_cursor_that_is_not_a_stored_id_is_empty() {
    let core = core_holding(&["Red Lipstick", "Red Nail Polish"]);
    let query = Query {
        sort: Sort::PriceAsc,
        ..Query::default()
    };

    assert_eq!(
        core.page(&query, Some(99), 20),
        PageResult::Page {
            items: vec![],
            next_cursor: None
        }
    );
}
