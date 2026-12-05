/// Which products a page holds, and in what order.
#[derive(Debug, Default, PartialEq)]
pub struct Query {
    pub sort: Sort,
}

/// The order a page lists products in.
#[derive(Debug, Default, PartialEq)]
pub enum Sort {
    #[default]
    Id,
}
