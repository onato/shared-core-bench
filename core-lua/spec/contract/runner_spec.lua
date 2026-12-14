local lfs = require("lfs")
local runner = require("spec.contract.runner")

--- Answers every step, known to the contract or not, with the step's name and the arguments it was given.
local function fake_core(calls)
    return setmetatable({}, {
        __index = function(_, step)
            return function(_, args)
                calls[#calls + 1] = step
                return { step = step, args = args }
            end
        end,
    })
end

--- Answers every step with its `returns` argument.
local returning_core = setmetatable({}, {
    __index = function()
        return function(_, args)
            return args.returns
        end
    end,
})

local ECHO_SHAPE = { "step", "args" }

describe("run_case", function()
    local dir

    before_each(function()
        dir = os.tmpname()
        os.remove(dir)
        assert(lfs.mkdir(dir))
    end)

    after_each(function()
        for name in lfs.dir(dir) do
            os.remove(dir .. "/" .. name)
        end
        assert(lfs.rmdir(dir))
    end)

    local function write_case(name, json)
        local path = dir .. "/" .. name
        local file = assert(io.open(path, "w"))
        file:write(json)
        file:close()
        return path
    end

    it("passes a case whose every step matches, sending each step to the core in order", function()
        local case = write_case(
            "all-steps.json",
            [[{"steps": [
              {"step": "ingest", "args": {"requestId": 1}, "expect": {"step": "ingest", "args": {"requestId": 1}}},
              {"step": "page", "args": {"size": 20}, "expect": {"step": "page", "args": {"size": 20}}},
              {"step": "nextFetch", "expect": {"step": "nextFetch", "args": {}}},
              {"step": "detail", "args": {"id": 1}, "expect": {"step": "detail", "args": {"id": 1}}},
              {"step": "stats", "expect": {"step": "stats", "args": {}}},
              {"step": "refresh", "expect": {"step": "refresh", "args": {}}},
              {"step": "categories", "expect": {"step": "categories", "args": {}}}
            ]}]]
        )
        local calls = {}

        local failure = runner.run_case(case, fake_core(calls), ECHO_SHAPE)

        assert.are.same(
            { calls = { "ingest", "page", "nextFetch", "detail", "stats", "refresh", "categories" } },
            { failure = failure, calls = calls }
        )
    end)

    it("fails on the first differing step, telling an expected 10.0 from an actual 10", function()
        local case = write_case(
            "mismatch.json",
            [[{"steps": [
              {"step": "page", "args": {"size": 1}, "expect": {"step": "page", "args": {"size": 1}}},
              {"step": "page", "args": {"price": 10, "tags": ["a", null], "exact": true, "none": [], "empty": {}},
               "expect": {"step": "page",
                          "args": {"price": 10.0, "tags": ["a", null], "exact": true, "none": [], "empty": {}}}},
              {"step": "stats", "expect": null}
            ]}]]
        )

        assert.are.equal(
            [[mismatch.json step 1 (page) returned a different result
expected:
{
  "args": {
    "empty": {},
    "exact": true,
    "none": [],
    "price": 10.0,
    "tags": [
      "a",
      null
    ]
  },
  "step": "page"
}
actual:
{
  "args": {
    "empty": {},
    "exact": true,
    "none": [],
    "price": 10,
    "tags": [
      "a",
      null
    ]
  },
  "step": "page"
}]],
            runner.run_case(case, fake_core({}), ECHO_SHAPE)
        )
    end)

    it("tells a null result from an empty object", function()
        local case = write_case("nil.json", [[{"steps": [{"step": "stats", "args": {"returns": {}}, "expect": null}]}]])

        assert.are.equal(
            "nil.json step 0 (stats) returned a different result\nexpected:\nnull\nactual:\n{}",
            runner.run_case(case, returning_core, ECHO_SHAPE)
        )
    end)

    it("matches an expected null when the core returns runner.null", function()
        local case = write_case("nothing.json", [[{"steps": [{"step": "nextFetch", "expect": null}]}]])
        local core = {
            nextFetch = function()
                return runner.null
            end,
        }

        local failure = runner.run_case(case, core, ECHO_SHAPE)

        assert.are.same({}, { failure = failure })
    end)

    it("fails on a step type it doesn't know, naming the file and step index", function()
        local case = write_case(
            "typo.json",
            [[{"steps": [
              {"step": "page", "expect": {"step": "page", "args": {}}},
              {"step": "detial", "expect": null}
            ]}]]
        )

        assert.are.equal(
            'typo.json step 1: unknown step type "detial"',
            runner.run_case(case, fake_core({}), ECHO_SHAPE)
        )
    end)

    it("compares a detail product only on the fields its expect lists, showing only those", function()
        local case = write_case(
            "listed-fields.json",
            [[{"steps": [
              {"step": "detail", "args": {"returns": {"id": 1, "title": "Mug", "stock": 7}},
               "expect": {"id": 1, "stock": 7}},
              {"step": "detail", "args": {"returns": {"id": 2, "title": "Cup", "stock": 7}},
               "expect": {"id": 2, "stock": 8}}
            ]}]]
        )

        assert.are.equal(
            [[listed-fields.json step 1 (detail) returned a different result
expected:
{
  "id": 2,
  "stock": 8
}
actual:
{
  "id": 2,
  "stock": 7
}]],
            runner.run_case(case, returning_core, { "id", "title", "stock" })
        )
    end)

    it("fails on a detail product unlike shapes.json, naming the missing and extra fields", function()
        local case = write_case(
            "unlike-shapes.json",
            [[{"steps": [
              {"step": "detail", "args": {"returns": {"id": 1, "colour": "red", "area": 2}}, "expect": {"id": 1}}
            ]}]]
        )

        assert.are.equal(
            "unlike-shapes.json step 0 (detail) returned a product unlike shapes.json: "
                .. 'missing ["title", "stock"], extra ["area", "colour"]',
            runner.run_case(case, returning_core, { "id", "title", "stock" })
        )
    end)

    it("compares a detail step whose expect or result is null or an error whole", function()
        local absent = write_case(
            "absent.json",
            [[{"steps": [
              {"step": "detail", "args": {"returns": null}, "expect": null},
              {"step": "detail", "args": {"returns": {"error": "failed"}}, "expect": {"error": "failed"}},
              {"step": "detail", "args": {"returns": null}, "expect": {"id": 1}}
            ]}]]
        )

        assert.are.equal(
            'absent.json step 2 (detail) returned a different result\nexpected:\n{\n  "id": 1\n}\nactual:\nnull',
            runner.run_case(absent, returning_core, { "id", "stock" })
        )

        local deleted = write_case(
            "deleted.json",
            [[{"steps": [{"step": "detail", "args": {"returns": {"id": 1, "stock": 2}}, "expect": null}]}]]
        )

        assert.are.equal(
            'deleted.json step 0 (detail) returned a different result\nexpected:\nnull\n'
                .. 'actual:\n{\n  "id": 1,\n  "stock": 2\n}',
            runner.run_case(deleted, returning_core, { "id", "stock" })
        )
    end)

    it("shows two floats that differ as different text", function()
        local case = write_case("sum.json", [[{"steps": [
          {"step": "stats", "args": {"returns": [0.30000000000000004, 10.0]}, "expect": [0.3, 10.0]}
        ]}]])

        assert.are.equal(
            "sum.json step 0 (stats) returned a different result\nexpected:\n[\n  0.3,\n  10.0\n]\n"
                .. "actual:\n[\n  0.30000000000000004,\n  10.0\n]",
            runner.run_case(case, returning_core, ECHO_SHAPE)
        )
    end)

    it("shows an array a core built in Lua as an array", function()
        local case = write_case("built.json", [[{"steps": [{"step": "categories", "expect": ["a"]}]}]])
        local core = {
            categories = function()
                return { "a", "b" }
            end,
        }

        assert.are.equal(
            'built.json step 0 (categories) returned a different result\nexpected:\n[\n  "a"\n]\n'
                .. 'actual:\n[\n  "a",\n  "b"\n]',
            runner.run_case(case, core, ECHO_SHAPE)
        )
    end)

    it("raises a case file that isn't JSON with its path and what is wrong", function()
        local case = write_case("typo.json", [[{"steps": [}]])

        assert.has_error(function()
            runner.run_case(case, fake_core({}), ECHO_SHAPE)
        end, case .. ": no valid JSON value at line 1, column 12")
    end)
end)

describe("run_all", function()
    local OPEN_CASE = [[{"open": {"dbPath": "<unwritable>"}, "expectOpen": {"error": "open-failed"}}]]
    local root, cases, pending

    local function write(path, text)
        local file = assert(io.open(path, "w"))
        file:write(text)
        file:close()
    end

    local function new_core()
        return returning_core
    end

    before_each(function()
        root = os.tmpname()
        os.remove(root)
        cases, pending = root .. "/cases", root .. "/contract-pending"
        assert(lfs.mkdir(root))
        assert(lfs.mkdir(cases))
        write(root .. "/shapes.json", [[{"detail": ["id", "stock"]}]])
        write(pending, "")
    end)

    after_each(function()
        for name in lfs.dir(cases) do
            os.remove(cases .. "/" .. name)
        end
        assert(lfs.rmdir(cases))
        for name in lfs.dir(root) do
            os.remove(root .. "/" .. name)
        end
        assert(lfs.rmdir(root))
    end)

    it("hands an open case's opener a path under a regular file, passing when it returns expectOpen", function()
        write(cases .. "/open.json", OPEN_CASE)
        local parent_mode
        local function open(path)
            parent_mode = lfs.attributes(path:match("^(.*)/[^/]+$"), "mode")
            return { error = "open-failed" }
        end

        local failures = runner.run_all(cases, pending, open, new_core)

        assert.are.same({ parent_mode = "file" }, { failures = failures, parent_mode = parent_mode })
    end)

    it("fails an open case whose opener returns something else, naming the file", function()
        write(cases .. "/open.json", OPEN_CASE)
        local function open()
            return runner.null
        end

        local failures = runner.run_all(cases, pending, open, new_core)

        assert.are.equal(
            'open.json open returned a different result\nexpected:\n{\n  "error": "open-failed"\n}\nactual:\nnull',
            failures
        )
    end)

    it("reports an unlisted case that fails and a pending one that passes, in name order", function()
        write(pending, "b-pending-fails\nd-passes\n")
        write(cases .. "/a-fails.json", [[{"steps": [{"step": "stats", "args": {"returns": 2}, "expect": 1}]}]])
        write(cases .. "/b-pending-fails.json", [[{"steps": [{"step": "stats", "expect": 1}]}]])
        write(
            cases .. "/c-passes.json",
            [[{"steps": [{"step": "detail", "args": {"returns": {"id": 1, "stock": 2}}, "expect": {"id": 1}}]}]]
        )
        write(cases .. "/d-passes.json", [[{"steps": [{"step": "stats", "args": {"returns": 1}, "expect": 1}]}]])
        write(cases .. "/notes.txt", "not a case")

        local cores = 0
        local function counted_core()
            cores = cores + 1
            return returning_core
        end

        local failures = runner.run_all(cases, pending, error, counted_core)

        assert.are.same({
            failures = "a-fails.json step 0 (stats) returned a different result\nexpected:\n1\nactual:\n2\n"
                .. "d-passes passes: delete it from contract-pending",
            cores = 4,
        }, { failures = failures, cores = cores })
    end)
end)
