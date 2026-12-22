-- Load each translation directly. Locale.Apply would hide missing entries.
local codes = { "enUS", "deDE", "frFR", "esES", "ruRU", "ukUA", "ptBR", "koKR" }
local tables = {}
for _, code in ipairs(codes) do
    local ns = {}
    assert(loadfile("Mytikas/Guild/Locales/" .. code .. ".lua"))("Mytikas", ns)
    tables[code] = assert(ns.LocaleTables[code], "missing locale " .. code)
end

local function signature(value)
    local formats = {}
    local at = 1
    while true do
        local pos = value:find("%", at, true)
        if not pos then break end
        local spec = value:match("^%%[-+ #0%d%.]*[%%a-zA-Z]", pos) or "%"
        formats[#formats + 1] = spec
        at = pos + #spec
    end
    return table.concat(formats, ",")
end

for _, code in ipairs(codes) do
    local t = tables[code]
    for key, english in pairs(tables.enUS) do
        local value = rawget(t, key)
        assert(type(value) == "string" and value:find("%S"), code .. " missing " .. key)
        assert(signature(value) == signature(english), code .. " format mismatch " .. key)
    end
    for key in pairs(t) do
        assert(tables.enUS[key], code .. " unexpected " .. key)
    end
end

-- TabMembers used to write the first resolved values back onto the proxy.
local _, ns = assert(loadfile("tests/addon-load.lua"))("fixture")
assert(table.concat(ns.Locale.Languages(), ",") == table.concat(codes, ","))
for _, code in ipairs(codes) do
    ns.Locale.Apply(code)
    for _, key in ipairs({ "COL_MYTIKAS", "COL_MYTIKAS_HINT", "COL_NOTEDATE", "COL_NOTEDATE_HINT" }) do
        assert(tables[code][key] and ns.L[key] == tables[code][key], code .. " stale " .. key)
    end
end
print("Locale tables and member columns passed for all eight languages")
