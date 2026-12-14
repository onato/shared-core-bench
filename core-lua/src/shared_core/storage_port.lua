local product = require("shared_core.product")

--- The products in storage the host owns, reached through a port: a table of host functions that run the
-- embedded schema and SQL (`SPEC.md` → Storage port). Each returns its value, or nil and a message.
--   transaction(block)                 runs `block` between begin and commit: true. When `block` returns nil
--                                      and a message, or the commit fails, it rolls back and returns them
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

--- What `port_function` returns for the arguments, or nil and a message when it raises instead: a failure is
-- a result to the core (`SPEC.md` → Storage port), whatever the host function does.
local function call(port_function, ...)
    local returned, value, problem = pcall(port_function, ...)
    if not returned then
        return nil, tostring(value)
    end
    return value, problem
end

--- As `storage:upsert`, in one transaction of the port's, which rolls back when a write in it fails.
function storage_port:upsert(products, generation, ends_walk)
    local rows = {}
    for index, item in ipairs(products) do
        rows[index] = row_of(item)
    end
    local port = self.port
    local stored = call(port.transaction, function()
        if self.chatty then
            for _, row in ipairs(rows) do
                local written, problem = call(port.upsert_one, row, generation)
                if not written then
                    return nil, problem
                end
            end
        else
            local written, problem = call(port.upsert, rows, generation)
            if not written then
                return nil, problem
            end
        end
        if ends_walk then
            return call(port.mark_missing_deleted, generation)
        end
        return true
    end)
    if not stored then
        return nil, "storage-failed"
    end
    return true
end

--- A read's value as `call` returns it, or nil and "storage-failed" when it has none.
local function read(value)
    if value == nil then
        return nil, "storage-failed"
    end
    return value
end

function storage_port:get(id)
    local found, problem = call(self.port.get, id)
    -- No product is nil too, but comes without a message.
    if found == nil and problem then
        return nil, "storage-failed"
    end
    return found
end

function storage_port:summaries_after(cursor, limit, filters, sort)
    local query = {
        text = filters.text,
        category = filters.category,
        min_price = filters.min_price,
        max_price = filters.max_price,
        sort = sort,
    }
    return read(call(self.port.query, query, cursor, limit))
end

function storage_port:categories()
    return read(call(self.port.categories))
end

function storage_port:stats()
    return read(call(self.port.stats))
end

return storage_port
