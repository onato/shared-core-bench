local query = {}

--- Up to `size` summaries of the products in `storage` that `filters` keeps (`storage:summaries_after`; every
-- product when it is nil) in `sort` order ("id" when it is nil), after the product with the id `cursor` or from
-- the first when it is nil: `{ items, next_cursor }`, `next_cursor` being the last item's id when more follow.
-- `{ error = "invalid-page-size" }` when `size` isn't positive, `{ error = "storage-failed" }` when they can't be
-- read.
function query.page(storage, cursor, size, filters, sort)
    if size <= 0 then
        return { error = "invalid-page-size" }
    end
    -- One row past the page tells whether more follow.
    local items, failure = storage:summaries_after(cursor, size + 1, filters or {}, sort or "id")
    if not items then
        return { error = failure }
    end
    local next_cursor
    if #items > size then
        items[#items] = nil
        next_cursor = items[size].id
    end
    return { items = items, next_cursor = next_cursor }
end

return query
