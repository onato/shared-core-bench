local product = require("shared_core.product")

--- The products in storage the host owns, reached through a port: a table of host functions that run the
-- embedded schema and SQL (`SPEC.md` → Storage port). Each returns its value, or nil and a message.
--   transaction(block)                 runs `block` between begin and commit: true
--   upsert(rows, generation)           writes the rows, each as seen by the walk of `generation`: true
--   upsert_one(row, generation)        writes one row so: true
--   mark_missing_deleted(generation)   soft-deletes every product that walk didn't see: true
--   query(query, cursor, limit)        `storage:summaries_after`'s rows; `query` is its filters and `sort`
--   get(id)                            `storage:get`'s product
--   categories(), stats()              as `storage`'s
-- A row is a product's stored columns by name, `discounted_price` among them, and its `tags`.
local storage_port = {}
storage_port.__index = storage_port

--- The storage behind `port`, with `storage`'s methods. `calls` is how it hands over an ingested page:
-- "batched", one `upsert` with every row, or "chatty", an `upsert_one` for each. Any other `calls` is the
-- caller's error and raises: a misspelt variant would otherwise be measured as batched.
function storage_port.new(port, calls)
    if calls ~= "batched" and calls ~= "chatty" then
        error(('calls is "%s": neither "batched" nor "chatty"'):format(calls), 0)
    end
    return setmetatable({ port = port, chatty = calls == "chatty" }, storage_port)
end

local function row_of(item)
    return {
        id = item.id,
        title = item.title,
        description = item.description,
        category = item.category,
        -- lua-cjson decodes a JSON null to `cjson.null`, a userdata no port can bind.
        brand = type(item.brand) == "string" and item.brand or nil,
        price = item.price,
        discount_percentage = item.discountPercentage,
        discounted_price = product.discounted_price(item.price, item.discountPercentage),
        rating = item.rating,
        stock = item.stock,
        thumbnail = item.thumbnail,
        tags = item.tags,
    }
end

--- As `storage:upsert`, in one transaction of the port's.
function storage_port:upsert(products, generation, ends_walk)
    local rows = {}
    for index, item in ipairs(products) do
        rows[index] = row_of(item)
    end
    local port = self.port
    return port.transaction(function()
        if self.chatty then
            for _, row in ipairs(rows) do
                port.upsert_one(row, generation)
            end
        else
            port.upsert(rows, generation)
        end
        if ends_walk then
            port.mark_missing_deleted(generation)
        end
        return true
    end)
end

function storage_port:get(id)
    return self.port.get(id)
end

function storage_port:summaries_after(cursor, limit, filters, sort)
    local query = {
        text = filters.text,
        category = filters.category,
        min_price = filters.min_price,
        max_price = filters.max_price,
        sort = sort,
    }
    return self.port.query(query, cursor, limit)
end

function storage_port:categories()
    return self.port.categories()
end

function storage_port:stats()
    return self.port.stats()
end

return storage_port
