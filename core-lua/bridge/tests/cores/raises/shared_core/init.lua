error(setmetatable({}, {
    __tostring = function()
        return "the core refuses to load"
    end,
}))
