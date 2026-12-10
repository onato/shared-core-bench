/// Which products a page holds, and in what order. A `None` filter lets every product through.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Query {
    pub sort: Sort,
    /// Matched against `title` or `brand` as a substring, ignoring ASCII case.
    pub text: Option<String>,
    pub category: Option<String>,
    /// Inclusive lower bound on the discounted price.
    pub min_price: Option<f64>,
    /// Inclusive upper bound on the discounted price.
    pub max_price: Option<f64>,
}

/// The order a page lists products in; ties order by ascending id.
#[derive(Clone, Debug, Default, PartialEq)]
pub enum Sort {
    #[default]
    Id,
    /// By discounted price, lowest first.
    PriceAsc,
    /// By discounted price, highest first.
    PriceDesc,
    RatingDesc,
}
