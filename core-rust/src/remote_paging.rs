use crate::FetchRequest;

/// Offset paging over the remote API: one request is pending until a page for it is stored.
pub(crate) struct RemotePaging {
    base_url: String,
    page_size: u64,
    pending_id: u64,
    skip: u64,
    total: Option<u64>,
    /// Counts the walks: each `restart` begins a new one.
    generation: i64,
}

impl RemotePaging {
    pub(crate) fn new(base_url: String, page_size: u64) -> Self {
        RemotePaging {
            base_url,
            page_size,
            pending_id: 1,
            skip: 0,
            total: None,
            generation: 0,
        }
    }

    pub(crate) fn next(&self) -> Option<FetchRequest> {
        if self.total.is_some_and(|total| self.skip >= total) {
            return None;
        }
        Some(FetchRequest {
            request_id: self.pending_id,
            url: format!(
                "{}?limit={}&skip={}",
                self.base_url, self.page_size, self.skip
            ),
        })
    }

    pub(crate) fn is_pending(&self, request_id: u64) -> bool {
        request_id == self.pending_id
    }

    pub(crate) fn generation(&self) -> i64 {
        self.generation
    }

    pub(crate) fn restart(&mut self) {
        self.pending_id += 1;
        self.skip = 0;
        self.generation += 1;
    }

    pub(crate) fn is_last_page(&self, reported_total: Option<u64>) -> bool {
        reported_total
            .or(self.total)
            .is_some_and(|total| self.skip + self.page_size >= total)
    }

    pub(crate) fn advance(&mut self, reported_total: Option<u64>) {
        self.pending_id += 1;
        self.skip += self.page_size;
        self.total = reported_total.or(self.total);
    }
}
