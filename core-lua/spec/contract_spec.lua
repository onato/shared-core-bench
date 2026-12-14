local runner = require("spec.contract.runner")
local shared_core = require("shared_core")

local NOT_IMPLEMENTED = { error = "not-implemented" }

--- Maps the contract's JSON onto the Lua core: the twin of core-rust's `RustContractCore`.
-- A step the core doesn't have yet answers `not-implemented`, so its pending cases fail without aborting the run.
local function lua_contract_core()
    local core = shared_core.new({ base_url = "https://dummyjson.com/products", page_size = 20 })
    local steps = {}

    function steps.ingest(_, args)
        return core:ingest(args.requestId, args.status, args.body)
    end

    function steps.nextFetch()
        local request = core:next_fetch()
        return request and { requestId = request.request_id, url = request.url } or runner.null
    end

    return setmetatable(steps, {
        __index = function()
            return function()
                return NOT_IMPLEMENTED
            end
        end,
    })
end

describe("the Lua core", function()
    it("passes every contract case but the pending ones", function()
        local failures = runner.run_all("../contract/cases", "contract-pending", function()
            return NOT_IMPLEMENTED
        end, lua_contract_core)

        assert.are.equal(nil, failures)
    end)
end)
