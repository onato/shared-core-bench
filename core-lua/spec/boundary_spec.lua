local boundary = require("shared_core.boundary")

describe("the boundary probes", function()
    it("no_op returns nothing", function()
        assert.are.equal(0, select("#", boundary.no_op()))
    end)

    it("echo returns the text it was given", function()
        assert.are.equal("héllo", boundary.echo("héllo"))
    end)

    it("bytes_in counts the bytes it received", function()
        assert.are.equal(5, boundary.bytes_in("\1\2\0\4\5"))
    end)

    it("records returns count summaries numbered from one", function()
        local function summary(id, title, thumbnail)
            return { id = id, title = title, price = 10.0, discounted_price = 9.0, rating = 4.5, thumbnail = thumbnail }
        end

        assert.are.same({
            summary(1, "Product 1", "https://cdn.dummyjson.com/1.png"),
            summary(2, "Product 2", "https://cdn.dummyjson.com/2.png"),
            summary(3, "Product 3", "https://cdn.dummyjson.com/3.png"),
        }, boundary.records(3))
    end)

    it("callback calls back once per index in order and returns the count", function()
        local indices = {}

        local count = boundary.callback(5, function(index)
            indices[#indices + 1] = index
        end)

        assert.are.same({ 0, 1, 2, 3, 4 }, indices)
        assert.are.equal(5, count)
    end)
end)
