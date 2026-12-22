-- Require an assertion in the suite itself and a normal fall through to EOF.
-- A successful early return or os.exit(0) must not look like a passing test.
local path = arg[1]
local historical = arg[2] == "historical"
arg[0], arg[1], arg[2] = path, nil, nil
local file = assert(io.open(path))
local source = file:read("*a")
file:close()
local run = assert(loadstring(source .. "\nreturn 'QA EOF'\n", "@" .. path))
-- The 2.4.0 fixture loads isolated modules without Core/Runtime. Supply the
-- actual runtime from the checkout under test before it installs its stubs.
if historical and path == "tests/raid-readiness.lua" then
    local function loadModule(file)
        if file ~= "Mytikas/Guild/Core/Names.lua" then return loadfile(file) end
        local names = assert(loadfile(file))
        local runtime = assert(loadfile("Mytikas/Guild/Core/Runtime.lua"))
        return function(addon, ns)
            names(addon, ns)
            runtime(addon, ns)
        end
    end
    setfenv(run, setmetatable({ loadfile = loadModule }, { __index = _G, __newindex = _G }))
end
local check, sites, count = assert, {}, 0
rawset(_G, "assert", function(value, ...)
    local caller = debug.getinfo(2, "Sl")
    if caller and caller.source == "@" .. path then
        if not sites[caller.currentline] then
            sites[caller.currentline] = true
            count = count + 1
        end
        if not value then error("QA assertion: " .. tostring((...)), 2) end
    end
    return check(value, ...)
end)
check(run() == "QA EOF" and count > 0, "suite skipped or no assertions executed: " .. path)
print("QA complete " .. path .. " " .. count)
