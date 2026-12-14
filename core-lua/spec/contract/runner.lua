--- Runs contract cases against a core, by the rules in contract/README.md → Runners.
-- A core is a table with one method per contract step, each taking the step's `args` and returning its result.
local json = require("dkjson")
local lfs = require("lfs")

local runner = { null = json.null }

local STEPS = { ingest = 1, page = 1, detail = 1, nextFetch = 1, refresh = 1, categories = 1, stats = 1 }

-- Read with dkjson: lua-cjson decodes `10` and `10.0` to the same float.
local function read_json(path)
    local file = assert(io.open(path))
    local text = file:read("a")
    file:close()
    local value, _, problem = json.decode(text, 1, json.null)
    return assert(value, ("%s: %s"):format(path, problem))
end

local function is_object_or_array(value)
    return type(value) == "table" and value ~= json.null
end

--- Numbers are equal only as written: `10.0` is a float and `10` an integer.
local function equal(expected, actual)
    if not (is_object_or_array(expected) and is_object_or_array(actual)) then
        return expected == actual and math.type(expected) == math.type(actual)
    end
    for key, value in pairs(expected) do
        if not equal(value, actual[key]) then
            return false
        end
    end
    for key in pairs(actual) do
        if expected[key] == nil then
            return false
        end
    end
    return true
end

local function is_array(value)
    return #value > 0 or (getmetatable(value) or {}).__jsontype == "array"
end

--- The shortest text that reads back as the same float, with `.0` kept on a whole one.
local function float_text(value)
    for digits = 15, 17 do
        local text = ("%%.%dg"):format(digits):format(value)
        if tonumber(text) == value then
            return text:match("^-?%d+$") and text .. ".0" or text
        end
    end
end

--- `value` as JSON with sorted keys, two spaces to a level.
local function pretty(value, indent)
    indent = indent or ""
    if value == json.null then
        return "null"
    elseif math.type(value) == "float" then
        return float_text(value)
    elseif not is_object_or_array(value) then
        return type(value) == "string" and json.quotestring(value) or tostring(value)
    end
    local lines = {}
    if is_array(value) then
        for _, item in ipairs(value) do
            lines[#lines + 1] = indent .. "  " .. pretty(item, indent .. "  ")
        end
    else
        for key, item in pairs(value) do
            lines[#lines + 1] = indent .. "  " .. json.quotestring(key) .. ": " .. pretty(item, indent .. "  ")
        end
        table.sort(lines)
    end
    local open, close = is_array(value) and "[" or "{", is_array(value) and "]" or "}"
    return #lines == 0 and open .. close or open .. "\n" .. table.concat(lines, ",\n") .. "\n" .. indent .. close
end

local function differs(what, expected, actual)
    return ("%s returned a different result\nexpected:\n%s\nactual:\n%s"):format(what, pretty(expected), pretty(actual))
end

--- Whether a `detail` result is a product, not `null` or `{"error": …}`.
local function is_product(result)
    return is_object_or_array(result) and result.error == nil
end

local function names(fields)
    local quoted = {}
    for index, field in ipairs(fields) do
        quoted[index] = json.quotestring(field)
    end
    return "[" .. table.concat(quoted, ", ") .. "]"
end

--- How `product`'s fields are unlike `shapes`, the fields a `detail` product has; nil when they are the same.
local function unlike_shape(product, shapes)
    local missing, extra, known = {}, {}, {}
    for _, field in ipairs(shapes) do
        known[field] = true
        if product[field] == nil then
            missing[#missing + 1] = field
        end
    end
    for field in pairs(product) do
        if not known[field] then
            extra[#extra + 1] = field
        end
    end
    table.sort(extra)
    local unlike = ("a product unlike shapes.json: missing %s, extra %s"):format(names(missing), names(extra))
    return #missing + #extra > 0 and unlike or nil
end

--- A `detail` product cut to the fields `expected` lists; every other result whole.
local function compared(kind, expected, actual)
    if not (kind == "detail" and is_product(expected) and is_product(actual)) then
        return actual
    end
    local listed = {}
    for field in pairs(expected) do
        listed[field] = actual[field]
    end
    return listed
end

--- Sends each step of the case at `path` to `core`, checking `detail` products against `shapes`.
-- Returns the failure, or nil when the case passes.
function runner.run_case(path, core, shapes)
    local file = path:match("[^/]+$")
    for index, step in ipairs(read_json(path).steps) do
        if not STEPS[step.step] then
            return ('%s step %d: unknown step type "%s"'):format(file, index - 1, step.step)
        end
        local what = ("%s step %d (%s)"):format(file, index - 1, step.step)
        local result = core[step.step](core, step.args or {})
        local unlike = step.step == "detail" and is_product(result) and unlike_shape(result, shapes)
        if unlike then
            return what .. " returned " .. unlike
        end
        local actual = compared(step.step, step.expect, result)
        if not equal(step.expect, actual) then
            return differs(what, step.expect, actual)
        end
    end
end

--- Hands `open` a path no core can create a database at (its parent is a regular file),
-- comparing what it returns with the `expectOpen` of the case in `file`.
local function run_open(file, case, open)
    local parent = os.tmpname()
    local actual = open(parent .. "/products.db")
    os.remove(parent)
    if not equal(case.expectOpen, actual) then
        return differs(file .. " open", case.expectOpen, actual)
    end
end

--- Runs every `.json` case in `cases_dir` in name order: one with `open` through `open`, the others on a fresh
-- core from `new_core`, checking `detail` products against the `shapes.json` above the cases. A case named in
-- the file at `pending_path` may fail, but must not pass. Returns the failures one to a line, or nil.
function runner.run_all(cases_dir, pending_path, open, new_core)
    local shapes = read_json(cases_dir .. "/../shapes.json").detail
    local pending, files, failures = {}, {}, {}
    for name in io.lines(pending_path) do
        pending[name] = true
    end
    for file in lfs.dir(cases_dir) do
        files[#files + 1] = file:match("%.json$") and file
    end
    table.sort(files)
    for _, file in ipairs(files) do
        local path, name = cases_dir .. "/" .. file, file:match("^(.*)%.json$")
        local case = read_json(path)
        local failure
        if case.open then
            failure = run_open(file, case, open)
        else
            failure = runner.run_case(path, new_core(), shapes)
        end
        if pending[name] then
            failure = not failure and name .. " passes: delete it from contract-pending" or nil
        end
        failures[#failures + 1] = failure
    end
    return #failures > 0 and table.concat(failures, "\n") or nil
end

return runner
