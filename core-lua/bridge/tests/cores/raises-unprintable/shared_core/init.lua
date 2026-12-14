error(setmetatable({}, {
    __tostring = function()
        error("no message for this one", 0)
    end,
}))
