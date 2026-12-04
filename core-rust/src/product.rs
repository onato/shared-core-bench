use serde_json::{Map, Value};

/// A product as the store takes it in.
#[expect(dead_code, reason = "the store reads its fields")]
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
