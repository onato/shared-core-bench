--- Offset paging over the remote API: one request is pending until a page for it is stored.
local remote_paging = {}
remote_paging.__index = remote_paging

function remote_paging.new(base_url, page_size)
    return setmetatable(
        { base_url = base_url, page_size = page_size, pending_id = 1, skip = 0, generation = 0 },
        remote_paging
    )
end

--- The pending request, or nil once the walk has reached the total the API reported.
function remote_paging:next()
    if self.total and self.skip >= self.total then
        return nil
    end
    return {
        request_id = self.pending_id,
        url = ("%s?limit=%d&skip=%d"):format(self.base_url, self.page_size, self.skip),
    }
end

--- Whether `request_id` is the pending request's.
function remote_paging:is_pending(request_id)
    return request_id == self.pending_id
end

--- Starts a new walk from the first page, under the next generation and a request id of its own.
function remote_paging:restart()
    self.pending_id = self.pending_id + 1
    self.skip = 0
    self.generation = self.generation + 1
end

--- The total to go by after a page reporting `reported_total`: one that isn't a number keeps the total
--- an earlier page reported.
function remote_paging:total_after(reported_total)
    return type(reported_total) == "number" and reported_total or self.total
end

--- Whether a page reporting `reported_total` for the pending request ends the walk.
function remote_paging:is_last_page(reported_total)
    local total = self:total_after(reported_total)
    return total ~= nil and self.skip + self.page_size >= total
end

--- Moves to the request after a stored page.
function remote_paging:advance(reported_total)
    self.total = self:total_after(reported_total)
    self.pending_id = self.pending_id + 1
    self.skip = self.skip + self.page_size
end

return remote_paging
