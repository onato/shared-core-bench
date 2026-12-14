local product = require("shared_core.product")
local sqlite3 = require("lsqlite3complete")

-- core-rust's schema (`src/storage.rs`).
local SCHEMA = [[
CREATE TABLE IF NOT EXISTS product (
    id INTEGER NOT NULL PRIMARY KEY,
    title TEXT NOT NULL,
    description TEXT NOT NULL,
    category TEXT NOT NULL,
    brand TEXT,
    price REAL NOT NULL,
    discount_percentage REAL NOT NULL,
    discounted_price REAL NOT NULL,
    rating REAL NOT NULL,
    stock INTEGER NOT NULL,
    thumbnail TEXT NOT NULL,
    seen_generation INTEGER NOT NULL,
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
    id, title, description, category, brand, price, discount_percentage, discounted_price, rating, stock, thumbnail,
    seen_generation, deleted
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)]]
local SOFT_DELETE_UNSEEN_BEFORE = "UPDATE product SET deleted = 1 WHERE seen_generation < ?"
local DELETE_TAGS_OF = "DELETE FROM product_tag WHERE product_id = ?"
local INSERT_TAG = "INSERT INTO product_tag (product_id, position, tag) VALUES (?, ?, ?)"
local BY_ID = [[
SELECT id, title, description, category, brand, price, discount_percentage, discounted_price, rating, stock, thumbnail
FROM product WHERE id = ? AND deleted = 0]]
local TAGS_OF = "SELECT tag FROM product_tag WHERE product_id = ? ORDER BY position"
-- What each sort orders by, ascending, ahead of the id.
local SORT_KEYS = {
    ["price-asc"] = "discounted_price",
    ["price-desc"] = "-discounted_price",
    ["rating-desc"] = "-rating",
}

-- A page ordered by a key then id, starting after the row whose key and id are the cursor's key and `?1`:
-- formatted with the key, the cursor's key and the key again.
local SUMMARIES_AFTER = [[
SELECT id, title, price, discounted_price, rating, thumbnail
FROM product WHERE deleted = 0 AND (?1 IS NULL OR (%s, id) > (%s, ?1))
  AND (?3 IS NULL OR title LIKE ?3 ESCAPE '\' OR brand LIKE ?3 ESCAPE '\')
  AND (?4 IS NULL OR category = ?4)
  AND (?5 IS NULL OR discounted_price >= ?5)
  AND (?6 IS NULL OR discounted_price <= ?6)
ORDER BY %s, id LIMIT ?2]]

--- A statement per sort. The cursor's key is read from its row, so a cursor that isn't a stored product's id
-- compares as NULL and the page is empty; the id sort compares the cursor itself.
local function prepare_summaries(db)
    local statements = { id = db:prepare(SUMMARIES_AFTER:format("id", "?1", "id")) }
    for sort, key in pairs(SORT_KEYS) do
        local cursor_key = ("(SELECT %s FROM product WHERE id = ?1)"):format(key)
        statements[sort] = db:prepare(SUMMARIES_AFTER:format(key, cursor_key, key))
    end
    return statements
end

local CATEGORIES = "SELECT DISTINCT category FROM product WHERE deleted = 0 ORDER BY category"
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
        soft_delete_unseen_before = db:prepare(SOFT_DELETE_UNSEEN_BEFORE),
        delete_tags_of = db:prepare(DELETE_TAGS_OF),
        insert_tag = db:prepare(INSERT_TAG),
        by_id = db:prepare(BY_ID),
        tags_of = db:prepare(TAGS_OF),
        summaries = prepare_summaries(db),
        distinct_categories = db:prepare(CATEGORIES),
        counts = db:prepare(COUNTS),
        db = db,
    }, storage)
end

local function write(statement, ...)
    statement:bind_values(...)
    statement:step()
    return statement:reset() == sqlite3.OK
end

local function upsert_one(self, item, generation)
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
        product.discounted_price(item.price, item.discountPercentage),
        item.rating,
        item.stock,
        item.thumbnail,
        generation
    ) and write(self.delete_tags_of, item.id)
    for position, tag in ipairs(item.tags) do
        written = written and write(self.insert_tag, item.id, position - 1, tag)
    end
    return written
end

local function upsert_all(self, products, generation)
    for _, item in ipairs(products) do
        if not upsert_one(self, item, generation) then
            return false
        end
    end
    return true
end

--- Stores `products`, valid ones from a decoded page, by `id` in one transaction, replacing their tags and
-- marking each as seen by the walk of `generation`. A page that `ends_walk` also soft-deletes, in that
-- transaction, every product the walk didn't see. Returns true, or nil and "storage-failed" with nothing changed.
function storage:upsert(products, generation, ends_walk)
    self.db:exec("BEGIN")
    local stored = upsert_all(self, products, generation)
        and (not ends_walk or write(self.soft_delete_unseen_before, generation))
    if stored and self.db:exec("COMMIT") == sqlite3.OK then
        return true
    end
    self.db:exec("ROLLBACK")
    return nil, "storage-failed"
end

--- The stored product with `id`, its columns by name and its `tags` in the order ingested; nil when there is
-- none or it is soft-deleted, and nil and "storage-failed" when it can't be read.
function storage:get(id)
    self.by_id:bind_values(id)
    local found = self.by_id:step() == sqlite3.ROW and self.by_id:get_named_values()
    if self.by_id:reset() ~= sqlite3.OK then
        return nil, "storage-failed"
    end
    if not found then
        return nil
    end
    found.tags = {}
    self.tags_of:bind_values(id)
    while self.tags_of:step() == sqlite3.ROW do
        found.tags[#found.tags + 1] = self.tags_of:get_value(0)
    end
    if self.tags_of:reset() ~= sqlite3.OK then
        return nil, "storage-failed"
    end
    return found
end

--- A `LIKE` pattern matching `text` anywhere, with its wildcards taken literally.
local function like_pattern(text)
    return "%" .. text:gsub("[\\%%_]", "\\%0") .. "%"
end

--- The first `limit` products that aren't soft-deleted and that `filters` keeps, in `sort` order, after the
-- product with the id `cursor`, or from the first when it is nil: each one's summary columns by name; nil and
-- "storage-failed" when they can't be read. `filters` is `{ text, category, min_price, max_price }`, and a nil
-- one keeps every product: `text` is a substring of the title or brand, ignoring ASCII case, and the prices
-- bound the discounted price, inclusive. `sort` is "id", "price-asc" or "price-desc" (by discounted price) or
-- "rating-desc"; ties order by ascending id. Any other `sort` is the caller's error and raises: the contract has
-- no result for it, and a bridge maps its own enum onto these names.
function storage:summaries_after(cursor, limit, filters, sort)
    local summaries = {}
    local statement = self.summaries[sort]
    statement:bind_values(
        cursor,
        limit,
        filters.text and like_pattern(filters.text),
        filters.category,
        filters.min_price,
        filters.max_price
    )
    while statement:step() == sqlite3.ROW do
        summaries[#summaries + 1] = statement:get_named_values()
    end
    if statement:reset() ~= sqlite3.OK then
        return nil, "storage-failed"
    end
    return summaries
end

--- The distinct categories of the products that aren't soft-deleted, sorted; nil and "storage-failed" when they
-- can't be read.
function storage:categories()
    local categories = {}
    while self.distinct_categories:step() == sqlite3.ROW do
        categories[#categories + 1] = self.distinct_categories:get_value(0)
    end
    if self.distinct_categories:reset() ~= sqlite3.OK then
        return nil, "storage-failed"
    end
    return categories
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
