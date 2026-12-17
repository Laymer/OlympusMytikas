-- Searching and filtering: recipes across members, and the member list (filters, text search, sort).
-- Pure functions; text matching is plain (no Lua patterns) and case-insensitive.
local _, ns = ...

local Search = {}
ns.Search = Search

Search.MAX_RESULTS = 200

-- Query text: trimmed, lowercased, item/spell links reduced to their name ("|h[Name]|h" -> "Name")
function Search.Normalize(query)
  if type(query) ~= "string" then return "" end
  query = query:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local linked = query:match("|h%[(.-)%]|h")
  if linked then query = linked end
  return ns.Names.Lower(ns.Names.Trim(query))
end

-- Turns a client format string ("%s has joined the guild.") into an anchored Lua pattern
function Search.FormatToPattern(fmt)
  local pattern = fmt:gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2")
  pattern = pattern:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
  pattern = pattern:gsub("\1", "(.+)"):gsub("\2", "(%%d+)")
  return "^" .. pattern .. "$"
end

local function Contains(text, q)
  return type(text) == "string" and ns.Names.Lower(text):find(q, 1, true) ~= nil
end

-- entries: { {memberName, skillLine, spellID, recipeName, online} } -> matching entries, best first
function Search.Recipes(entries, query)
  local q = Search.Normalize(query)
  local results = {}
  if q == "" then return results end
  for _, e in ipairs(entries) do
    local name = ns.Names.Lower(e.recipeName or "")
    local at = name:find(q, 1, true)
    if at then results[#results + 1] = { entry = e, prefix = at == 1, name = name } end
  end
  table.sort(results, function(a, b)
    if a.prefix ~= b.prefix then return a.prefix end
    if a.name ~= b.name then return a.name < b.name end
    if (a.entry.online and true or false) ~= (b.entry.online and true or false) then return a.entry.online == true end
    return ns.Names.Lower(a.entry.memberName or "") < ns.Names.Lower(b.entry.memberName or "")
  end)
  local out = {}
  for i = 1, math.min(#results, Search.MAX_RESULTS) do out[i] = results[i].entry end
  return out
end

-- Search.Recipes results -> one group per recipe, in the order of their first entry:
-- { spellID, recipeName, skillLine, entries = {...} (as given: online first), online = count }
function Search.GroupRecipes(results)
  local groups, bySpell = {}, {}
  for _, e in ipairs(results) do
    local group = bySpell[e.spellID]
    if not group then
      group = { spellID = e.spellID, recipeName = e.recipeName, skillLine = e.skillLine, entries = {}, online = 0 }
      bySpell[e.spellID] = group
      groups[#groups + 1] = group
    end
    group.entries[#group.entries + 1] = e
    if e.online then group.online = group.online + 1 end
  end
  return groups
end

-- members: Roster.Members() entries. filter = {classFile, rankIndex, bracket, skillLine, onlineOnly, hideOffline,
-- activeDays, notRank = {[rankIndex] = true}, notClass = {[classFile] = true}, onlineVia = {[key] = twink}: an
-- offline main counted as online because one of its twinks is}; profsOf(member) -> set or nil
function Search.Members(members, filter, query, profsOf)
  filter = filter or {}
  local q = Search.Normalize(query)
  local out = {}
  for _, m in ipairs(members) do
    local keep = true
    local online = m.online or (filter.onlineVia and filter.onlineVia[m.key] ~= nil)
    if (filter.onlineOnly or filter.hideOffline) and not online then keep = false end
    if keep and filter.classFile and m.classFile ~= filter.classFile then keep = false end
    if keep and filter.rankIndex and m.rankIndex ~= filter.rankIndex then keep = false end
    -- hidden ranks and classes (right-click in the members tab's menus): everyone else stays
    if keep and filter.notRank and filter.notRank[m.rankIndex] then keep = false end
    if keep and filter.notClass and filter.notClass[m.classFile] then keep = false end
    if keep and filter.bracket and ns.Census.Bracket(m.level) ~= filter.bracket then keep = false end
    if keep and filter.level and tonumber(m.level) ~= filter.level then keep = false end
    if keep and filter.activeDays and not ns.Census.IsActive(m, filter.activeDays) then keep = false end
    if keep and filter.activity and ns.Census.ActivityBucket(m) ~= filter.activity then keep = false end
    -- from the endgame view of the overview; the members tab sets m.scoreBucket, m.ilvl and m.raidKill
    if keep and filter.scoreBucket and m.scoreBucket ~= filter.scoreBucket then keep = false end
    if keep and filter.ilvl and not (m.ilvl and math.floor(m.ilvl / 10) == filter.ilvl) then keep = false end
    if keep and filter.raidKill and not m.raidKill then keep = false end
    if keep and filter.skillLine then
      local profs = profsOf and profsOf(m)
      if not (profs and profs[filter.skillLine]) then keep = false end
    end
    if keep and q ~= "" then
      keep = Contains(m.name, q) or Contains(m.zone, q) or Contains(m.note, q) or Contains(m.rank, q)
        or Contains(m.officerNote, q) or Contains(m.myNote, q)
    end
    if keep then out[#out + 1] = m end
  end
  return out
end

local function LastOnlineValue(m)
  if m.online then return -1 end
  return type(m.daysOffline) == "number" and m.daysOffline or math.huge
end

-- The first valid date anywhere in a guild note ("12/15 - Eng/Min", "LW/Herb 12/12", optionally
-- with a year) as one sortable number, or nil when the note carries no date. Range-validated,
-- so skill counts like "(200/254)" or "(3/300)" never read as dates.
local function NoteDateKey(note)
  if type(note) ~= "string" then return nil end
  local function valid(mo, dy)
    mo, dy = tonumber(mo), tonumber(dy)
    return mo and dy and mo >= 1 and mo <= 12 and dy >= 1 and dy <= 31, mo, dy
  end
  -- search the whole note for the first valid date; a pair wrapped in parentheses is a
  -- skill count ("(200/254)", "(1/1)"), never a date, so those are skipped outright
  local function isSkillPair(at, after)
    return note:sub(at - 1, at - 1) == "(" and note:sub(after, after) == ")"
  end
  local init = 1
  while true do
    local at, after, mo, dy, yr = note:find("(%d+)%s*/%s*(%d+)%s*/%s*(%d+)", init)
    if not at then break end
    local ok, m, d = valid(mo, dy)
    if ok and not isSkillPair(at, after + 1) then
      yr = tonumber(yr)
      if yr and yr < 100 then yr = yr + 2000 end
      return (yr or 0) * 10000 + m * 100 + d
    end
    init = after + 1
  end
  init = 1
  while true do
    local at, after, mo, dy = note:find("(%d+)%s*/%s*(%d+)", init)
    if not at then break end
    local ok, m, d = valid(mo, dy)
    if ok and not isSkillPair(at, after + 1) then return m * 100 + d end
    init = after + 1
  end
  return nil
end

-- The leading note date as display text ("12/15", with the year when the note carries one)
function Search.NoteDateText(note)
  local k = NoteDateKey(note)
  if not k then return "" end
  local yr = math.floor(k / 10000)
  local mo = math.floor(k / 100) % 100
  local dy = k % 100
  if yr > 0 then return string.format("%d/%d/%04d", mo, dy, yr) end
  return string.format("%d/%d", mo, dy)
end

local GETTERS = {
  level = function(m) return tonumber(m.level) or 0 end,
  name = function(m) return ns.Names.Lower(m.name or "") end,
  zone = function(m) return ns.Names.Lower(m.zone or "") end,
  rank = function(m) return tonumber(m.rankIndex) or 99 end,
  class = function(m) return m.classFile or "" end,
  lastOnline = LastOnlineValue,
  -- Guildy users first (set by the members tab: version, "" for an old Guildy), then by version text
  guildy = function(m) return m.guildy and ("1" .. m.guildy) or "0" end,
  -- set by the members tab: the average item level
  ilvl = function(m) return m.ilvl or 0 end,
  -- set by the members tab: the activity score of the member's player, none below every score
  score = function(m) return m.score or -1 end,
  -- the day the member joined (Core/Tenure.lua), members without one after everyone
  joined = function(m) return m.joinedDay or math.huge end,
  -- Olympus Guild: the date a note starts with ("12/15 - ...") for the Date joined column;
  -- undated notes keep last in both directions (see SortMembers)
  noteDate = function(m) return NoteDateKey(m.note) or math.huge end,
}

-- Browsing the character pages (UI/CharacterPage.lua): order is the member keys as the members list
-- shows them, online(key) whether that member is online now. Returns the previous and next online
-- member around key, its place among the online ones and how many are online - or nil when the member
-- is offline or not in order (then the page offers no browsing). Wraps around at both ends; with only
-- this one member online, previous and next are nil.
function Search.Neighbours(order, key, online)
  if not online(key) then return nil end
  local keys, at = {}, nil
  for _, k in ipairs(order) do
    if online(k) then
      keys[#keys + 1] = k
      if k == key then at = #keys end
    end
  end
  if not at then return nil end
  local n = #keys
  if n == 1 then return nil, nil, 1, 1 end
  return keys[(at - 2) % n + 1], keys[at % n + 1], at, n
end

-- True when the members list can sort by field (a saved choice of an older or newer Guildy may not be)
function Search.CanSort(field)
  return type(field) == "string" and GETTERS[field] ~= nil
end

-- Sorts in place by field; desc reverses. Ties by name. Default directions: level high first.
function Search.SortMembers(list, field, desc)
  local get = GETTERS[field] or GETTERS.name
  -- the sort values once per member, not once per comparison: lowering a name is slow
  local value, name = {}, {}
  for _, m in ipairs(list) do
    value[m] = get(m)
    name[m] = ns.Names.Lower(m.name or "")
  end
  if field == "noteDate" then
    -- Olympus Guild: dated notes first in the chosen direction, undated ones last either way
    table.sort(list, function(a, b)
      local x, y = value[a], value[b]
      local xd, yd = x < math.huge, y < math.huge
      if xd ~= yd then return xd end
      if xd and x ~= y then
        if desc then return x > y end
        return x < y
      end
      return name[a] < name[b]
    end)
    return list
  end
  table.sort(list, function(a, b)
    local x, y = value[a], value[b]
    if x ~= y then
      if desc then return x > y end
      return x < y
    end
    return name[a] < name[b]
  end)
  return list
end
