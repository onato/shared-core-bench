local runner = require("spec.contract.runner")
local shared_core = require("shared_core")
local sqlite_port = require("spec.support.sqlite_port")

local NOT_IMPLEMENTED = { error = "not-implemented" }
local CONFIG = { base_url = "https://dummyjson.com/products", page_size = 20 }

--- Maps the contract's JSON onto the Lua core: the twin of core-rust's `RustContractCore`.
-- A step the core doesn't have yet answers `not-implemented`, so its pending cases fail without aborting the run.
local function lua_contract_core(core)
    core = core or shared_core.open_core(":memory:", CONFIG)
    local steps = {}

    function steps.ingest(_, args)
        return core:ingest(args.requestId, args.status, args.body)
    end

    function steps.nextFetch()
        local request = core:next_fetch()
        return request and { requestId = request.request_id, url = request.url } or runner.null
    end

    function steps.refresh()
        core:refresh()
        return runner.null
    end

    function steps.detail(_, args)
        local detail = core:detail(args.id)
        if not detail or detail.error then
            return detail or runner.null
        end
        return {
            id = detail.id,
            title = detail.title,
            description = detail.description,
            category = detail.category,
            brand = detail.brand or runner.null,
            price = detail.price,
            discountPercentage = detail.discount_percentage,
            discountedPrice = detail.discounted_price,
            rating = detail.rating,
            ratingBucket = detail.rating_bucket,
            stock = detail.stock,
            stockStatus = detail.stock_status,
            thumbnail = detail.thumbnail,
            tags = detail.tags,
        }
    end

    function steps.page(_, args)
        local asked = args.query or {}
        local page = core:page(args.cursor ~= runner.null and args.cursor or nil, args.size, {
            text = asked.text,
            category = asked.category,
            min_price = asked.minPrice,
            max_price = asked.maxPrice,
        }, asked.sort)
        if page.error then
            return page
        end
        local items = {}
        for index, item in ipairs(page.items) do
            items[index] = {
                id = item.id,
                title = item.title,
                price = item.price,
                discountedPrice = item.discounted_price,
                rating = item.rating,
                thumbnail = item.thumbnail,
            }
        end
        return { items = items, nextCursor = page.next_cursor or runner.null }
    end

    function steps.categories()
        return core:categories()
    end

    function steps.stats()
        local stats = core:stats()
        return { productCount = stats.product_count, deletedCount = stats.deleted_count }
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
        local failures = runner.run_all("../contract/cases", "contract-pending", function(path)
            local _, problem = shared_core.open_core(path, CONFIG)
            return { error = problem }
        end, lua_contract_core)

        assert.are.equal(nil, failures)
    end)

    --- The failures of the contract cases on cores whose storage is the test port, written to as `calls` says.
    local function failures_on_port(calls)
        return runner.run_all("../contract/cases", "contract-pending", function(path)
            local _, problem = shared_core.open_core(path, CONFIG)
            return { error = problem }
        end, function()
            return lua_contract_core(shared_core.with_port(CONFIG, sqlite_port(), calls))
        end)
    end

    it("passes every contract case on the batched storage port", function()
        local failures = failures_on_port("batched")

        assert.are.equal(nil, failures)
    end)

    it("passes every contract case on the chatty storage port", function()
        local failures = failures_on_port("chatty")

        assert.are.equal(nil, failures)
    end)
end)
