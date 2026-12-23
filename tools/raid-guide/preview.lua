-- Lua 5.1 bridge. Called with inner width, inner height, language, optional
-- generated data path, page slug and optional per-glyph advances on stdin.
local w, h, locale, path, slug, mode = ...
local ns = {}
local function loadModule(filename)
  assert(loadfile(filename))("Mytikas", ns)
end
loadModule("Mytikas/Guild/Libs/json/json.lua")
loadModule("Mytikas/Guild/Locales/" .. (locale or "enUS") .. ".lua")
loadModule(path and path ~= "" and path or "Mytikas/Guild/Core/RaidGuideData.lua")
loadModule("Mytikas/Guild/Core/RaidGuide.lua")
local metrics
if mode == "metrics" then
  local tables = ns.json.decode(io.read("*a"))
  metrics = function(text, size, bold)
    local offset = tables[3] and text:find("[\208-\211\234-\237]") and 2 or 0
    local widths, sum = tables[offset + (bold and 2 or 1)], 0
    for glyph in text:gmatch("[^\128-\191][\128-\191]*") do
      sum = sum + (widths[glyph] or (#glyph == 2 and 0.74 or 1))
    end
    return sum * size
  end
end
local pages = {}
for _, state in ipairs(ns.RaidGuide.Pages()) do
  if not slug or slug == "" or slug == (state.boss or state.raid) then
    local commands = ns.RaidGuide.Draw(state, tonumber(w), tonumber(h), ns.LocaleTables[locale or "enUS"], metrics)
    pages[#pages+1] = { state = state, commands = commands }
  end
end
print(ns.json.encode(pages))
