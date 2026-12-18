-- Gear of guild members item by item, pure: the record, its wire form, merge, the ready mark, the
-- enchant line of a tooltip and the layout of the gear list. The game side is Game/Gear.lua.
--   guild.gear[nameKey] = { ts = when read, src = "self"|"seen"|"relay"|"api", race = raceID|nil,
--     sex = 2|3|nil, items = { [slot] = { id, e, s, u, l, q, st } } }
--   slot 1..19 (shirt 4 and tabard 19 only for the model), e = enchantID or 0, s = suffixID or 0,
--   u = the link's unique ID, only with a suffix (a negative Classic random suffix carries its factor
--   there: without it the game gives the item without its suffix stats), l = item level, q = quality 0..5,
--   st = the item's stats { [ITEM_MOD_*_SHORT] = n } where the source listed them (bnet-sync), else nil,
--   b = the link's bonus IDs { n, ... } where it has any, else nil: WoW Forever runs the modern engine and
--   puts a random suffix ("des Tigers") there, not in s; without them the game gives the base item
-- On the wire u, st and b travel beside the item list (u, t, b), so the list keeps its six fields and older
-- Guildy versions, which drop slots with more, read it as before and ignore u, t and b.
--   GuildyDB.enchantText = { locale, names = { [enchantID] = text } } (per account, reset on a new locale)
-- An incomplete read (a slot with an item ID but no link) is never stored.
local _, ns = ...

local Gear = {}
ns.Gear = Gear

Gear.SLOTS = {}
for slot = 1, 19 do Gear.SLOTS[slot] = slot end
Gear.LIST_SLOTS = ns.Stats.GEAR_SLOTS -- the 17 slots of the list (no shirt, no tabard)
Gear.MAX_AGE = 60 * 86400
-- slots flagged "no enchantment" when empty of one; the off hand only for a weapon or a shield
Gear.ENCHANTABLE = { [15] = true, [5] = true, [9] = true, [10] = true, [8] = true, [16] = true, [17] = "weapon" }
Gear.OFFHAND_WEAPON = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true }
Gear.MIN_READY = 5
Gear.SOURCES = { self = true, seen = true, relay = true, api = true }

local function IsInt(n)
  return type(n) == "number" and n == n and n == math.floor(n) and n > -2 ^ 31 and n < 2 ^ 31
end
local function IsId(n) return IsInt(n) and n > 0 end

Gear.MAX_BONUS = 16   -- bonus IDs kept per item
Gear.BONUS_FIELD = 13 -- the field of a link that counts the bonus IDs (they follow it)

-- The bonus IDs of a link's fields, nil for none or a count the fields do not hold
local function Bonuses(fields)
  local n = fields[Gear.BONUS_FIELD]
  if not (IsInt(n) and n > 0 and n <= Gear.MAX_BONUS) then return nil end
  local list = {}
  for k = 1, n do
    local b = fields[Gear.BONUS_FIELD + k]
    if not IsId(b) then return nil end
    list[k] = b
  end
  return list
end

-- id, enchant, suffix, unique ID, bonus IDs (nil for none) of an item link or item string; nil when it is none
function Gear.ParseLink(link)
  if type(link) ~= "string" then return nil end
  local body = link:match("item:([%-%d:]+)")
  if not body then return nil end
  local fields, i = {}, 0
  for field in (body .. ":"):gmatch("([^:]*):") do
    i = i + 1
    fields[i] = tonumber(field) or 0
  end
  local id = fields[1]
  if not IsId(id) then return nil end
  local u = fields[8] or 0
  return id, fields[2] or 0, fields[7] or 0, IsInt(u) and u or 0, Bonuses(fields)
end

-- The item string of a stored item, with its suffix, the suffix's unique ID and its bonus IDs: the stats,
-- name and tooltip the game gives for it are the item's own, suffix included
function Gear.ItemString(item)
  local u, b = item.u, item.b
  if type(b) == "table" and #b > 0 then
    return ("item:%d:%d:0:0:0:0:%d:%d:0:0:0:0:%d:%s"):format(item.id, item.e or 0, item.s or 0,
      IsInt(u) and u or 0, #b, table.concat(b, ":"))
  end
  if IsInt(u) and u ~= 0 then
    return ("item:%d:%d:0:0:0:0:%d:%d"):format(item.id, item.e or 0, item.s or 0, u)
  end
  return ("item:%d:%d:0:0:0:0:%d"):format(item.id, item.e or 0, item.s or 0)
end

-- items from the links of one read: links { [slot] = link }, ids { [slot] = itemID } (what the game says
-- is equipped), info(link) -> quality, item level. nil when a slot has an ID but no link, or info is missing.
function Gear.FromLinks(links, ids, info)
  local items = {}
  for slot = 1, 19 do
    local link = links[slot]
    if link == nil then
      if ids and ids[slot] then return nil end
    else
      local id, e, s, u, b = Gear.ParseLink(link)
      if not id then return nil end
      local quality, level = info(link)
      if type(quality) ~= "number" or type(level) ~= "number" then return nil end
      items[slot] = { id = id, e = e, s = s, l = math.max(0, math.floor(level)), q = math.max(0, math.min(5, math.floor(quality))) }
      if s ~= 0 and u ~= 0 then items[slot].u = u end
      if b then items[slot].b = b end
    end
  end
  return items
end

-- "slot:id:e:s:l:q" -> slot, item; nil when any field is wrong
local function ReadSlot(text)
  if type(text) ~= "string" then return nil end
  local parts = {}
  for field in (text .. ":"):gmatch("([^:]*):") do parts[#parts + 1] = tonumber(field) end
  if #parts ~= 6 then return nil end
  local slot, id, e, s, l, q = parts[1], parts[2], parts[3], parts[4], parts[5], parts[6]
  if not (IsInt(slot) and slot >= 1 and slot <= 19) then return nil end
  if not (IsId(id) and IsInt(e) and e >= 0 and IsInt(s) and IsInt(l) and l >= 0 and IsInt(q) and q >= 0 and q <= 5) then
    return nil
  end
  return slot, { id = id, e = e, s = s, l = l, q = q }
end

Gear.MAX_STATS = 16 -- stats per item on the wire

-- "slot:rest" -> slot, rest; nil for a slot outside 1..19
local function SlotOf(text)
  if type(text) ~= "string" then return nil end
  local slot, rest = text:match("^(%d+):(.*)$")
  slot = tonumber(slot)
  if not (IsInt(slot) and slot >= 1 and slot <= 19) then return nil end
  return slot, rest
end

-- "AGILITY=13,STRENGTH=13" -> { ITEM_MOD_AGILITY_SHORT = 13, ... }; nil when any part is wrong
local function ReadStats(text)
  local stats, count = {}, 0
  for part in text:gmatch("[^,]+") do
    local key, value = part:match("^([A-Z][A-Z0-9_]*)=(%-?%d+)$")
    value = tonumber(value)
    count = count + 1
    if not key or #key > 40 or not IsInt(value) or count > Gear.MAX_STATS then return nil end
    stats["ITEM_MOD_" .. key .. "_SHORT"] = value
  end
  return stats
end

-- "6655,1700" -> { 6655, 1700 }; nil when any part is wrong
local function ReadBonuses(text)
  local list = {}
  for part in (text .. ","):gmatch("([^,]*),") do
    local b = part:match("^%d+$") and tonumber(part)
    if not IsId(b) or #list >= Gear.MAX_BONUS then return nil end
    list[#list + 1] = b
  end
  return #list > 0 and list or nil
end

-- The best items a member sends about themselves (rec.claim, wire c = {"group:itemID:n", ...}): the items of
-- their own client's best per slot (Gear.NoteBest), in hist's form but without levels. Every client then
-- asks the game for the levels and checks slot and required level like any other item, so all of them reach
-- the same number as the member's own client; a made-up item counts at most like gear one says one wears.
Gear.MAX_CLAIM = 40 -- items on the wire
local function ClaimGroup(text)
  local slot = tonumber(text)
  if slot then return IsInt(slot) and slot >= 1 and slot <= 19 and slot ~= 16 and slot ~= 17 and slot or nil end
  return (text == "ring" or text == "trinket" or text == "2h" or text == "mh" or text == "oh") and text or nil
end

-- The wire form of a best list: the items whose level the game gave, nil without any
local function ClaimWire(hist)
  local list = {}
  for group, entries in pairs(type(hist) == "table" and hist or {}) do
    if ClaimGroup(tostring(group)) and type(entries) == "table" then
      for id, seen in pairs(entries) do
        if IsId(id) and type(seen) == "table" and (seen.l == nil or type(seen.l) == "number") then
          list[#list + 1] = ("%s:%d:%d"):format(tostring(group), id, math.min(2, math.max(1, seen.n or 1)))
        end
      end
    end
  end
  table.sort(list)
  for n = #list, Gear.MAX_CLAIM + 1, -1 do list[n] = nil end
  return #list > 0 and list or nil
end

-- A best list from the wire, nil when nothing in it is usable; at most MAX_PENDING items per group
local function ReadClaim(raw)
  if type(raw) ~= "table" then return nil end
  local claim, counts = {}, {}
  for n = 1, math.min(#raw, Gear.MAX_CLAIM) do
    local text = raw[n]
    local g, id, copies
    if type(text) == "string" then g, id, copies = text:match("^([%w]+):(%d+):(%d)$") end
    local group = g and ClaimGroup(g)
    id, copies = tonumber(id), tonumber(copies)
    if group and IsId(id) and (copies == 1 or copies == 2) and (counts[group] or 0) < Gear.MAX_PENDING then
      claim[group] = claim[group] or {}
      if not claim[group][id] then counts[group] = (counts[group] or 0) + 1 end
      claim[group][id] = { n = copies }
    end
  end
  return next(claim) and claim or nil
end

-- A record from the guild (wire form) as stored, or nil; nil too without a single valid item (an empty
-- record would wipe good gear). u, t and b (unique IDs, stored stats, bonus IDs) and c (best items) are
-- optional; a wrong entry is dropped.
function Gear.Validate(raw, now)
  if type(raw) ~= "table" or not IsId(raw.ts) or raw.ts > now + 300 then return nil end
  local rec = { ts = raw.ts, src = Gear.SOURCES[raw.src] and raw.src or "relay", items = {} }
  if IsId(raw.r) then rec.race = raw.r end
  if raw.x == 2 or raw.x == 3 then rec.sex = raw.x end
  if type(raw.i) == "table" then
    for n = 1, math.min(#raw.i, 19) do
      local slot, item = ReadSlot(raw.i[n])
      if slot and not rec.items[slot] then rec.items[slot] = item end
    end
  end
  if not next(rec.items) then return nil end
  if type(raw.u) == "table" then
    for n = 1, math.min(#raw.u, 19) do
      local slot, rest = SlotOf(raw.u[n])
      local u = tonumber(rest)
      local item = slot and rec.items[slot]
      if item and IsInt(u) and u ~= 0 and item.s ~= 0 then item.u = u end
    end
  end
  if type(raw.t) == "table" then
    for n = 1, math.min(#raw.t, 19) do
      local slot, rest = SlotOf(raw.t[n])
      local item = slot and rec.items[slot]
      local stats = item and ReadStats(rest)
      if stats then item.st = stats end
    end
  end
  if type(raw.b) == "table" then
    for n = 1, math.min(#raw.b, 19) do
      local slot, rest = SlotOf(raw.b[n])
      local item = slot and rec.items[slot]
      local bonuses = item and ReadBonuses(rest)
      if bonuses then item.b = bonuses end
    end
  end
  rec.claim = ReadClaim(raw.c)
  return rec
end

-- The wire form of a stored record; claim: the best items to send with it (the own character's best per
-- slot), else the ones the record carries
function Gear.Wire(rec, claim)
  local slots, list, uniques, stats, bonuses = {}, {}, {}, {}, {}
  for slot in pairs(rec.items or {}) do slots[#slots + 1] = slot end
  table.sort(slots)
  for _, slot in ipairs(slots) do
    local it = rec.items[slot]
    list[#list + 1] = ("%d:%d:%d:%d:%d:%d"):format(slot, it.id, it.e or 0, it.s or 0, it.l or 0, it.q or 0)
    if IsInt(it.u) and it.u ~= 0 then uniques[#uniques + 1] = ("%d:%d"):format(slot, it.u) end
    if type(it.st) == "table" then
      local parts = {}
      for key, value in pairs(it.st) do
        local short = type(key) == "string" and key:match("^ITEM_MOD_([A-Z][A-Z0-9_]*)_SHORT$")
        if short and IsInt(value) then parts[#parts + 1] = short .. "=" .. value end
      end
      table.sort(parts)
      stats[#stats + 1] = slot .. ":" .. table.concat(parts, ",", 1, math.min(#parts, Gear.MAX_STATS))
    end
    if type(it.b) == "table" and #it.b > 0 then
      bonuses[#bonuses + 1] = slot .. ":" .. table.concat(it.b, ",", 1, math.min(#it.b, Gear.MAX_BONUS))
    end
  end
  return { ts = rec.ts, src = rec.src, r = rec.race, x = rec.sex, i = list,
    u = #uniques > 0 and uniques or nil, t = #stats > 0 and stats or nil, b = #bonuses > 0 and bonuses or nil,
    c = ClaimWire(claim or rec.claim) }
end

-- How much of its items a record carries beyond the six fields: bonus IDs, unique IDs, stored stats
local function Detail(rec)
  local n = 0
  for _, it in pairs(type(rec) == "table" and type(rec.items) == "table" and rec.items or {}) do
    if type(it) == "table" then
      if type(it.b) == "table" and #it.b > 0 then n = n + 1 end
      if IsInt(it.u) and it.u ~= 0 then n = n + 1 end
      if type(it.st) == "table" then n = n + 1 end
    end
  end
  return n
end

-- Newer wins; at the same time the member's own reading stays against an api or seen record, else the one
-- that carries more of its items
-- (bonus IDs, unique IDs, stored stats: an older Guildy's reading of the same gear lacks them), else the
-- member's own reading. A record without items is never taken. True when rec was taken. A record without
-- best items (an inspect, an older Guildy) takes over the ones of the record it replaces.
function Gear.Merge(book, key, rec)
  if type(rec) ~= "table" or type(rec.items) ~= "table" or not next(rec.items) then return false end
  local have = book[key]
  local function Take()
    if rec.claim == nil and type(have) == "table" and type(have.claim) == "table" then rec.claim = have.claim end
    book[key] = rec
    return true
  end
  if type(have) == "table" and type(have.ts) == "number" then
    if have.ts > rec.ts then return false end
    if have.ts == rec.ts then
      -- the member's own reading stays against an api or seen one (bnet-sync's updateGear too); a relayed
      -- copy of that same reading may still carry more of it
      if have.src == "self" and (rec.src == "api" or rec.src == "seen") then return false end
      local more, less = Detail(rec), Detail(have)
      if more < less or (more == less and (rec.src ~= "self" or have.src == "self")) then return false end
    end
  end
  return Take()
end

-- { [nameKey] = ts } of the records younger than MAX_AGE
function Gear.Digest(book, now)
  local digest = {}
  for key, rec in pairs(type(book) == "table" and book or {}) do
    if type(rec) == "table" and type(rec.ts) == "number" and now - rec.ts <= Gear.MAX_AGE then digest[key] = rec.ts end
  end
  return digest
end

-- Removes the records of members not in keep. Returns how many were removed.
function Gear.Prune(book, keep)
  local removed = 0
  for key in pairs(book) do
    if not keep[key] then
      book[key] = nil
      removed = removed + 1
    end
  end
  return removed
end

-- Average item level times ten over the listed slots with an item that has a level, nil without any (an
-- api record has l = 0 where the Battle.net API left the level out)
function Gear.Average(rec)
  local sum, count = 0, 0
  for _, slot in ipairs(Gear.LIST_SLOTS) do
    local item = rec and rec.items and rec.items[slot]
    if item and type(item.l) == "number" and item.l > 0 then sum, count = sum + item.l, count + 1 end
  end
  if count == 0 then return nil end
  return math.floor(sum / count * 10 + 0.5)
end

-- Best item per slot, for the item level the guild compares (Stats.GEAR.BEST): a resistance, PvP or
-- fishing set worn when the gear was read must not cost a member their place. Each client works it out
-- itself and never takes it from the guild, so a forged number on the addon channel counts nowhere:
--   * only readings the game confirmed are kept for good (Gear.NoteBest): the own character, an inspect
--     by this client, an inspect another Guildy user relayed. What members send about themselves counts
--     only as the gear they wear now, until their next reading replaces it (Gear.BestEntries).
--   * every item level comes from the game by item ID (check), never from the record: an item that does
--     not fit its slot or needs a higher level than the member has counts nowhere.
-- The best item ever seen counts: worn gear is soulbound, and gear is sold or destroyed once something
-- better replaced it, which leaves the best as it was.
--   guild.gearBest[nameKey] = { [group] = { [itemID] = { l = item level from the game or nil (loading), n = copies } } }
--   group = the slot for a slot of its own, "ring" (11, 12), "trinket" (13, 14), "2h" (main hand with an
--   empty off hand: counted as one slot like Gear.Average does), "mh", "oh"
--   n = how many of the item were worn at once (a ring or trinket worn twice counts twice)
-- Each group keeps only the items that can count (the best one, the best two rings and trinkets) and at
-- most MAX_PENDING items whose level the game has not given yet.
--   check(itemID, group) -> item level, false (no such item, wrong slot, level too high) or nil (loading)
Gear.MAX_PENDING = 4
local PAIR = { [11] = "ring", [12] = "ring", [13] = "trinket", [14] = "trinket" }
local SINGLE = {}
for _, slot in ipairs(Gear.LIST_SLOTS) do
  if not PAIR[slot] and slot ~= 16 and slot ~= 17 then SINGLE[#SINGLE + 1] = slot end
end

-- The groups an equip location may count in
local ONE_HAND = { mh = true, oh = true, ["2h"] = true }
Gear.FITS = {
  INVTYPE_HEAD = { [1] = true }, INVTYPE_NECK = { [2] = true }, INVTYPE_SHOULDER = { [3] = true },
  INVTYPE_CHEST = { [5] = true }, INVTYPE_ROBE = { [5] = true }, INVTYPE_WAIST = { [6] = true },
  INVTYPE_LEGS = { [7] = true }, INVTYPE_FEET = { [8] = true }, INVTYPE_WRIST = { [9] = true },
  INVTYPE_HAND = { [10] = true }, INVTYPE_FINGER = { ring = true }, INVTYPE_TRINKET = { trinket = true },
  INVTYPE_CLOAK = { [15] = true }, INVTYPE_2HWEAPON = { ["2h"] = true }, INVTYPE_WEAPON = ONE_HAND,
  INVTYPE_WEAPONMAINHAND = { mh = true, ["2h"] = true }, INVTYPE_WEAPONOFFHAND = { oh = true },
  INVTYPE_SHIELD = { oh = true }, INVTYPE_HOLDABLE = { oh = true }, INVTYPE_RANGED = { [18] = true },
  INVTYPE_RANGEDRIGHT = { [18] = true }, INVTYPE_THROWN = { [18] = true }, INVTYPE_RELIC = { [18] = true },
}
-- Whether an item of equipLoc can count in group
function Gear.Fits(equipLoc, group)
  local groups = Gear.FITS[equipLoc]
  return groups and groups[group] == true or false
end

-- The group slot of items counts in
local function GroupOf(items, slot)
  if slot == 16 then return type(items[17]) == "table" and "mh" or "2h" end
  if slot == 17 then return "oh" end
  return PAIR[slot] or slot
end

-- How many items of a group count
local function Keep(group) return (group == "ring" or group == "trinket") and 2 or 1 end

-- Drops the items of a group that cannot count, and pending ones beyond MAX_PENDING
local function Trim(hist, group)
  local entries = hist[group]
  if type(entries) ~= "table" then
    hist[group] = nil
    return
  end
  local list, pending = {}, 0
  for id, seen in pairs(entries) do
    if type(seen) ~= "table" or not IsId(id) then
      entries[id] = nil
    elseif type(seen.l) == "number" then
      list[#list + 1] = { id = id, l = seen.l }
    else
      pending = pending + 1
      if pending > Gear.MAX_PENDING then entries[id] = nil end
    end
  end
  table.sort(list, function(a, b) if a.l ~= b.l then return a.l > b.l end return a.id < b.id end)
  local counted = 0
  for _, entry in ipairs(list) do
    if counted >= Keep(group) then
      entries[entry.id] = nil
    else
      counted = counted + math.max(1, math.min(2, entries[entry.id].n or 1))
    end
  end
  if not next(entries) then hist[group] = nil end
end

-- Adds the items of a reading to entries ({ [group] = { [itemID] = { l, n } } }), each level from check;
-- returns the groups it touched
local function AddItems(entries, items, check)
  local copies, touched = {}, {}
  for _, slot in ipairs(Gear.LIST_SLOTS) do
    local item = items[slot]
    if type(item) == "table" and IsId(item.id) then
      local group = GroupOf(items, slot)
      local level = check(item.id, group)
      if level == nil or (type(level) == "number" and level >= 0) then
        local key = group .. ":" .. item.id
        copies[key] = (copies[key] or 0) + 1
        entries[group] = type(entries[group]) == "table" and entries[group] or {}
        local seen = entries[group][item.id]
        if type(seen) ~= "table" then
          seen = { n = 1 }
          entries[group][item.id] = seen
        end
        if level then seen.l = level end
        seen.n = math.min(2, math.max(seen.n or 1, copies[key]))
        touched[group] = true
      end
    end
  end
  return touched
end

-- Keeps for good the items of a reading the game confirmed (rec.items)
function Gear.NoteBest(hist, items, check)
  if type(hist) ~= "table" or type(items) ~= "table" or type(check) ~= "function" then return end
  for group in pairs(AddItems(hist, items, check)) do Trim(hist, group) end
end

-- Asks check again for the items whose level was loading; true when anything changed
function Gear.ResolveBest(hist, check)
  if type(hist) ~= "table" or type(check) ~= "function" then return false end
  local changed = false
  for group, entries in pairs(hist) do
    if type(entries) == "table" then
      for id, seen in pairs(entries) do
        if type(seen) == "table" and seen.l == nil then
          local level = check(id, group)
          if level == false then
            entries[id] = nil
            changed = true
          elseif type(level) == "number" and level >= 0 then
            seen.l = level
            changed = true
          end
        end
      end
    end
  end
  if changed then
    local groups = {}
    for group in pairs(hist) do groups[#groups + 1] = group end
    for _, group in ipairs(groups) do Trim(hist, group) end
  end
  return changed
end

-- Whether hist has items whose level is still loading
function Gear.BestPending(hist)
  for _, entries in pairs(type(hist) == "table" and hist or {}) do
    for _, seen in pairs(type(entries) == "table" and entries or {}) do
      if type(seen) == "table" and seen.l == nil then return true end
    end
  end
  return false
end

-- The items of a reading not kept for good (what a member says they wear now), in hist's form
function Gear.BestEntries(items, check)
  local entries = {}
  if type(items) == "table" and type(check) == "function" then AddItems(entries, items, check) end
  return entries
end

-- The item levels in group of all three, highest first; each item as often as it was worn at once
local function Levels(hist, extra, claim, group)
  local best = {}
  for _, book in ipairs({ hist or false, extra or false, claim or false }) do
    local entries = type(book) == "table" and book[group]
    for id, seen in pairs(type(entries) == "table" and entries or {}) do
      if type(seen) == "table" and type(seen.l) == "number" then
        local have = best[id]
        local n = math.max(seen.n or 1, have and have.n or 1)
        best[id] = { l = math.max(seen.l, have and have.l or 0), n = n }
      end
    end
  end
  local list = {}
  for _, seen in pairs(best) do
    for _ = 1, math.min(2, math.max(1, seen.n)) do list[#list + 1] = seen.l end
  end
  table.sort(list, function(a, b) return a > b end)
  return list
end

-- Average item level times ten of the best item in each slot over hist, extra (Gear.BestEntries of the
-- gear worn now) and claim (the best items the member sent, rec.claim, levels from Gear.ResolveBest), nil
-- without any. Rings and trinkets: the two best. Weapons: a two-hander or main hand
-- and off hand, whichever gives the higher average.
function Gear.BestAverage(hist, extra, claim)
  local sum, count = 0, 0
  for _, slot in ipairs(SINGLE) do
    local best = Levels(hist, extra, claim, slot)[1]
    if best then sum, count = sum + best, count + 1 end
  end
  for _, group in ipairs({ "ring", "trinket" }) do
    local list = Levels(hist, extra, claim, group)
    for i = 1, math.min(2, #list) do sum, count = sum + list[i], count + 1 end
  end
  local options = {}
  local two = Levels(hist, extra, claim, "2h")[1]
  if two then options[#options + 1] = { two, 1 } end
  local main, off = Levels(hist, extra, claim, "mh")[1], Levels(hist, extra, claim, "oh")[1]
  if main or off then options[#options + 1] = { (main or 0) + (off or 0), (main and 1 or 0) + (off and 1 or 0) } end
  local best
  for _, option in ipairs(options) do
    local value = (sum + option[1]) / (count + option[2])
    if not best or value > best then best = value end
  end
  if not best then
    if count == 0 then return nil end
    best = sum / count
  end
  return math.floor(best * 10 + 0.5)
end

-- { [slot] = true }, count: enchantable slots with an item but no enchantment. equipLocOf(itemID) ->
-- equip location or nil (unknown yet: the off hand is not counted then)
function Gear.Unenchanted(rec, equipLocOf)
  local set, count = {}, 0
  for slot, kind in pairs(Gear.ENCHANTABLE) do
    local item = rec and rec.items and rec.items[slot]
    if item and (item.e or 0) == 0 and (kind == true or Gear.OFFHAND_WEAPON[equipLocOf(item.id) or ""]) then
      set[slot] = true
      count = count + 1
    end
  end
  return set, count
end

-- The median average item level (tenths) of the members at level: list { {level, ilvl} }; nil with fewer
-- than MIN_READY of them. With an even count the lower of the two middle values.
function Gear.ReadyMark(list, level)
  local values = {}
  for _, entry in ipairs(list) do
    if entry[1] == level and type(entry[2]) == "number" then values[#values + 1] = entry[2] end
  end
  if #values < Gear.MIN_READY then return nil end
  table.sort(values)
  return values[math.ceil(#values / 2)]
end

local function Plain(text)
  return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$"))
end

-- The first tooltip line of the enchanted item the plain one lacks (duplicates counted), nil when none
function Gear.EnchantLine(withLines, withoutLines)
  local count = {}
  for _, text in ipairs(withoutLines or {}) do
    local plain = Plain(text)
    count[plain] = (count[plain] or 0) + 1
  end
  for _, text in ipairs(withLines or {}) do
    local plain = Plain(text)
    if (count[plain] or 0) > 0 then
      count[plain] = count[plain] - 1
    elseif plain ~= "" then
      return plain
    end
  end
  return nil
end

-- The enchant texts of this account in locale (a new table when the locale changed)
function Gear.EnchantCache(db, locale)
  local cache = db.enchantText
  if type(cache) ~= "table" or cache.locale ~= locale or type(cache.names) ~= "table" then
    cache = { locale = locale, names = {} }
    db.enchantText = cache
  end
  return cache.names
end

-- Layout of the gear list for a box of height x width: row height, width of the level bar, of the
-- item name column and of the enchantment column. 17 rows of at least 18 px. A row is the slot and the
-- icon (NAME_X), the name, GAP, the enchantment, GAP, the bar, the level number (LEVEL_W). The bar
-- narrows first (130 to 60). The two columns depend only on the width and markW (how wide the
-- language writes "no enchantment"), never on one member's items, so they stand still while
-- switching members: the enchantment wants ENCHANT_WANT or markW and at most ENCHANT_MAX, the name
-- the rest, between NAME_MIN and NAME_MAX; room beyond both stays before the bar. When room is short
-- the enchantment gives way down to 0, the name never below NAME_MIN, the bar and level never.
Gear.ROWS = 17
Gear.HEAD = 52       -- header and the line under the list
Gear.PAD = 12        -- the rows' inset on either side of the box
Gear.NAME_X = 118    -- slot name 92, gap 4, icon 16, gap 6
Gear.LEVEL_W = 36    -- gap 8, level number 28
Gear.GAP = 8         -- between name and enchantment, and before the bar
Gear.NAME_MIN, Gear.NAME_MAX = 140, 260
Gear.ENCHANT_WANT, Gear.ENCHANT_MAX = 150, 200
function Gear.Fit(height, width, markW)
  local rowH = math.max(18, math.floor((height - Gear.HEAD) / Gear.ROWS))
  local rowW = width - 2 * Gear.PAD
  local fixed = Gear.NAME_X + Gear.LEVEL_W + 2 * Gear.GAP
  local barW = math.max(60, math.min(130, rowW - fixed - Gear.NAME_MIN - Gear.ENCHANT_MAX))
  local room = math.max(0, rowW - fixed - barW) -- name and enchantment
  local want = math.min(Gear.ENCHANT_MAX, math.max(Gear.ENCHANT_WANT, math.ceil(markW or 0)))
  local nameW = math.min(room, math.max(Gear.NAME_MIN, math.min(Gear.NAME_MAX, room - want)))
  local enchantW = math.max(0, math.min(Gear.ENCHANT_MAX, room - nameW))
  return rowH, barW, nameW, enchantW
end

-- The width a row's name may take: its column when the row shows enchantment text (so those stay
-- aligned), else the empty enchantment column too, up to the bar
function Gear.NameWidth(nameW, enchantW, hasEnchant)
  if hasEnchant then return nameW end
  return nameW + Gear.GAP + enchantW
end
