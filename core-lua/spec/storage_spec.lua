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
        assert.are.same({ request_id = 1, url = "https://dummyjson.com/products?limit=20&skip=0" }, core:next_fetch())
    end)

    it("rolls back and is storage-failed when its commit fails", function()
        -- A reader's shared lock lets the ingest write but not commit.
        other:exec("BEGIN; SELECT count(*) FROM product")

        local result = core:ingest(1, 200, TWO_PRODUCTS)
        other:exec("ROLLBACK")

        assert.are.same({ error = "storage-failed" }, result)
        assert.are.same({ product_count = 0, deleted_count = 0 }, core:stats())
    end)

    it("stores none of its page and is storage-failed when the soft delete that ends a walk fails", function()
        core:ingest(1, 200, ('{"products": [%s, %s], "total": 2}'):format(product(1), product(2)))
        core:refresh()
        -- The upsert replaces rows, so only the soft delete updates one.
        other:exec("CREATE TRIGGER no_updates BEFORE UPDATE ON product BEGIN SELECT RAISE(ABORT, 'no updates'); END")

        local result = core:ingest(3, 200, ('{"products": [%s], "total": 1}'):format(product(3)))

        assert.are.same({ error = "storage-failed" }, result)
        assert.are.equal(nil, (core:detail(3)))
        assert.are.same({ product_count = 2, deleted_count = 0 }, core:stats())
    end)
end)

describe("stats", function()
    it("is storage-failed when the products can't be counted", function()
        local db_path = os.tmpname()
        local core = shared_core.open_core(db_path, CONFIG)
        local other = sqlite3.open(db_path)
        other:exec("DROP TABLE product")
        other:close()

        local stats = core:stats()
        os.remove(db_path)

        assert.are.same({ error = "storage-failed" }, stats)
    end)
end)

describe("detail", function()
    local db_path, core

    before_each(function()
        db_path = os.tmpname()
        core = shared_core.open_core(db_path, CONFIG)
        core:ingest(1, 200, ('{"products": [%s]}'):format(product(1)))
    end)

    after_each(function()
        os.remove(db_path)
    end)

    local function drop(table_name)
        local other = sqlite3.open(db_path)
        other:exec("DROP TABLE " .. table_name)
        other:close()
    end

    it("is storage-failed when the product can't be read", function()
        drop("product")

        assert.are.same({ error = "storage-failed" }, core:detail(1))
    end)

    it("is storage-failed when the product's tags can't be read", function()
        drop("product_tag")

        assert.are.same({ error = "storage-failed" }, core:detail(1))
    end)
end)

describe("page", function()
    it("is storage-failed when the products can't be read", function()
        local db_path = os.tmpname()
        local core = shared_core.open_core(db_path, CONFIG)
        local other = sqlite3.open(db_path)
        other:exec("DROP TABLE product")
        other:close()

        local page = core:page(nil, 20)
        os.remove(db_path)

        assert.are.same({ error = "storage-failed" }, page)
    end)
end)

describe("a price-sorted page", function()
    it("is empty after a cursor that is not a stored id", function()
        local core = shared_core.open_core(":memory:", CONFIG)
        core:ingest(1, 200, TWO_PRODUCTS)

        -- Below every stored id, so only the cursor's missing sort key keeps the products out.
        assert.are.same({ items = {} }, core:page(0, 20, nil, "price-asc"))
    end)
end)

describe("a page's search text", function()
    local function titles_matching(text, ...)
        local core = shared_core.open_core(":memory:", CONFIG)
        local products = {}
        for id, title in ipairs({ ... }) do
            products[id] = product(id):gsub("Essence Mascara", function()
                return title
            end)
        end
        core:ingest(1, 200, ('{"products": [%s]}'):format(table.concat(products, ", ")))
        local titles = {}
        for index, item in ipairs(core:page(nil, 20, { text = text }).items) do
            titles[index] = item.title
        end
        return titles
    end

    it("matches an underscore only as a literal underscore", function()
        assert.are.same({ "snake_case" }, titles_matching("e_c", "snake_case", "snakeXcase"))
    end)

    it("matches a backslash only as a literal backslash", function()
        assert.are.same({ [[a\b]] }, titles_matching([[a\b]], [[a\\b]], "ab"))
    end)
end)

describe("categories", function()
    it("is storage-failed when the products can't be read", function()
        local db_path = os.tmpname()
        local core = shared_core.open_core(db_path, CONFIG)
        local other = sqlite3.open(db_path)
        other:exec("DROP TABLE product")
        other:close()

        local categories = core:categories()
        os.remove(db_path)

        assert.are.same({ error = "storage-failed" }, categories)
    end)
end)

describe("an ingest", function()
    it("stores a product whose brand is null", function()
        local core = shared_core.open_core(":memory:", CONFIG)
        local page = ('{"products": [%s]}'):format(product(1):gsub('"tags"', '"brand": null, "tags"'))

        assert.are.same({ accepted = 1, rejected = 0 }, core:ingest(1, 200, page))
        assert.are.same({ product_count = 1, deleted_count = 0 }, core:stats())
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
