mod ingest;
mod product;
mod remote_paging;

use remote_paging::RemotePaging;

pub fn core_version() -> &'static str {
    env!("CARGO_PKG_VERSION")
}

pub struct CoreConfig {
    pub base_url: String,
    pub page_size: u64,
}

#[derive(Debug, PartialEq)]
pub struct FetchRequest {
    pub request_id: u64,
    pub url: String,
}

#[derive(Debug, PartialEq)]
pub enum IngestResult {
    Ingested { accepted: u64, rejected: u64 },
    HttpStatus(u16),
    UnknownRequest,
    InvalidJson,
    NotAProductPage,
}

pub struct Core {
    paging: RemotePaging,
}

impl Core {
    pub fn new(config: CoreConfig) -> Self {
        Core {
            paging: RemotePaging::new(config.base_url, config.page_size),
        }
    }

    pub fn next_fetch(&self) -> Option<FetchRequest> {
        self.paging.next()
    }

    pub fn ingest(&mut self, request_id: u64, status: u16, body: &[u8]) -> IngestResult {
        if !self.paging.is_pending(request_id) {
            return IngestResult::UnknownRequest;
        }
        if !(200..300).contains(&status) {
            return IngestResult::HttpStatus(status);
        }
        let page = match ingest::decode_page(body) {
            Ok(page) => page,
            Err(error) => return error,
        };
        self.paging.advance(page.total);
        IngestResult::Ingested {
            accepted: page.products.len() as u64,
            rejected: page.rejected,
        }
    }
}
