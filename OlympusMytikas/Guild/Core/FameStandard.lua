-- The guild standard of the Hall of Fame, pure: what an officer published as the Hall of Fame of the whole
-- guild (every page with its boxes, tiles and title cards), shared between Guildy users (Game/Sync.lua, SUM
-- field h and message FAME). It takes the place of what Guildy ships: what a member changed for themselves
-- still wins, per page and part (UI/TabFame.lua). The newest record wins; a removal is a record without
-- pages, so an older copy can't come back. A received record counts when the officer named in it (by) holds
-- an officer rank in the receiver's roster, whoever relays it.
--   guild.fameStandard = { ts = time published, by = officer, p = { [pageKey] = { l = layout, t = tiles, c = cards } } }
--   guild.fameSeen = ts of the newest standard the player adopted, dismissed or had nothing of their own against
local _, ns = ...

local FameStandard = {}
ns.FameStandard = FameStandard

FameStandard.FUTURE = 3600 -- seconds a received time may lie after the own clock
FameStandard.NAME_MAX = 64
FameStandard.ID_MAX = 24
FameStandard.MAX_BOXES = 30
-- the parts of a page and the setting each of them takes the place of
FameStandard.PARTS = { l = "fameLayout", t = "fameTiles", c = "fameCards" }

local function KnownPage(key)
  for _, page in ipairs(ns.Stats.PAGES) do
    if page.key == key then return true end
  end
  return false
end

local function Number(value)
  return type(value) == "number" and value == value and value > -1e10 and value < 1e10
end

local function ShortText(value)
  return type(value) == "string" and #value > 0 and #value <= FameStandard.ID_MAX
end

local function CleanLayout(layout)
  if type(layout) ~= "table" then return nil end
  local out = {}
  for i = 1, math.min(#layout, FameStandard.MAX_BOXES) do
    local it = layout[i]
    if type(it) == "table" and ShortText(it.k) and Number(it.x) and Number(it.y) and Number(it.w) and Number(it.h) then
      out[#out + 1] = { k = it.k, x = it.x, y = it.y, w = it.w, h = it.h, o = ns.Grid.Options(it.o) }
    end
  end
  return #out > 0 and out or nil
end

local function CleanList(list, max, allowNumbers)
  if type(list) ~= "table" then return nil end
  local out = {}
  for i = 1, math.min(#list, 60) do
    local id = list[i]
    if #out < max and (ShortText(id) or (allowNumbers and Number(id))) then out[#out + 1] = id end
  end
  return #out > 0 and out or nil
end

local function CleanPage(page)
  if type(page) ~= "table" then return nil end
  local out = { l = CleanLayout(page.l), t = CleanList(page.t, ns.Stats.MAX_TILES, true),
    c = CleanList(page.c, ns.Stats.MAX_CARDS, false) }
  if not (out.l or out.t or out.c) then return nil end
  return out
end

-- A clean copy of a record (from another player or the own settings), nil for what is none: unknown pages
-- and malformed parts are left out. Boxes, tiles and titles Guildy doesn't know stay; the board and
-- Stats.Headline / Stats.Titles drop them where they show, as they do with own settings.
function FameStandard.Validate(rec, now)
  if type(rec) ~= "table" or not Number(rec.ts) or rec.ts <= 0 then return nil end
  if now and rec.ts > now + FameStandard.FUTURE then return nil end
  if type(rec.by) ~= "string" or #rec.by == 0 or #rec.by > FameStandard.NAME_MAX then return nil end
  if rec.p ~= nil and type(rec.p) ~= "table" then return nil end
  local pages = {}
  for key, page in pairs(rec.p or {}) do
    if type(key) == "string" and KnownPage(key) then pages[key] = CleanPage(page) end
  end
  return { ts = rec.ts, by = rec.by, p = pages }
end

-- A record of the given pages ({ [pageKey] = { l, t, c } }); nil pages: the standard is removed
function FameStandard.Build(by, now, pages)
  return FameStandard.Validate({ ts = now, by = by, p = pages or {} }) or { ts = now, by = by, p = {} }
end

-- Whether a record names at least one page (a removal names none)
function FameStandard.Active(rec)
  return type(rec) == "table" and type(rec.p) == "table" and next(rec.p) ~= nil
end

-- Whether b takes the place of a: newer, at the same time the one of the larger name (every client ends
-- on the same record)
function FameStandard.Newer(a, b)
  if type(b) ~= "table" then return false end
  if type(a) ~= "table" then return true end
  if b.ts ~= a.ts then return b.ts > a.ts end
  return ns.Names.Key(b.by) > ns.Names.Key(a.by)
end

-- Takes a received record when it is valid, newer and published by an officer. True when taken.
function FameStandard.Apply(guild, rec, now, isOfficer)
  local clean = FameStandard.Validate(rec, now)
  if not clean or not isOfficer(clean.by) then return false end
  if not FameStandard.Newer(guild.fameStandard, clean) then return false end
  guild.fameStandard = clean
  return true
end

-- The time of the guild's record, 0 for none (the summary's h)
function FameStandard.Digest(guild)
  local rec = guild and guild.fameStandard
  return type(rec) == "table" and type(rec.ts) == "number" and rec.ts or 0
end

-- One part ("l", "t" or "c") of a page of the guild standard, nil where it sets none
function FameStandard.Part(guild, pageKey, part)
  local rec = guild and guild.fameStandard
  if not FameStandard.Active(rec) or not FameStandard.PARTS[part] then return nil end
  local page = rec.p[pageKey]
  return type(page) == "table" and page[part] or nil
end

local function Newest(guild)
  local rec = guild and guild.fameStandard
  if not FameStandard.Active(rec) then return nil end
  if (tonumber(guild.fameSeen) or 0) >= rec.ts then return nil end
  return rec
end

-- Whether the player has something of their own on a page the record covers
local function OwnAgainst(rec, settings)
  for key in pairs(rec.p) do
    for _, setting in pairs(FameStandard.PARTS) do
      local saved = settings[setting]
      if type(saved) == "table" and saved[key] ~= nil then return true end
    end
  end
  return false
end

-- Whether to ask the player to adopt the guild standard: there is a newer one than they answered, and
-- they changed something of their own on one of its pages
function FameStandard.Pending(guild, settings)
  local rec = Newest(guild)
  return rec ~= nil and OwnAgainst(rec, settings or {})
end

-- A newer standard the player has nothing of their own against simply shows: it counts as seen, so that
-- what they change afterwards isn't taken for something older than it
function FameStandard.Settle(guild, settings)
  local rec = Newest(guild)
  if rec and not OwnAgainst(rec, settings or {}) then guild.fameSeen = rec.ts end
end

-- Keeps the own Hall of Fame: the hint stays away until a newer standard comes
function FameStandard.Dismiss(guild)
  local rec = guild and guild.fameStandard
  if type(rec) == "table" and type(rec.ts) == "number" then guild.fameSeen = rec.ts end
end

-- Drops what the player changed on the pages of the guild standard, so these show the guild's
function FameStandard.Adopt(guild, settings)
  local rec = guild and guild.fameStandard
  if not FameStandard.Active(rec) then return end
  for key in pairs(rec.p) do
    for _, setting in pairs(FameStandard.PARTS) do
      local saved = settings[setting]
      if type(saved) == "table" then
        saved[key] = nil
        if next(saved) == nil then settings[setting] = nil end
      end
    end
  end
  FameStandard.Dismiss(guild)
end
