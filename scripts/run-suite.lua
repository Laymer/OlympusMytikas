-- Require an assertion in the suite itself and a normal fall through to EOF.
-- A successful early return or os.exit(0) must not look like a passing test.
local path = arg[1]
arg[0], arg[1] = path, nil
local file = assert(io.open(path))
local source = file:read("*a")
file:close()
local run = assert(loadstring(source .. "\nreturn 'QA EOF'\n", "@" .. path))
local check, count = assert, 0
rawset(_G, "assert", function(value, ...)
    local caller = debug.getinfo(2, "S")
    if caller and caller.source == "@" .. path then
        count = count + 1
        if not value then error("QA assertion: " .. tostring((...)), 2) end
    end
    return check(value, ...)
end)
check(run() == "QA EOF" and count > 0, "suite skipped or no assertions executed: " .. path)
print("QA complete " .. path)
