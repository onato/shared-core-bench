local shared_core = require("shared_core")

local VALID = {
    id = "1",
    title = '"Essence Mascara"',
    description = '"Lash mascara"',
    category = '"beauty"',
    brand = '"Essence"',
    price = "9.99",
    discountPercentage = "7.5",
    rating = "4.5",
    stock = "5",
    thumbnail = '"https://cdn.dummyjson.com/1.png"',
    tags = '["beauty"]',
}

--- A valid product's JSON with `field` set to the JSON text `value`, or left out when `value` is nil.
local function product_with(field, value)
    local members = {}
    for name, json in pairs(VALID) do
        if name ~= field then
            members[#members + 1] = ('"%s": %s'):format(name, json)
        end
    end
    if value then
        members[#members + 1] = ('"%s": %s'):format(field, value)
    end
    return "{" .. table.concat(members, ", ") .. "}"
end

--- What `ingest` answers for a page of one valid product and one with each of `variants`: `{ field, value }` pairs.
local function ingest_valid_product_and(variants)
    local products = { product_with() }
    for _, variant in ipairs(variants) do
        products[#products + 1] = product_with(variant[1], variant[2])
    end
    local core = shared_core.open_core(":memory:", { base_url = "https://dummyjson.com/products", page_size = 20 })
    return core:ingest(1, 200, '{"products": [' .. table.concat(products, ", ") .. "]}")
end

describe("ingest", function()
    it("rejects a product whose id or stock is not an integer", function()
        local result = ingest_valid_product_and({
            { "id", "3.5" },
            { "id", '"2"' },
            { "id" },
            { "stock", "5.5" },
            { "stock", "null" },
        })

        assert.are.same({ accepted = 1, rejected = 5 }, result)
    end)

    it("rejects a product whose title, description, category or thumbnail is not a string", function()
        local result = ingest_valid_product_and({
            { "title", "5" },
            { "title" },
            { "description", "12" },
            { "category", '["beauty"]' },
            { "thumbnail", "null" },
        })

        assert.are.same({ accepted = 1, rejected = 5 }, result)
    end)

    it("rejects a product whose tags are not an array of strings", function()
        local result = ingest_valid_product_and({
            { "tags", '"beauty"' },
            { "tags", '["beauty", 7]' },
            { "tags", '{"0": "beauty"}' },
            { "tags" },
        })

        assert.are.same({ accepted = 1, rejected = 4 }, result)
    end)

    it("rejects a product whose discountPercentage or rating is not a number", function()
        local result = ingest_valid_product_and({
            { "rating", '"4.5"' },
            { "discountPercentage", "null" },
            { "discountPercentage" },
        })

        assert.are.same({ accepted = 1, rejected = 3 }, result)
    end)
end)
