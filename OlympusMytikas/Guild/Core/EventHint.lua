-- The guild's sign-up hint, pure: the sentence Guildy ends its event lines in guild chat with (new event,
-- reminder, 30 minutes before; Game/Events.lua), set by an officer for the whole guild. Guildy's own is
-- "Sign up in the calendar."; a guild that takes sign-ups elsewhere names that place ("Sign up in Discord.")
-- or leaves the sentence out (CurseForge, 2026-12-14). Whoever posts a line uses the guild's hint, so it
-- has to be the same everywhere: shared like the Hall of Fame's guild standard (Game/Sync.lua, SUM field a
-- and message EVH). The newest record wins; a record without t brings Guildy's own sentence back, so an
-- older copy can't come back either. A received record counts when the officer named in it (by) holds an
-- officer rank in the receiver's roster, whoever relays it.
--   guild.eventHint = { ts = time set, by = officer, t = the sentence ("" = none; nil = Guildy's own) }
local _, ns = ...

local EventHint = {}
ns.EventHint = EventHint

EventHint.FUTURE = 3600 -- seconds a received time may lie after the own clock
EventHint.NAME_MAX = 64
EventHint.MAX = 80      -- letters of a hint (guild chat takes 255 for the whole line)

-- The hint as typed, cleaned: one line, no chat codes ("|" would start one), no outer spaces, at most MAX
-- letters (counted in bytes, a cut never splits a letter); nil for what is no text
function EventHint.Clean(text)
  if type(text) ~= "string" then return nil end
  text = text:gsub("[%c|]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$")
  if #text > EventHint.MAX then
    text = text:sub(1, EventHint.MAX)
    -- (a UTF-8 letter cut in two: its leading bytes go)
    text = text:gsub("[\192-\255][\128-\191]*$", "")
  end
  return text
end

-- A clean copy of a record (from another player or the own input), nil when it cannot be trusted
function EventHint.Validate(rec, now)
  if type(rec) ~= "table" or type(rec.ts) ~= "number" or rec.ts ~= rec.ts or rec.ts <= 0 then return nil end
  if now and rec.ts > now + EventHint.FUTURE then return nil end
  if type(rec.by) ~= "string" or #rec.by == 0 or #rec.by > EventHint.NAME_MAX then return nil end
  if rec.t ~= nil and (type(rec.t) ~= "string" or #rec.t > EventHint.MAX * 2) then return nil end
  return { ts = rec.ts, by = rec.by, t = rec.t ~= nil and EventHint.Clean(rec.t) or nil }
end

-- A record for what an officer typed: nil text brings Guildy's own sentence back, "" leaves it out
function EventHint.Build(by, now, text)
  return { ts = now, by = by, t = text ~= nil and EventHint.Clean(text) or nil }
end

-- Whether b takes the place of a: newer, at the same time the one of the larger name (every client ends
-- on the same record)
function EventHint.Newer(a, b)
  if type(b) ~= "table" then return false end
  if type(a) ~= "table" then return true end
  if b.ts ~= a.ts then return b.ts > a.ts end
  return ns.Names.Key(b.by) > ns.Names.Key(a.by)
end

-- Takes a received record when it is valid, newer and set by an officer. True when taken.
function EventHint.Apply(guild, rec, now, isOfficer)
  local clean = EventHint.Validate(rec, now)
  if not clean or not isOfficer(clean.by) then return false end
  if not EventHint.Newer(guild.eventHint, clean) then return false end
  guild.eventHint = clean
  return true
end

-- The time of the guild's record, 0 for none (the summary's a)
function EventHint.Digest(guild)
  local rec = guild and guild.eventHint
  return type(rec) == "table" and type(rec.ts) == "number" and rec.ts or 0
end

-- The guild's sentence: a text ("" = none), or nil where Guildy's own counts
function EventHint.Text(guild)
  local rec = guild and guild.eventHint
  if type(rec) ~= "table" or type(rec.t) ~= "string" then return nil end
  return rec.t
end

-- An event line with the hint after it: line already formatted, own = Guildy's sentence in the player's
-- language
function EventHint.Line(line, guild, own)
  local hint = EventHint.Text(guild)
  if hint == nil then hint = own end
  if type(hint) ~= "string" or hint == "" then return line end
  return line .. " " .. hint
end
