--- Entry points for the boundary micro-benchmarks (SPEC.md 1–5) and nothing else: each does as little as its
-- shape allows, so a measurement is the cost of crossing into the core and back.
local boundary = {}

function boundary.no_op() end

function boundary.echo(text)
    return text
end

function boundary.bytes_in(bytes)
    return #bytes
end

--- `count` product summaries, as `page` returns them, numbered from one.
function boundary.records(count)
    local records = {}
    for id = 1, count do
        records[id] = {
            id = id,
            title = "Product " .. id,
            price = 10.0,
            discounted_price = 9.0,
            rating = 4.5,
            thumbnail = ("https://cdn.dummyjson.com/%d.png"):format(id),
        }
    end
    return records
end

--- Calls `on_call` with each index from 0 to `times - 1`, and returns how many calls it made.
function boundary.callback(times, on_call)
    for index = 0, times - 1 do
        on_call(index)
    end
    return times
end

return boundary
