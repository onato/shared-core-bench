local shared_core = require("shared_core")
local workloads = require("shared_core.workloads")

local function fixture_page()
    local file = assert(io.open("../contract/fixtures/seed-7-records-100-skip-0.json", "rb"))
    local body = file:read("a")
    file:close()
    return body
end

describe("the decode workload", function()
    it("counts the products ingest accepts for a fixture page", function()
        local body = fixture_page()
        local core = shared_core.open_core(":memory:", { base_url = "https://example.com/products", page_size = 20 })

        assert.are.same({ accepted = 20, rejected = 0 }, core:ingest(1, 200, body))
        assert.are.same({ accepted = 20, rejected = 0 }, workloads.decode(body))
    end)

    it("counts a product ingest rejects as rejected", function()
        local valid = '{"id": 1, "title": "Essence Mascara", "description": "Lash mascara", "category": "beauty", '
            .. '"price": 9.99, "discountPercentage": 7.5, "rating": 4.5, "stock": 5, "thumbnail": "1.png", "tags": []}'
        local body = ('{"products": [%s, {"id": 2}], "total": 2}'):format(valid)

        assert.are.same({ accepted = 1, rejected = 1 }, workloads.decode(body))
    end)

    it("reports a body that is not JSON", function()
        assert.are.same({ error = "invalid-json" }, workloads.decode("not json"))
    end)
end)

describe("the decode workload on dkjson", function()
    it("counts the products ingest accepts for a fixture page", function()
        local body = fixture_page()
        local core = shared_core.open_core(":memory:", { base_url = "https://example.com/products", page_size = 20 })

        assert.are.same({ accepted = 20, rejected = 0 }, core:ingest(1, 200, body))
        assert.are.same({ accepted = 20, rejected = 0 }, workloads.decode_dkjson(body))
    end)

    it("counts a product ingest rejects as rejected", function()
        local valid = '{"id": 1, "title": "Essence Mascara", "description": "Lash mascara", "category": "beauty", '
            .. '"price": 9.99, "discountPercentage": 7.5, "rating": 4.5, "stock": 5, "thumbnail": "1.png", "tags": []}'
        local body = ('{"products": [%s, {"id": 2}], "total": 2}'):format(valid)

        assert.are.same({ accepted = 1, rejected = 1 }, workloads.decode_dkjson(body))
    end)

    it("counts a null among the products as rejected", function()
        local body = '{"products": [42, "Eyeshadow Palette", [], null], "total": 4}'

        assert.are.same({ accepted = 0, rejected = 4 }, workloads.decode_dkjson(body))
    end)

    it("reports a body that is not JSON", function()
        assert.are.same({ error = "invalid-json" }, workloads.decode_dkjson("not json"))
    end)

    it("reports JSON whose products is not an array", function()
        assert.are.same({ error = "not-a-product-page" }, workloads.decode_dkjson('{"products": {}, "total": 0}'))
    end)

    it("reports JSON that is not an object", function()
        assert.are.same({ error = "not-a-product-page" }, workloads.decode_dkjson("3"))
    end)

    it("reports a body nested too deeply to decode", function()
        assert.are.same({ error = "invalid-json" }, workloads.decode_dkjson(("["):rep(200000)))
    end)
end)
