-- luacheck: std +busted
local shared_core = require("shared_core")

describe("version", function()
    it("is the version the rockspec gives the core", function()
        local rockspec = {}
        assert(loadfile("shared-core-dev-1.rockspec", "t", rockspec))()

        assert.are.equal(rockspec.version, shared_core.version())
    end)
end)
