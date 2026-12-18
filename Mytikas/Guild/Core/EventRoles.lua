-- The role a member chose for a guild event, pure: the calendar has no field for it, so Guildy users share
-- it between them (Game/Sync.lua, message EROL and the summary's e). Without a choice the Events tab takes
-- the role from the talents (Core/Events.lua RoleOf); "auto" is a choice too: it takes an older one back.
--   guild.eventRoles = { [eventKey] = { [nameKey] = { r = "tank" | "heal" | "dps" | "auto", ts = time, by = name, n = name } } }
-- n is the member, by who set it: the member themselves or someone who may edit the event (Game/Events.lua
-- decides that). Per event and member the newest wins; at the same time the one of the larger setter name.
local _, ns = ...

local EventRoles = {}
ns.EventRoles = EventRoles

EventRoles.CHOICES = { "auto", "tank", "heal", "dps" }
EventRoles.FUTURE = 3600   -- seconds a received time may lie after the own clock
EventRoles.NAME_MAX = 64
EventRoles.KEY_MAX = 140   -- title (31 letters, up to 4 bytes each) @ stamp
EventRoles.KEEP = 2 * 1440 -- minutes after its start an event's choices are kept
EventRoles.AHEAD = 90 * 1440 -- minutes before its start choices for an event are taken (the calendar plans ahead)
EventRoles.MAX_EVENTS = 60
EventRoles.MAX_WIRE = 40   -- choices in one message

local VALID = { auto = true, tank = true, heal = true, dps = true }

local function Name(value)
  return type(value) == "string" and #value > 0 and #value <= EventRoles.NAME_MAX
end

-- The start of an event from its key (Core/Events.lua Key: title@stamp), nil when it has none
function EventRoles.StampOf(eventKey)
  return tonumber(type(eventKey) == "string" and eventKey:match("@(%-?%d+)$") or nil)
end

-- A clean copy of one choice ({ k = eventKey, n, r, ts, by }), nil for what is none. nowStamp (calendar
-- minutes, optional): the event must not be long over nor far ahead.
function EventRoles.Validate(entry, now, nowStamp)
  if type(entry) ~= "table" then return nil end
  local key = entry.k
  if type(key) ~= "string" or #key > EventRoles.KEY_MAX then return nil end
  local stamp = EventRoles.StampOf(key)
  if not stamp then return nil end
  if nowStamp and (stamp < nowStamp - EventRoles.KEEP or stamp > nowStamp + EventRoles.AHEAD) then return nil end
  if not (VALID[entry.r] and Name(entry.n) and Name(entry.by)) then return nil end
  if type(entry.ts) ~= "number" or entry.ts ~= entry.ts or entry.ts <= 0 then return nil end
  if now and entry.ts > now + EventRoles.FUTURE then return nil end
  return { k = key, n = entry.n, r = entry.r, ts = entry.ts, by = entry.by }
end

local function Newer(a, b)
  if type(a) ~= "table" then return true end
  if b.ts ~= a.ts then return b.ts > a.ts end
  return ns.Names.Key(b.by) > ns.Names.Key(a.by)
end

-- Takes one choice when it is valid, newer than the one known and allowed (allowed(by, member, eventKey):
-- the member themselves or someone who may edit the event; nowStamp as in Validate). True when taken.
function EventRoles.Apply(guild, entry, now, allowed, nowStamp)
  local clean = EventRoles.Validate(entry, now, nowStamp)
  if not clean then return false end
  if not ns.Names.Same(clean.by, clean.n) and not allowed(clean.by, clean.n, clean.k) then return false end
  if type(guild.eventRoles) ~= "table" then guild.eventRoles = {} end
  local book = guild.eventRoles
  local event = book[clean.k]
  if type(event) ~= "table" then
    local count = 0
    for _ in pairs(book) do count = count + 1 end
    if count >= EventRoles.MAX_EVENTS then return false end
    event = {}
    book[clean.k] = event
  end
  local memberKey = ns.Names.Key(clean.n)
  if not Newer(event[memberKey], clean) then return false end
  event[memberKey] = { r = clean.r, ts = clean.ts, by = clean.by, n = clean.n }
  return true
end

-- The role chosen for a member ("tank" | "heal" | "dps"), nil where none is (or "auto" took it back)
function EventRoles.Get(guild, eventKey, name)
  local book = guild and guild.eventRoles
  local event = type(book) == "table" and book[eventKey]
  local rec = type(event) == "table" and event[ns.Names.Key(name)]
  if type(rec) ~= "table" or rec.r == "auto" then return nil end
  return rec.r
end

-- The record behind it (who set it), nil where none is
function EventRoles.Record(guild, eventKey, name)
  local book = guild and guild.eventRoles
  local event = type(book) == "table" and book[eventKey]
  local rec = type(event) == "table" and event[ns.Names.Key(name)]
  return type(rec) == "table" and rec or nil
end

-- Drops the choices of events that started more than KEEP minutes before nowStamp (calendar minutes)
function EventRoles.Prune(guild, nowStamp)
  local book = guild and guild.eventRoles
  if type(book) ~= "table" then return end
  for key in pairs(book) do
    local stamp = EventRoles.StampOf(key)
    if not stamp or stamp < nowStamp - EventRoles.KEEP then book[key] = nil end
  end
end

-- Every choice known, as lists for messages (at most MAX_WIRE each), newest events first
function EventRoles.Wire(guild)
  local all = {}
  for key, event in pairs(type(guild and guild.eventRoles) == "table" and guild.eventRoles or {}) do
    for _, rec in pairs(type(event) == "table" and event or {}) do
      if type(rec) == "table" then all[#all + 1] = { k = key, n = rec.n, r = rec.r, ts = rec.ts, by = rec.by } end
    end
  end
  table.sort(all, function(a, b)
    if a.ts ~= b.ts then return a.ts > b.ts end
    return a.k .. a.n < b.k .. b.n
  end)
  local lists = {}
  for i, entry in ipairs(all) do
    local at = math.floor((i - 1) / EventRoles.MAX_WIRE) + 1
    lists[at] = lists[at] or {}
    lists[at][#lists[at] + 1] = entry
  end
  return lists
end

-- What the summary names (e): how many choices, the newest time and the sum of the times
function EventRoles.Digest(guild)
  local n, m, s = 0, 0, 0
  for _, event in pairs(type(guild and guild.eventRoles) == "table" and guild.eventRoles or {}) do
    for _, rec in pairs(type(event) == "table" and event or {}) do
      if type(rec) == "table" and type(rec.ts) == "number" then
        n, s = n + 1, (s + rec.ts) % 2147483647
        if rec.ts > m then m = rec.ts end
      end
    end
  end
  return { n = n, m = m, s = s }
end

-- Whether this client knows something the other's digest lacks: newer choices, or as new but more of them
function EventRoles.Ahead(mine, theirs)
  if type(theirs) ~= "table" or type(theirs.m) ~= "number" or type(theirs.n) ~= "number" then return false end
  if mine.m ~= theirs.m then return mine.m > theirs.m end
  return mine.n > theirs.n or (mine.n == theirs.n and mine.s ~= theirs.s)
end
