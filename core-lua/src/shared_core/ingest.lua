local cjson = require("cjson.safe").new()

-- Marks decoded arrays, which are otherwise tables like objects: `[]` and `{}` both decode to `{}`.
cjson.decode_array_with_array_mt(true)
-- lua-cjson otherwise reads `NaN`, `Infinity` and hex as numbers, which JSON has none of.
cjson.decode_invalid_numbers(false)

local ingest = {}

-- lua-cjson reads a number through `strtod`, which takes `1.`, `-.5` and `1.e2`. JSON wants a digit
-- on both sides of the point, and has no point outside a number and a string.
local function has_bare_decimal_point(body)
    local outside_strings = body:gsub("\\.", ""):gsub('"[^"]*"', '""')
    return outside_strings:find("%D%.") ~= nil or (outside_strings .. " "):find("%.%D") ~= nil
end

--- The product page in `body`, or nil and the code of what is wrong with it.
function ingest.decode_page(body)
    local page = cjson.decode(body)
    if page == nil or has_bare_decimal_point(body) then
        return nil, "invalid-json"
    end
    if type(page) ~= "table" or getmetatable(page.products) ~= cjson.array_mt then
        return nil, "not-a-product-page"
    end
    return page
end

return ingest
