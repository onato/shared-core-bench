local shared_core = require("shared_core")
local sqlite_port = require("spec.support.sqlite_port")

local CONFIG = { base_url = "https://example.com/products", page_size = 3 }

local function product(id)
    return ('{"id": %d, "title": "Essence Mascara", "description": "Lash mascara", "category": "beauty", '):format(id)
        .. '"price": 9.99, "discountPercentage": 7.5, "rating": 4.5, "stock": 5, "thumbnail": "1.png", "tags": []}'
end

local THREE_PRODUCTS = ('{"products": [%s, %s, %s], "total": 194}'):format(product(1), product(2), product(3))

--- The test port, logging into `calls` each `upsert` and `upsert_one`, and where each transaction begins and ends.
local function counting_port(calls)
    local port = sqlite_port()
    local counting = setmetatable({}, { __index = port })
    for _, name in ipairs({ "upsert", "upsert_one" }) do
        counting[name] = function(...)
            calls[#calls + 1] = name
            return port[name](...)
        end
    end
    function counting.transaction(block)
        calls[#calls + 1] = "begin"
        local done, problem = port.transaction(block)
        calls[#calls + 1] = "end"
        return done, problem
    end
    return counting
end

describe("an ingest of a three-product page", function()
    it("makes one upsert inside one transaction on the batched port", function()
        local calls = {}
        local core = shared_core.with_port(CONFIG, counting_port(calls), "batched")

        core:ingest(1, 200, THREE_PRODUCTS)

        assert.are.same({ "begin", "upsert", "end" }, calls)
    end)

    it("makes three upsert_ones inside one transaction on the chatty port", function()
        local calls = {}
        local core = shared_core.with_port(CONFIG, counting_port(calls), "chatty")

        core:ingest(1, 200, THREE_PRODUCTS)

        assert.are.same({ "begin", "upsert_one", "upsert_one", "upsert_one", "end" }, calls)
    end)
end)

describe("a core on a port", function()
    it("raises on calls that are neither batched nor chatty", function()
        local raised, problem = pcall(shared_core.with_port, CONFIG, sqlite_port(), "Chatty")

        assert.are.same({ false, 'calls is "Chatty": neither "batched" nor "chatty"' }, { raised, problem })
    end)
end)
