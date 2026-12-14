--- Offset paging over the remote API: one request is pending until a page for it is stored.
local remote_paging = {}
remote_paging.__index = remote_paging

function remote_paging.new(base_url, page_size)
    return setmetatable({ base_url = base_url, page_size = page_size, pending_id = 1, skip = 0 }, remote_paging)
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

--- Moves to the request after a stored page. A page without a `reported_total` leaves the total as it was.
function remote_paging:advance(reported_total)
    self.total = reported_total or self.total
    self.pending_id = self.pending_id + 1
    self.skip = self.skip + self.page_size
end

return remote_paging
