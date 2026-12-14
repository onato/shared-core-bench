local sqlite3 = require("lsqlite3complete")

-- `storage.lua`'s schema and SQL, as the app's port has its own copy of them (`SPEC.md` → Storage port).
local SCHEMA = [[
CREATE TABLE product (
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
CREATE TABLE product_tag (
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
local DELETE_TAGS_OF = "DELETE FROM product_tag WHERE product_id = ?"
local INSERT_TAG = "INSERT INTO product_tag (product_id, position, tag) VALUES (?, ?, ?)"
local SOFT_DELETE_UNSEEN_BEFORE = "UPDATE product SET deleted = 1 WHERE seen_generation < ?"
local BY_ID = [[
SELECT id, title, description, category, brand, price, discount_percentage, discounted_price, rating, stock, thumbnail
FROM product WHERE id = ? AND deleted = 0]]
local TAGS_OF = "SELECT tag FROM product_tag WHERE product_id = ? ORDER BY position"
local SORT_KEYS = {
    id = "id",
    ["price-asc"] = "discounted_price",
    ["price-desc"] = "-discounted_price",
    ["rating-desc"] = "-rating",
}
local SUMMARIES_AFTER = [[
SELECT id, title, price, discounted_price, rating, thumbnail
FROM product WHERE deleted = 0 AND (?1 IS NULL OR (%s, id) > (%s, ?1))
  AND (?3 IS NULL OR title LIKE ?3 ESCAPE '\' OR brand LIKE ?3 ESCAPE '\')
  AND (?4 IS NULL OR category = ?4)
  AND (?5 IS NULL OR discounted_price >= ?5)
  AND (?6 IS NULL OR discounted_price <= ?6)
ORDER BY %s, id LIMIT ?2]]
local CATEGORIES = "SELECT DISTINCT category FROM product WHERE deleted = 0 ORDER BY category"
local COUNTS = [[
SELECT count(*) AS product_count, count(*) FILTER (WHERE deleted = 1) AS deleted_count FROM product]]

--- `call`, answering `nil, err` where it raises: a port never raises across the boundary.
local function returning_errors(call)
    return function(...)
        local ok, result = pcall(call, ...)
        if ok then
            return result
        end
        return nil, result
    end
end

--- A storage port on an in-memory database of its own, standing in for the app's port: the twin of core-rust's
-- `rusqlite_test_port`.
return function()
    local db = sqlite3.open_memory()
    assert(db:exec(SCHEMA) == sqlite3.OK, db:errmsg())

    --- The rows `sql` gives with the values bound, each with its columns by name; raises when it fails.
    local function run(sql, ...)
        local statement = db:prepare(sql) or error(db:errmsg())
        statement:bind_values(...)
        local rows = {}
        for row in statement:nrows() do
            rows[#rows + 1] = row
        end
        if statement:finalize() ~= sqlite3.OK then
            error(db:errmsg())
        end
        return rows
    end

    local port = {}

    function port.transaction(block)
        db:exec("BEGIN")
        local done, problem = block()
        if done and db:exec("COMMIT") == sqlite3.OK then
            return true
        end
        problem = problem or db:errmsg()
        db:exec("ROLLBACK")
        return nil, problem
    end

    local function upsert_one(row, generation)
        run(
            UPSERT,
            row.id,
            row.title,
            row.description,
            row.category,
            row.brand,
            row.price,
            row.discount_percentage,
            row.discounted_price,
            row.rating,
            row.stock,
            row.thumbnail,
            generation
        )
        run(DELETE_TAGS_OF, row.id)
        for position, tag in ipairs(row.tags) do
            run(INSERT_TAG, row.id, position - 1, tag)
        end
        return true
    end
    port.upsert_one = upsert_one

    function port.upsert(rows, generation)
        for _, row in ipairs(rows) do
            upsert_one(row, generation)
        end
        return true
    end

    function port.mark_missing_deleted(generation)
        run(SOFT_DELETE_UNSEEN_BEFORE, generation)
        return true
    end

    function port.query(query, cursor, limit)
        local key = SORT_KEYS[query.sort]
        -- Only a stored product's id places a cursor in a key sort.
        local cursor_key = key == "id" and "?1" or ("(SELECT %s FROM product WHERE id = ?1)"):format(key)
        local text = query.text and "%" .. query.text:gsub("[\\%%_]", "\\%0") .. "%"
        local sql = SUMMARIES_AFTER:format(key, cursor_key, key)
        return run(sql, cursor, limit, text, query.category, query.min_price, query.max_price)
    end

    function port.get(id)
        local found = run(BY_ID, id)[1]
        if found then
            found.tags = {}
            for index, row in ipairs(run(TAGS_OF, id)) do
                found.tags[index] = row.tag
            end
        end
        return found
    end

    function port.categories()
        local categories = {}
        for index, row in ipairs(run(CATEGORIES)) do
            categories[index] = row.category
        end
        return categories
    end

    function port.stats()
        return run(COUNTS)[1]
    end

    for name, call in pairs(port) do
        if name ~= "transaction" then
            port[name] = returning_errors(call)
        end
    end
    return port
end
