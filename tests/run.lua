-- Runs one test file: lua5.1 tests/run.lua tests/chatcopy_test.lua (from the root of the repository).
-- A test file returns { ["what it checks"] = function(wow, expect) ... end }. The client is reset before every test.
package.path = "tests/lib/?.lua;" .. package.path

local realPrint = print
local wow = require("wow")

local function Show(value)
    return type(value) == "string" and string.format("%q", value) or tostring(value)
end

-- expect(actual, expected, what)
local function expect(actual, expected, what)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", what or "value", Show(expected), Show(actual)), 2)
    end
end

local path = arg[1]
local tests = dofile(path)
local names = {}
for name in pairs(tests) do
    names[#names + 1] = name
end
table.sort(names)

-- Globals a test leaves behind (saved variables above all) must not reach the next one
local initialGlobals = {}
for name in pairs(_G) do
    initialGlobals[name] = true
end

local failures = 0
for _, name in ipairs(names) do
    for global in pairs(_G) do
        if not initialGlobals[global] then
            _G[global] = nil
        end
    end
    wow.Reset()

    local success, message = xpcall(function() tests[name](wow, expect) end, debug.traceback)
    if not success then
        failures = failures + 1
        realPrint("FAILED  " .. name .. "\n" .. message)
    end
end

realPrint(string.format("%s: %d tests, %d failed", path, #names, failures))
os.exit(failures == 0 and 0 or 1)
