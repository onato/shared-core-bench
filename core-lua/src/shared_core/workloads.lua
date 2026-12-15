--- Entry points for the core workloads (SPEC.md 6–9) that no contract call isolates.
local cjson = require("cjson.safe")
local dkjson = require("dkjson")
local ingest = require("shared_core.ingest")
local product = require("shared_core.product")

local workloads = {}

--- Benchmark 6: decodes and validates a page without storing it, answering as `ingest` does.
function workloads.decode(body)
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
    return { accepted = accepted, rejected = #page.products - accepted }
end

--- Benchmark 6 on pure-Lua dkjson: answers as `decode` does.
function workloads.decode_dkjson(body)
    -- dkjson marks an array with the metatable it is given, and `product.is_valid` looks for lua-cjson's.
    -- A null decoded to nil would leave no element in its array, so it is lua-cjson's too.
    -- It recurses once per level of nesting with no limit, and Lua raises when the stack runs out.
    local decoded, page, _, problem = pcall(dkjson.decode, body, 1, cjson.null, nil, cjson.array_mt)
    if not decoded or problem then
        return { error = "invalid-json" }
    end
    if type(page) ~= "table" or getmetatable(page.products) ~= cjson.array_mt then
        return { error = "not-a-product-page" }
    end
    local accepted = 0
    for _, item in ipairs(page.products) do
        if product.is_valid(item) then
            accepted = accepted + 1
        end
    end
    return { accepted = accepted, rejected = #page.products - accepted }
end

return workloads
