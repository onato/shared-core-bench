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

--- The test port, whose `name` fails from its `nth` call on: it returns nil and a message, or `raises` one.
local function failing_port(name, nth, raises)
    local port = sqlite_port()
    local failing = setmetatable({}, { __index = port })
    local calls = 0
    failing[name] = function(...)
        calls = calls + 1
        if calls >= nth then
            if raises then
                error("disk full")
            end
            return nil, "disk full"
        end
        return port[name](...)
    end
    return failing
end

describe("an ingest through a port whose write fails", function()
    it("returns storage-failed and stores nothing when the batched upsert returns nil and a message", function()
        local core = shared_core.with_port(CONFIG, failing_port("upsert", 1), "batched")

        local result = core:ingest(1, 200, THREE_PRODUCTS)

        assert.are.same({ { error = "storage-failed" }, 0 }, { result, core:stats().product_count })
    end)

    it("rolls back through the port the row written before the chatty upsert_one that fails", function()
        local core = shared_core.with_port(CONFIG, failing_port("upsert_one", 2), "chatty")

        local result = core:ingest(1, 200, THREE_PRODUCTS)

        assert.are.same({ { error = "storage-failed" }, 0 }, { result, core:stats().product_count })
    end)

    it("returns storage-failed and stores none of the page when the soft delete that ends a walk fails", function()
        local core = shared_core.with_port(CONFIG, failing_port("mark_missing_deleted", 1), "batched")

        local result = core:ingest(1, 200, ('{"products": [%s], "total": 1}'):format(product(1)))

        assert.are.same({ { error = "storage-failed" }, 0 }, { result, core:stats().product_count })
    end)
end)

describe("a core on a port whose read returns nil and a message", function()
    it("returns storage-failed from page", function()
        local core = shared_core.with_port(CONFIG, failing_port("query", 1), "batched")

        assert.are.same({ error = "storage-failed" }, core:page(nil, 20))
    end)

    it("returns storage-failed from detail", function()
        local core = shared_core.with_port(CONFIG, failing_port("get", 1), "batched")

        assert.are.same({ error = "storage-failed" }, core:detail(1))
    end)

    it("returns storage-failed from stats", function()
        local core = shared_core.with_port(CONFIG, failing_port("stats", 1), "batched")

        assert.are.same({ error = "storage-failed" }, core:stats())
    end)

    it("returns storage-failed from categories", function()
        local core = shared_core.with_port(CONFIG, failing_port("categories", 1), "batched")

        assert.are.same({ error = "storage-failed" }, core:categories())
    end)
end)

describe("a core on a port that raises instead of returning", function()
    it("returns storage-failed from ingest, and rolls back through the port, when a write raises", function()
        local core = shared_core.with_port(CONFIG, failing_port("upsert_one", 2, true), "chatty")

        local result = core:ingest(1, 200, THREE_PRODUCTS)

        assert.are.same({ { error = "storage-failed" }, 0 }, { result, core:stats().product_count })
    end)

    local function core_raising_from(name)
        return shared_core.with_port(CONFIG, failing_port(name, 1, true), "batched")
    end

    local ONE_PRODUCT_ENDING_A_WALK = ('{"products": [%s], "total": 1}'):format(product(1))

    it("returns storage-failed from an ingest whose transaction raises", function()
        local result = core_raising_from("transaction"):ingest(1, 200, ONE_PRODUCT_ENDING_A_WALK)

        assert.are.same({ error = "storage-failed" }, result)
    end)

    it("rolls back through the port the page a batched upsert wrote before raising", function()
        local port = sqlite_port()
        local raising = setmetatable({}, { __index = port })
        function raising.upsert(...)
            port.upsert(...)
            error("disk full")
        end
        local core = shared_core.with_port(CONFIG, raising, "batched")

        local result = core:ingest(1, 200, THREE_PRODUCTS)

        assert.are.same({ { error = "storage-failed" }, 0 }, { result, core:stats().product_count })
    end)

    it("rolls back through the port the page written before a soft delete that raises", function()
        local core = core_raising_from("mark_missing_deleted")

        local result = core:ingest(1, 200, ONE_PRODUCT_ENDING_A_WALK)

        assert.are.same({ { error = "storage-failed" }, 0 }, { result, core:stats().product_count })
    end)

    it("returns storage-failed from each read", function()
        local results = {
            page = core_raising_from("query"):page(nil, 20),
            detail = core_raising_from("get"):detail(1),
            stats = core_raising_from("stats"):stats(),
            categories = core_raising_from("categories"):categories(),
        }

        local failed = { error = "storage-failed" }
        assert.are.same({ page = failed, detail = failed, stats = failed, categories = failed }, results)
    end)
end)
