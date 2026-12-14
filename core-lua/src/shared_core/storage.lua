local sqlite3 = require("lsqlite3complete")

-- core-rust's schema (`src/storage.rs`), less the columns whose values later issues bring.
local SCHEMA = [[
CREATE TABLE IF NOT EXISTS product (
    id INTEGER NOT NULL PRIMARY KEY,
    title TEXT NOT NULL,
    description TEXT NOT NULL,
    category TEXT NOT NULL,
    brand TEXT,
    price REAL NOT NULL,
    discount_percentage REAL NOT NULL,
    rating REAL NOT NULL,
    stock INTEGER NOT NULL,
    thumbnail TEXT NOT NULL,
    deleted INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS product_tag (
    product_id INTEGER NOT NULL,
    position INTEGER NOT NULL,
    tag TEXT NOT NULL,
    PRIMARY KEY (product_id, position)
);
]]

local UPSERT = [[
INSERT OR REPLACE INTO product (
    id, title, description, category, brand, price, discount_percentage, rating, stock, thumbnail, deleted
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)]]
local DELETE_TAGS_OF = "DELETE FROM product_tag WHERE product_id = ?"
local INSERT_TAG = "INSERT INTO product_tag (product_id, position, tag) VALUES (?, ?, ?)"
local COUNTS = "SELECT count(*), count(*) FILTER (WHERE deleted = 1) FROM product"

--- The products in a SQLite database the core opens itself.
local storage = {}
storage.__index = storage

--- The storage in the database at `path`, created when there is none; nil when it can't be opened or isn't one.
function storage.open(path)
    local db = sqlite3.open(path)
    if not db or db:exec(SCHEMA) ~= sqlite3.OK then
        return nil
    end
    return setmetatable({
        upsert_product = db:prepare(UPSERT),
        delete_tags_of = db:prepare(DELETE_TAGS_OF),
        insert_tag = db:prepare(INSERT_TAG),
        counts = db:prepare(COUNTS),
        db = db,
    }, storage)
end

local function write(statement, ...)
    statement:bind_values(...)
    statement:step()
    return statement:reset() == sqlite3.OK
end

local function upsert_one(self, item)
    -- lua-cjson decodes a JSON null to `cjson.null`, a userdata no statement can bind.
    local brand = type(item.brand) == "string" and item.brand or nil
    local written = write(
        self.upsert_product,
        item.id,
        item.title,
        item.description,
        item.category,
        brand,
        item.price,
        item.discountPercentage,
        item.rating,
        item.stock,
        item.thumbnail
    ) and write(self.delete_tags_of, item.id)
    for position, tag in ipairs(item.tags) do
        written = written and write(self.insert_tag, item.id, position - 1, tag)
    end
    return written
end

local function upsert_all(self, products)
    for _, item in ipairs(products) do
        if not upsert_one(self, item) then
            return false
        end
    end
    return true
end

--- Stores `products`, valid ones from a decoded page, by `id` in one transaction, replacing their tags.
-- Returns true, or nil and "storage-failed" with none of them stored.
function storage:upsert(products)
    self.db:exec("BEGIN")
    if upsert_all(self, products) and self.db:exec("COMMIT") == sqlite3.OK then
        return true
    end
    self.db:exec("ROLLBACK")
    return nil, "storage-failed"
end

--- How many products are stored, and how many of them are soft-deleted; nil and "storage-failed" when they
-- can't be counted.
function storage:stats()
    if self.counts:step() ~= sqlite3.ROW then
        self.counts:reset()
        return nil, "storage-failed"
    end
    local product_count, deleted_count = self.counts:get_uvalues()
    self.counts:reset()
    return { product_count = product_count, deleted_count = deleted_count }
end

return storage
