use serde_json::Value;

use crate::product::{decode_product, ProductRow};
use crate::IngestResult;

/// What `ingest` reads from a page: its valid products, how many it rejected, and the API's total.
pub(crate) struct PageEnvelope {
    pub(crate) products: Vec<ProductRow>,
    pub(crate) rejected: u64,
    pub(crate) total: Option<u64>,
}

pub(crate) fn decode_page(body: &[u8]) -> Result<PageEnvelope, IngestResult> {
    let page: Value = serde_json::from_slice(body).map_err(|_| IngestResult::InvalidJson)?;
    let items = page["products"]
        .as_array()
        .ok_or(IngestResult::NotAProductPage)?;
    let products: Vec<ProductRow> = items.iter().filter_map(decode_product).collect();
    Ok(PageEnvelope {
        rejected: (items.len() - products.len()) as u64,
        products,
        total: page["total"].as_u64(),
    })
}
