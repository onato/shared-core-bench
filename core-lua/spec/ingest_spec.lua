local ingest = require("shared_core.ingest")

describe("decoding a product page", function()
    it("reports a body that is one number ending in a point as invalid JSON", function()
        local page, problem = ingest.decode_page("1.")

        assert.are.same({ nil, "invalid-json" }, { page, problem })
    end)

    it("keeps a string that holds a quote and then a number ending in a point", function()
        local page, problem = ingest.decode_page([[{"products": [], "note": "say \"1. go\""}]])

        assert.are.equal(nil, problem)
        assert.are.equal('say "1. go"', page.note)
    end)

    it("ends a string at the quote after an escaped backslash", function()
        local page, problem = ingest.decode_page([[{"products": [], "path": "C:\\", "step": "1."}]])

        assert.are.equal(nil, problem)
        assert.are.same({ path = "C:\\", step = "1." }, { path = page.path, step = page.step })
    end)
end)
