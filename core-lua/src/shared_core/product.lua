local cjson = require("cjson.safe")

local product = {}

-- lua-cjson saturates an integer past the i64 range to the nearer limit, so a limit may stand for a
-- value the API never sent.
local function is_integer(value)
    return math.type(value) == "integer" and value ~= math.maxinteger and value ~= math.mininteger
end

local function has_fields_of(type_name, item, fields)
    for _, field in ipairs(fields) do
        if type(item[field]) ~= type_name then
            return false
        end
    end
    return true
end

local function is_array_of_strings(value)
    if getmetatable(value) ~= cjson.array_mt then
        return false
    end
    for _, element in ipairs(value) do
        if type(element) ~= "string" then
            return false
        end
    end
    return true
end

--- Whether `item`, an entry of a decoded page's `products`, is a product `ingest` accepts.
function product.is_valid(item)
    return type(item) == "table"
        and is_integer(item.id)
        and is_integer(item.stock)
        and has_fields_of("string", item, { "title", "description", "category", "thumbnail" })
        and has_fields_of("number", item, { "price", "discountPercentage", "rating" })
        and is_array_of_strings(item.tags)
end

local UNITS = 10000

-- Whole ten-thousandths, so a binary fraction can't move a half cent across the rounding line.
local function units(value)
    return math.floor(value * UNITS + 0.5)
end

--- `price` less `discount_percentage`, rounded half up to cents.
function product.discounted_price(price, discount_percentage)
    local unit_products_per_cent = UNITS * UNITS
    local unit_products = units(price) * units(100 - discount_percentage)
    return ((unit_products + unit_products_per_cent // 2) // unit_products_per_cent) / 100
end

function product.rating_bucket(rating)
    if rating >= 4.5 then
        return "excellent"
    elseif rating >= 4.0 then
        return "good"
    elseif rating >= 3.0 then
        return "fair"
    end
    return "poor"
end

function product.stock_status(stock)
    if stock >= 10 then
        return "in-stock"
    elseif stock >= 1 then
        return "low-stock"
    end
    return "out-of-stock"
end

return product
