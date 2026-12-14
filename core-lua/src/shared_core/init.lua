local ingest = require("shared_core.ingest")
local product = require("shared_core.product")
local query = require("shared_core.query")
local remote_paging = require("shared_core.remote_paging")
local storage = require("shared_core.storage")
local storage_port = require("shared_core.storage_port")

local shared_core = {}

local Core = {}
Core.__index = Core

function shared_core.version()
    return "dev-1"
end

--- A core storing products in the SQLite database at `path`, over the API at `config.base_url`, fetched
-- `config.page_size` products at a time; nil and "open-failed" when the database can't be opened.
function shared_core.open_core(path, config)
    local opened = storage.open(path)
    if not opened then
        return nil, "open-failed"
    end
    return setmetatable({ paging = remote_paging.new(config.base_url, config.page_size), storage = opened }, Core)
end

--- A core storing products through `port`, the host's storage, instead of a database of its own, handing over
-- each ingested page as `calls` says: "batched" or "chatty" (`storage_port.new`).
function shared_core.with_port(config, port, calls)
    local paging = remote_paging.new(config.base_url, config.page_size)
    return setmetatable({ paging = paging, storage = storage_port.new(port, calls) }, Core)
end

--- The request the host should make next: `{ request_id, url }`.
function Core:next_fetch()
    return self.paging:next()
end

--- Starts a new walk of the remote API from its first page.
function Core:refresh()
    self.paging:restart()
end

--- Takes the response to the pending request, storing its valid products: `{ accepted, rejected }`. The page
-- that ends a walk also soft-deletes every product the walk didn't return.
function Core:ingest(request_id, status, body)
    if not self.paging:is_pending(request_id) then
        return { error = "unknown-request" }
    end
    if status < 200 or status >= 300 then
        return { error = "http-status", status = status }
    end
    local page, problem = ingest.decode_page(body)
    if not page then
        return { error = problem }
    end
    local valid = {}
    for _, item in ipairs(page.products) do
        if product.is_valid(item) then
            valid[#valid + 1] = item
        end
    end
    local stored, failure = self.storage:upsert(valid, self.paging.generation, self.paging:is_last_page(page.total))
    if not stored then
        return { error = failure }
    end
    self.paging:advance(page.total)
    return { accepted = #valid, rejected = #page.products - #valid }
end

--- The stored product with `id`, as `storage:get` reads it, with its `rating_bucket` and `stock_status`; nil
-- when there is none or it is soft-deleted, `{ error = "storage-failed" }` when it can't be read.
function Core:detail(id)
    local found, failure = self.storage:get(id)
    if not found then
        return failure and { error = failure }
    end
    found.rating_bucket = product.rating_bucket(found.rating)
    found.stock_status = product.stock_status(found.stock)
    return found
end

--- A page of product summaries, as `query.page` gives it.
function Core:page(cursor, size, filters, sort)
    return query.page(self.storage, cursor, size, filters, sort)
end

--- The categories of the stored products that aren't soft-deleted, sorted and distinct;
-- `{ error = "storage-failed" }` when they can't be read.
function Core:categories()
    local categories, failure = self.storage:categories()
    return categories or { error = failure }
end

--- `{ product_count, deleted_count }`: the products stored, and how many of them are soft-deleted.
function Core:stats()
    local stats, failure = self.storage:stats()
    return stats or { error = failure }
end

return shared_core
