local cjson = require("cjson.safe")

local product = {}

local function is_object(value)
    return type(value) == "table" and getmetatable(value) ~= cjson.array_mt
end

-- `math.tointeger` alone would take the string "2".
local function is_integer(value)
    return type(value) == "number" and math.tointeger(value) ~= nil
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
    return is_object(item)
        and is_integer(item.id)
        and is_integer(item.stock)
        and has_fields_of("string", item, { "title", "description", "category", "thumbnail" })
        and has_fields_of("number", item, { "price", "discountPercentage", "rating" })
        and is_array_of_strings(item.tags)
end

return product
