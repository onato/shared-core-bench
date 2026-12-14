--- Runs contract cases against a core, by the rules in contract/README.md → Runners.
-- A core is a table with one method per contract step, each taking the step's `args` and returning its result.
local json = require("dkjson")

local runner = {}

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

return runner
