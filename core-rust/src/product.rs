use serde_json::{Map, Value};

/// A product as the store takes it in.
pub(crate) struct ProductRow {
    pub(crate) id: i64,
    pub(crate) title: String,
    pub(crate) description: String,
    pub(crate) category: String,
    pub(crate) brand: Option<String>,
    pub(crate) price: f64,
    pub(crate) discount_percentage: f64,
    pub(crate) rating: f64,
    pub(crate) stock: i64,
    pub(crate) thumbnail: String,
    pub(crate) tags: Vec<String>,
}

/// The product `item` holds, or `None` when it breaks a rule `ingest` validates by.
pub(crate) fn decode_product(item: &Value) -> Option<ProductRow> {
    let fields = item.as_object()?;
    Some(ProductRow {
        id: fields.get("id")?.as_i64()?,
        title: text(fields, "title")?,
        description: text(fields, "description")?,
        category: text(fields, "category")?,
        brand: text(fields, "brand"),
        price: fields.get("price")?.as_f64()?,
        discount_percentage: fields.get("discountPercentage")?.as_f64()?,
        rating: fields.get("rating")?.as_f64()?,
        stock: fields.get("stock")?.as_i64()?,
        thumbnail: text(fields, "thumbnail")?,
        tags: strings(fields.get("tags")?)?,
    })
}

fn text(fields: &Map<String, Value>, name: &str) -> Option<String> {
    fields.get(name)?.as_str().map(str::to_owned)
}

fn strings(field: &Value) -> Option<Vec<String>> {
    field
        .as_array()?
        .iter()
        .map(|tag| tag.as_str().map(str::to_owned))
        .collect()
}

/// A product as a list shows it.
#[derive(Debug, PartialEq)]
pub struct ProductSummary {
    pub id: i64,
    pub title: String,
    pub price: f64,
    pub discounted_price: f64,
    pub rating: f64,
    pub thumbnail: String,
}

/// A stored product with the fields `detail` derives from it.
#[derive(Debug, PartialEq)]
pub struct ProductDetail {
    pub id: i64,
    pub title: String,
    pub description: String,
    pub category: String,
    pub brand: Option<String>,
    pub price: f64,
    pub discount_percentage: f64,
    pub discounted_price: f64,
    pub rating: f64,
    pub rating_bucket: RatingBucket,
    pub stock: i64,
    pub stock_status: StockStatus,
    pub thumbnail: String,
    pub tags: Vec<String>,
}

#[derive(Debug, PartialEq)]
pub enum RatingBucket {
    Excellent,
    Good,
    Fair,
    Poor,
}

impl RatingBucket {
    pub(crate) fn of(rating: f64) -> Self {
        match rating {
            r if r >= 4.5 => RatingBucket::Excellent,
            r if r >= 4.0 => RatingBucket::Good,
            r if r >= 3.0 => RatingBucket::Fair,
            _ => RatingBucket::Poor,
        }
    }
}

#[derive(Debug, PartialEq)]
pub enum StockStatus {
    InStock,
    LowStock,
    OutOfStock,
}

impl StockStatus {
    pub(crate) fn of(stock: i64) -> Self {
        match stock {
            10.. => StockStatus::InStock,
            1..=9 => StockStatus::LowStock,
            _ => StockStatus::OutOfStock,
        }
    }
}

const UNITS: i128 = 10_000;
const PERCENT: f64 = 100.0;

/// `price` less `discount_percentage`, rounded half up to cents.
pub(crate) fn discounted_price(price: f64, discount_percentage: f64) -> f64 {
    // Whole ten-thousandths, so a binary fraction can't move a half cent across the rounding line.
    let units = |value: f64| (value * UNITS as f64).round() as i128;
    let unit_products_per_cent = UNITS * UNITS;
    let cents = (units(price) * units(PERCENT - discount_percentage) + unit_products_per_cent / 2)
        / unit_products_per_cent;
    cents as f64 / 100.0
}
