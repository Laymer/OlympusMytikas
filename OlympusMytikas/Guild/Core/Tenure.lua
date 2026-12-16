-- Since when a member is in the guild, pure. The roster has no join date; the guild event log names
-- the joins of its last hundred or so events with an age (Game/Roster.lua reads it). So a join seen in
-- the log is remembered, and a member whose join has left the log gets the day Guildy first saw them:
-- "since at least". Guildy users share what they know (Game/Sync.lua), so one who is long in the guild
-- fills in the others.
--   guild.joined = { [nameKey] = { d = day, x = true | nil } }
--   d = day number (time / 86400, floored), x = from the event log (else: first seen)
-- A member whose join the log never named (the guild master, who founded the guild, and those who signed
-- its charter) gets the oldest line of the log that names them, if that is older than the day Guildy
-- first saw them. And the player can set a date by hand: only this computer keeps it, it counts before
-- everything else and is never shared.
--   guild.joinedByHand = { [nameKey] = day }
local _, ns = ...

local Tenure = {}
ns.Tenure = Tenure

-- Two log dates further apart than this are two joins (the member left and came back): the later one
-- counts. Closer ones are the same join read at different times, and the earlier one is kept, so two
-- clients end on the same day.
Tenure.REJOIN_DAYS = 2
Tenure.WIRE_MEMBERS = 150 -- members a message carries
local WIRE_MAX = 2000     -- entries of a message that are looked at
local NAME_MAX = 64

local floor = math.floor

function Tenure.Day(ts)
  return floor(ts / 86400)
end

local function IsDay(day, today)
  return type(day) == "number" and day == day and day == floor(day) and day > 0 and day <= today + 1
end

-- The join dates of a guild (created on first use)
function Tenure.Book(guild)
  if type(guild.joined) ~= "table" then guild.joined = {} end
  return guild.joined
end

-- Notes a date for a member: exact = from the event log. Returns whether the entry changed.
function Tenure.Note(joined, key, day, exact, today)
  if type(key) ~= "string" or not IsDay(day, today) then return false end
  exact = exact and true or nil
  local have = joined[key]
  if type(have) ~= "table" or not IsDay(have.d, today) then
    joined[key] = { d = day, x = exact }
    return true
  end
  local take
  if exact and not have.x then
    take = true
  elseif have.x and not exact then
    take = false
  elseif exact and day - have.d > Tenure.REJOIN_DAYS then
    take = true
  elseif exact and have.d - day > Tenure.REJOIN_DAYS then
    take = false
  else
    take = day < have.d
  end
  if take then joined[key] = { d = day, x = exact } end
  return take
end

-- Forgets members no longer in the guild. keep = { [nameKey] = true }. Returns how many were removed.
function Tenure.Prune(joined, keep)
  local removed = 0
  for key in pairs(joined) do
    if not keep[key] then
      joined[key] = nil
      removed = removed + 1
    end
  end
  return removed
end

-- What a client knows, in three numbers: entries, exact ones, the sum of their days
function Tenure.Digest(joined)
  local digest = { n = 0, x = 0, s = 0 }
  if type(joined) ~= "table" then return digest end
  for _, entry in pairs(joined) do
    if type(entry) == "table" and type(entry.d) == "number" then
      digest.n = digest.n + 1
      digest.s = digest.s + entry.d
      if entry.x then digest.x = digest.x + 1 end
    end
  end
  return digest
end

function Tenure.Differs(mine, theirs)
  if type(theirs) ~= "table" then return true end
  return mine.n ~= theirs.n or mine.x ~= theirs.x or mine.s ~= theirs.s
end

-- The dates as messages: lists of { name, day, 1 (from the log) | 0 }, WIRE_MEMBERS each.
-- names = { [nameKey] = name } (a member it does not name goes by key)
function Tenure.Wire(joined, names)
  local keys = {}
  for key, entry in pairs(joined) do
    if type(entry) == "table" and type(entry.d) == "number" then keys[#keys + 1] = key end
  end
  table.sort(keys)
  local messages = {}
  for i, key in ipairs(keys) do
    local at = floor((i - 1) / Tenure.WIRE_MEMBERS) + 1
    messages[at] = messages[at] or {}
    local entry = joined[key]
    messages[at][#messages[at] + 1] = { names[key] or key, entry.d, entry.x and 1 or 0 }
  end
  return messages
end

-- Takes in a received list. isMember(name) says whether that name is in the guild. Returns whether
-- anything changed.
function Tenure.Apply(joined, list, today, isMember)
  if type(list) ~= "table" then return false end
  local changed = false
  for i = 1, math.min(#list, WIRE_MAX) do
    local item = list[i]
    if type(item) == "table" and type(item[1]) == "string" and #item[1] <= NAME_MAX and isMember(item[1]) then
      if Tenure.Note(joined, ns.Names.Key(item[1]), item[2], item[3] == 1, today) then changed = true end
    end
  end
  return changed
end

-- A number of days as a span: "d" up to 30 days, "mo" (30 days each) up to two years, then "y"
function Tenure.Span(days)
  days = math.max(0, floor(days))
  if days < 31 then return "d", days end
  if days < 730 then return "mo", floor(days / 30) end
  return "y", floor(days / 365)
end

-- The dates set by hand of a guild ({} when there are none; created on the first one)
function Tenure.ByHand(guild)
  local byHand = type(guild) == "table" and guild.joinedByHand
  return type(byHand) == "table" and byHand or {}
end

-- Sets (day) or takes back (nil) the date set by hand. Returns true when it changed.
function Tenure.SetByHand(guild, key, day, today)
  if type(guild) ~= "table" or type(key) ~= "string" or key == "" then return false end
  if day ~= nil and not IsDay(day, today) then return false end
  if type(guild.joinedByHand) ~= "table" then
    if day == nil then return false end
    guild.joinedByHand = {}
  end
  if guild.joinedByHand[key] == day then return false end
  guild.joinedByHand[key] = day
  return true
end

-- The day number of a calendar date (days since 1970-01-01), no clock or time zone involved
function Tenure.DayOf(year, month, day)
  local y = month <= 2 and year - 1 or year
  local era = floor(y / 400)
  local yoe = y - era * 400
  local mp = (month + 9) % 12
  local doy = floor((153 * mp + 2) / 5) + day - 1
  local doe = yoe * 365 + floor(yoe / 4) - floor(yoe / 100) + doy
  return era * 146097 + doe - 719468
end

local DAYS_IN = { 31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

-- A date the player typed, as a day number (nil when it is none). 2025-03-14 always; else in the order
-- of the date style (Core/Runtime.lua: "dot" and "slash" day first, "us" month first), with . / or -
-- between. Days after today are no join date.
function Tenure.ParseDate(text, style, today)
  if type(text) ~= "string" then return nil end
  text = text:match("^%s*(.-)%s*$")
  local y, m, d = text:match("^(%d%d%d%d)%-(%d%d?)%-(%d%d?)$")
  if not y then
    local a, b, c = text:match("^(%d%d?)[%./%-](%d%d?)[%./%-](%d%d%d%d)$")
    if not a then return nil end
    if style == "us" then m, d = a, b else d, m = a, b end
    y = c
  end
  y, m, d = tonumber(y), tonumber(m), tonumber(d)
  if m < 1 or m > 12 or d < 1 or d > DAYS_IN[m] then return nil end
  if m == 2 and d == 29 and not (y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)) then return nil end
  if y < 2004 then return nil end -- before the game
  local day = Tenure.DayOf(y, m, d)
  if today and day > today then return nil end
  return day
end
