//! Entry points for the core workloads (SPEC.md 6–9) that no contract call isolates.

use crate::ingest::decode_page;
use crate::IngestResult;

/// Benchmark 6: decode and validate a page without storing it.
pub fn decode(body: &[u8]) -> IngestResult {
    match decode_page(body) {
        Ok(page) => IngestResult::Ingested {
            accepted: page.products.len() as u64,
            rejected: page.rejected,
        },
        Err(error) => error,
    }
}
