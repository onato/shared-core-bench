local shared_core = require("shared_core")
local sqlite3 = require("lsqlite3complete")

local CONFIG = { base_url = "https://dummyjson.com/products", page_size = 20 }

local function product(id)
    return ('{"id": %d, "title": "Essence Mascara", "description": "Lash mascara", "category": "beauty", '):format(id)
        .. '"price": 9.99, "discountPercentage": 7.5, "rating": 4.5, "stock": 5, '
        .. '"thumbnail": "https://cdn.dummyjson.com/1.png", "tags": ["beauty"]}'
end

local TWO_PRODUCTS = ('{"products": [%s, %s], "total": 194}'):format(product(1), product(2))

describe("an ingest whose storage fails", function()
    local db_path, core, other

    before_each(function()
        db_path = os.tmpname()
        core = shared_core.open_core(db_path, CONFIG)
        other = sqlite3.open(db_path)
    end)

    after_each(function()
        other:close()
        os.remove(db_path)
    end)

    it("stores none of its page and is storage-failed when a write fails inside its transaction", function()
        -- Product 1 is written before the write of product 2 fails.
        other:exec("CREATE TRIGGER no_product_2 BEFORE INSERT ON product WHEN NEW.id = 2 "
            .. "BEGIN SELECT RAISE(ABORT, 'no product 2'); END")

        local result = core:ingest(1, 200, TWO_PRODUCTS)

        assert.are.same({ error = "storage-failed" }, result)
        assert.are.same({ product_count = 0, deleted_count = 0 }, core:stats())
    end)

    it("rolls back and is storage-failed when its commit fails", function()
        -- A reader's shared lock lets the ingest write but not commit.
        other:exec("BEGIN; SELECT count(*) FROM product")

        local result = core:ingest(1, 200, TWO_PRODUCTS)
        other:exec("ROLLBACK")

        assert.are.same({ error = "storage-failed" }, result)
        assert.are.same({ product_count = 0, deleted_count = 0 }, core:stats())
    end)
end)

describe("opening a core", function()
    it("is open-failed at a file that is not a database", function()
        local path = os.tmpname()
        local file = assert(io.open(path, "w"))
        file:write(("not a database "):rep(8))
        file:close()

        local core, problem = shared_core.open_core(path, CONFIG)
        os.remove(path)

        assert.are.same({ nil, "open-failed" }, { core, problem })
    end)
end)
