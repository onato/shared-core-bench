//! Entry points for the boundary micro-benchmarks (SPEC.md 1–5) and nothing else: each does as little as its
//! shape allows, so a measurement is the cost of crossing into the core and back.

use crate::ProductSummary;

pub fn no_op() {}

pub fn echo(text: String) -> String {
    text
}

pub fn bytes_in(bytes: Vec<u8>) -> u64 {
    bytes.len() as u64
}

const PRICE: f64 = 10.0;
const DISCOUNTED_PRICE: f64 = 9.0;
const RATING: f64 = 4.5;

pub fn records(count: u32) -> Vec<ProductSummary> {
    (1..=i64::from(count))
        .map(|id| ProductSummary {
            id,
            title: format!("Product {id}"),
            price: PRICE,
            discounted_price: DISCOUNTED_PRICE,
            rating: RATING,
            thumbnail: format!("https://cdn.dummyjson.com/{id}.png"),
        })
        .collect()
}

/// What `callback` calls back into: the shape a UniFFI callback interface exports.
pub trait BoundaryCallback {
    fn on_call(&self, index: i32);
}

pub fn callback(times: i32, on_call: &dyn BoundaryCallback) {
    (0..times).for_each(|index| on_call.on_call(index));
}
