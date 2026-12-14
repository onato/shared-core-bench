local ingest = require("shared_core.ingest")
local product = require("shared_core.product")
local remote_paging = require("shared_core.remote_paging")

local shared_core = {}

local Core = {}
Core.__index = Core

function shared_core.version()
    return "dev-1"
end

--- A core over the API at `config.base_url`, fetched `config.page_size` products at a time.
function shared_core.new(config)
    return setmetatable({ paging = remote_paging.new(config.base_url, config.page_size) }, Core)
end

--- The request the host should make next: `{ request_id, url }`.
function Core:next_fetch()
    return self.paging:next()
end

--- Takes the response to the pending request: `{ accepted, rejected }`.
function Core:ingest(_, _, body)
    local page, problem = ingest.decode_page(body)
    if not page then
        return { error = problem }
    end
    local accepted = 0
    for _, item in ipairs(page.products) do
        if product.is_valid(item) then
            accepted = accepted + 1
        end
    end
    self.paging:advance(page.total)
    return { accepted = accepted, rejected = #page.products - accepted }
end

return shared_core
