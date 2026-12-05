use shared_core::{workloads, IngestResult};

fn product(id: u32) -> String {
    format!(
        r#"{{"id":{id},"title":"Product {id}","description":"A product","category":"beauty","brand":"Essence","price":9.99,"discountPercentage":7.5,"rating":4.5,"stock":5,"thumbnail":"https://cdn.dummyjson.com/{id}.png","tags":["beauty"]}}"#
    )
}

#[test]
fn decode_counts_every_product_on_a_valid_page_as_accepted() {
    let products: Vec<String> = (1..=10).map(product).collect();
    let body = format!(r#"{{"products":[{}],"total":194}}"#, products.join(","));

    assert_eq!(
        workloads::decode(body.as_bytes()),
        IngestResult::Ingested {
            accepted: 10,
            rejected: 0
        }
    );
}

#[test]
fn decode_reports_a_body_that_is_not_json() {
    assert_eq!(workloads::decode(b"not json"), IngestResult::InvalidJson);
}
