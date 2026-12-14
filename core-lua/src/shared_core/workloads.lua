--- Entry points for the core workloads (SPEC.md 6–9) that no contract call isolates.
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

return workloads
