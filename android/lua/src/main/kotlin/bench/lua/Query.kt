package bench.lua

/** Which products a page holds: those every filter keeps. A null filter keeps them all. */
data class Filters(
    /** A substring of the title or the brand, ignoring ASCII case. */
    val text: String? = null,
    val category: String? = null,
    /** The bounds are inclusive and apply to the discounted price. */
    val minPrice: Double? = null,
    val maxPrice: Double? = null,
)

/** The order of the pages, by discounted price for the price sorts; ties order by ascending id. */
enum class Sort(
    internal val luaName: String,
) {
    Id("id"),
    PriceAsc("price-asc"),
    PriceDesc("price-desc"),
    RatingDesc("rating-desc"),
}
