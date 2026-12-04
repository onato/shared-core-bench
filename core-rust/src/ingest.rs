use serde_json::Value;

use crate::IngestResult;

/// What `ingest` reads from a page before validating its products.
pub(crate) struct PageEnvelope {
    pub(crate) products: u64,
    pub(crate) total: Option<u64>,
}

pub(crate) fn decode_page(body: &[u8]) -> Result<PageEnvelope, IngestResult> {
    let page: Value = serde_json::from_slice(body).map_err(|_| IngestResult::InvalidJson)?;
    let products = page["products"]
        .as_array()
        .ok_or(IngestResult::NotAProductPage)?;
    Ok(PageEnvelope {
        products: products.len() as u64,
        total: page["total"].as_u64(),
    })
}
