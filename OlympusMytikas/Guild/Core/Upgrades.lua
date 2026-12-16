-- "Upgrades aus der Gilde", pure: crafted pieces a guild member's known recipe makes that are better
-- than what a member wears and that they can use. Nothing guessed: only recipes in the guild's books,
-- items whose info, stats and tooltip the game gave, levels stored with the gear (Core/Gear.lua).
--   GuildyDB.craftItems = { [spellID] = itemID } (per account, equippable items only, at most MAX_CRAFTS)
-- Weapons, off hands and ranged are left out in this version (weapon skills and specs make "better" a guess).
-- "Better" is by the stat weights of the member's talent spec where it is known (Core/Talents.lua,
-- Core/StatWeights.lua), else by their own stat profile: the stats of what they wear, as weights (Upgrades.Profile).
local _, ns = ...

local Upgrades = {}
ns.Upgrades = Upgrades

Upgrades.MAX_CRAFTS = 3000
Upgrades.MIN_GAIN = 3       -- item levels an offer needs with a weak profile
Upgrades.MIN_RATIO = 1.10   -- an offer's score beats the worn piece's by at least 10 % ...
Upgrades.MIN_SCORE = 1      -- ... and by at least this much (about one point of the member's main stat)
Upgrades.STRONG_ITEMS = 4   -- worn pieces with stats a profile needs to be trusted
Upgrades.ARMOR_SHARE = 0.7  -- of the worn armour in one type: no lighter type is offered
Upgrades.ARMOR_KEY = "RESISTANCE0_NAME"
Upgrades.STAMINA = "ITEM_MOD_STAMINA_SHORT"
Upgrades.STAMINA_DAMP = 0.25 -- of stamina's share in the profile: nearly every piece has it, it decides nothing
Upgrades.PRIMARY = { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT" }
Upgrades.MAX_ROWS = 5
Upgrades.LEFT_OUT = { [16] = true, [17] = true, [18] = true, [4] = true, [19] = true }

Upgrades.SLOTS_OF = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
}

-- Best armour subclass per class (cloth 1, leather 2, mail 3, plate 4): { below level 40, from level 40 }
Upgrades.ARMOR = {
  MAGE = { 1, 1 }, PRIEST = { 1, 1 }, WARLOCK = { 1, 1 }, ROGUE = { 2, 2 }, DRUID = { 2, 2 },
  HUNTER = { 2, 3 }, SHAMAN = { 2, 3 }, WARRIOR = { 3, 4 }, PALADIN = { 3, 4 },
}
Upgrades.ARMOR_LEVEL = 40

local ARMOR_CLASS = 4

local function IsId(n) return type(n) == "number" and n == n and n > 0 and n == math.floor(n) end

-- Whether a member of classFile at level can wear the item (info: the itemInfo shape). Armour only is
-- checked: subclass 0 (rings, necks, trinkets) and cloaks always fit; else up to the class's best
-- armour for the level, or a subclass the member already wears (wornSubclasses { [subclass] = true }).
function Upgrades.Wearable(classFile, level, info, wornSubclasses)
  if info.classID ~= ARMOR_CLASS then return true end
  local sub = info.subclassID
  if sub == 0 or info.equipLoc == "INVTYPE_CLOAK" then return true end
  if wornSubclasses and wornSubclasses[sub] then return true end
  if type(sub) ~= "number" or sub < 1 or sub > 4 then return false end
  local best = Upgrades.ARMOR[classFile] or { 1, 1 }
  return sub <= ((level or 0) >= Upgrades.ARMOR_LEVEL and best[2] or best[1])
end

-- Records that recipe spellID makes itemID. True when stored; false for bad IDs, a known pair or the cap.
function Upgrades.Learn(map, spellID, itemID)
  if not (IsId(spellID) and IsId(itemID)) or map[spellID] == itemID then return false end
  if map[spellID] == nil then
    local count = 0
    for _ in pairs(map) do count = count + 1 end
    if count >= Upgrades.MAX_CRAFTS then return false end
  end
  map[spellID] = itemID
  return true
end

-- Removes entries whose item isEquippable(itemID) says is not equippable (false; nil = not known yet,
-- kept). Returns how many were removed.
function Upgrades.Clean(map, isEquippable)
  local removed = 0
  for spellID, itemID in pairs(map) do
    if not (IsId(spellID) and IsId(itemID)) or isEquippable(itemID) == false then
      map[spellID] = nil
      removed = removed + 1
    end
  end
  return removed
end

-- The stat profile -----------------------------------------------------------------------------------
-- Stats are the tables the game's GetItemStats gives: { [ITEM_MOD_*_SHORT] = n, RESISTANCE0_NAME = armor }.
-- Every ITEM_MOD_* key counts (primary stats, stamina, attack and spell power, healing, hit, crit,
-- defense ...); armor does not, it only breaks ties. Stamina's weight is damped (STAMINA_DAMP) and it never
-- makes an upgrade by itself, but for a tank spec (StatWeights.TANK). Worn stats come from Upgrades.WornStats.

local function Counts(key) return type(key) == "string" and key:sub(1, 9) == "ITEM_MOD_" end
Upgrades.Counts = Counts

-- The weight of key under weights; a key the game gives without _SHORT (ITEM_MOD_SPELL_HEALING_DONE) by the
-- _SHORT key's (the weight tables' keys), nil for none
local function WeightOf(weights, key)
  local weight = weights[key]
  if weight == nil and Counts(key) and key:sub(-6) ~= "_SHORT" then weight = weights[key .. "_SHORT"] end
  return weight
end
Upgrades.WeightOf = WeightOf

local function HasStats(stats)
  for key, value in pairs(stats) do
    if Counts(key) and type(value) == "number" and value > 0 then return true end
  end
  return false
end

-- The highest of the primary stats (stamina left out: nearly every piece has it), nil when none
function Upgrades.TopPrimary(stats)
  local best, have
  for _, key in ipairs(Upgrades.PRIMARY) do
    local value = stats and stats[key]
    if type(value) == "number" and value > 0 and (not have or value > have) then best, have = key, value end
  end
  return best
end

-- The profile of the worn pieces' stats (a list of stat tables): weights { [key] = share of the sum },
-- items (pieces with stats), sum, top (the top primary stat of the sum)
function Upgrades.Profile(list)
  local totals, sum, items = {}, 0, 0
  for _, stats in ipairs(list) do
    if HasStats(stats) then items = items + 1 end
    for key, value in pairs(stats) do
      if Counts(key) and type(value) == "number" and value > 0 then
        totals[key] = (totals[key] or 0) + value
        sum = sum + value
      end
    end
  end
  local weights = {}
  for key, total in pairs(totals) do weights[key] = total / sum end
  if weights[Upgrades.STAMINA] then weights[Upgrades.STAMINA] = weights[Upgrades.STAMINA] * Upgrades.STAMINA_DAMP end
  return { weights = weights, items = items, sum = sum, top = Upgrades.TopPrimary(totals) }
end

-- Σ weight × stat of a piece under profile
function Upgrades.Score(profile, stats)
  local score = 0
  for key, value in pairs(stats or {}) do
    local weight = WeightOf(profile.weights, key)
    if weight and type(value) == "number" then score = score + weight * value end
  end
  return score
end

-- The counted stats offer has more (+) or less (-) than worn: { { key, delta } }, the largest first: by
-- weight × delta when weights (a profile's) are given, else by the delta alone
function Upgrades.Diff(offer, worn, weights)
  offer, worn = offer or {}, worn or {}
  local seen, list = {}, {}
  for _, stats in ipairs({ offer, worn }) do
    for key in pairs(stats) do
      if Counts(key) and not seen[key] then
        seen[key] = true
        local a, b = offer[key], worn[key]
        local delta = (type(a) == "number" and a or 0) - (type(b) == "number" and b or 0)
        if delta ~= 0 then list[#list + 1] = { key = key, delta = delta } end
      end
    end
  end
  table.sort(list, function(x, y)
    if weights then
      local ex, ey = math.abs(x.delta * (WeightOf(weights, x.key) or 0)), math.abs(y.delta * (WeightOf(weights, y.key) or 0))
      if ex ~= ey then return ex > ey end
    end
    if math.abs(x.delta) ~= math.abs(y.delta) then return math.abs(x.delta) > math.abs(y.delta) end
    return x.key < y.key
  end)
  return list
end

local storedStats = setmetatable({}, { __mode = "k" }) -- worn item table -> its stored stats, checked

-- The stats of a worn item (Core/Gear.lua): the game's for its full item string, the ones stored with it (st)
-- where the game has none or less, else the game's alone
-- (game.stats). nil while they load; nil, true when the game never gives them or they cannot be known:
-- a negative random suffix without the unique ID that carries its factor, or an uncommon or better piece
-- without a suffix that the game says has no stats at all (a random-suffix item read without its suffix,
-- as bnet-sync wrote them before it stored stats). A slot with such an item gets no offer.
-- A piece that plausibly has no stats at all counts as known, with score 0: a trinket with only a use
-- effect, a shirt, a tabard, and a ring or neck without bonus IDs (no suffix that could have been lost).
-- info: the item's info (Upgrades' shape) when the caller has it, else game.info(item.id) where given.
local NO_STATS_ALWAYS = { INVTYPE_TRINKET = true, INVTYPE_BODY = true, INVTYPE_TABARD = true }
local NO_STATS_PLAIN = { INVTYPE_FINGER = true, INVTYPE_NECK = true }
local function MayHaveNoStats(item, info)
  local equipLoc = type(info) == "table" and info.equipLoc
  if not equipLoc then return false end
  if NO_STATS_ALWAYS[equipLoc] then return true end
  return NO_STATS_PLAIN[equipLoc] == true and (type(item.b) ~= "table" or #item.b == 0)
end

function Upgrades.WornStats(item, game, info)
  if type(item.st) == "table" then
    local known = storedStats[item]
    if known then return known end
    -- the game's reading of the full item string (bonus IDs included) is the truth: the stored stats lack
    -- what the API lists elsewhere (healing and spell damage as equip effects, armour before bnet-sync
    -- stored it). A stored value counts where the game has none or a lower one: a game that read the
    -- base item without its random suffix. While the game's load: the stored stats alone, not kept, and
    -- true as the third value (the caller waits for the item); the stored stats alone when it never gives them.
    local fromGame, gone = game.stats(item)
    known = {}
    for key, value in pairs(item.st) do
      if type(key) == "string" and type(value) == "number" then known[key] = value end
    end
    if not fromGame and not gone then return known, nil, true end
    for key, value in pairs(fromGame or {}) do
      if type(key) == "string" and type(value) == "number" and (known[key] == nil or value > known[key]) then
        known[key] = value
      end
    end
    storedStats[item] = known
    return known
  end
  local s, u = item.s or 0, item.u or 0
  if s < 0 and u == 0 then return nil, true end
  local stats, gone = game.stats(item)
  if not stats then return nil, gone end
  if s == 0 and (item.q or 0) >= 2 and not HasStats(stats) then
    if info == nil and game.info then info = game.info(item.id) end
    if not MayHaveNoStats(item, info) then return nil, true end
  end
  return stats
end

-- The differences as one line for the tooltip, "+8 Agility, −6 Intellect", gains green, losses red;
-- name(key) gives the client's stat name (the key itself where it has none). nil for no difference.
function Upgrades.DiffText(diff, name)
  local parts = {}
  for _, d in ipairs(diff or {}) do
    local size = math.abs(d.delta)
    local number = size == math.floor(size) and tostring(size) or ("%.1f"):format(size)
    parts[#parts + 1] = ("%s%s %s|r"):format(d.delta > 0 and "|cff4ce64c+" or "|cffff5a5a−", number, name(d.key) or d.key)
  end
  return #parts > 0 and table.concat(parts, ", ") or nil
end

-- The armour subclass (1 cloth .. 4 plate) of at least ARMOR_SHARE of the pieces in list, else nil
function Upgrades.ArmorType(list)
  local count = {}
  for _, sub in ipairs(list) do count[sub] = (count[sub] or 0) + 1 end
  for sub, n in pairs(count) do
    if n / #list >= Upgrades.ARMOR_SHARE then return sub end
  end
  return nil
end

-- Requirements from the tooltip -------------------------------------------------------------------------
-- formats: the client's global format strings { minLevel = ITEM_MIN_LEVEL, minSkill = ITEM_MIN_SKILL,
-- reqSkill = ITEM_REQ_SKILL, classes = ITEM_CLASSES_ALLOWED, reputation = ITEM_REQ_REPUTATION }

local patterns = {} -- format -> { pattern, order }

-- A Lua pattern for a format string and the argument number of each capture; nil for no format
local function Pattern(fmt)
  if type(fmt) ~= "string" or fmt == "" then return nil end
  local known = patterns[fmt]
  if known then return known[1], known[2] end
  local out, order, i, nextArg = { "^" }, {}, 1, 1
  while i <= #fmt do
    local index, kind, after = fmt:match("^%%(%d+)%$([sd])()", i)
    if not index then kind, after = fmt:match("^%%([sd])()", i) end
    if kind then
      local arg = index and tonumber(index) or nextArg
      if not index then nextArg = nextArg + 1 end
      order[#order + 1] = arg
      out[#out + 1] = kind == "d" and "(%d+)" or "(.+)"
      i = after
    elseif fmt:sub(i, i + 1) == "%%" then
      out[#out + 1] = "%%"
      i = i + 2
    else
      local c = fmt:sub(i, i)
      out[#out + 1] = c:find("[%^%$%(%)%%%.%[%]%*%+%-%?]") and ("%" .. c) or c
      i = i + 1
    end
  end
  out[#out + 1] = "$"
  local pattern = table.concat(out)
  patterns[fmt] = { pattern, order }
  return pattern, order
end
Upgrades.Pattern = Pattern -- (also reads loot lines, Core/News.lua)

-- Whether line was written with fmt, and its first two arguments by their number (the formats read here
-- have at most two). No tables: every line of every tooltip read goes through here.
local function Match(fmt, line)
  local pattern, order = Pattern(fmt)
  if not pattern then return false end
  local a, b = line:match(pattern)
  if a == nil then return false end
  if order[1] == 2 then a, b = b, a end
  return true, a, b
end

local function Trim(text) return text:match("^%s*(.-)%s*$") end

-- What the tooltip lines say an item needs: { skill, rank, classes = { names }, reputation = true }
function Upgrades.ParseRequirements(lines, formats)
  local req = {}
  for _, raw in ipairs(lines or {}) do
    local line = tostring(raw)
    if line:find("|", 1, true) then line = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
    line = Trim(line)
    if not Match(formats.minLevel, line) then -- the required level is in the item info already
      local skill, a, b = Match(formats.minSkill, line)
      if skill then
        req.skill, req.rank = Trim(a or ""), tonumber(b)
      elseif Match(formats.reputation, line) then
        req.reputation = true
      else
        local classes, names = Match(formats.classes, line)
        if classes then
          req.classes = {}
          for name in (names or ""):gmatch("[^,]+") do req.classes[#req.classes + 1] = Trim(name) end
        else
          local only, name = Match(formats.reqSkill, line)
          if only then req.skill = Trim(name or "") end
        end
      end
    end
  end
  return req
end

-- The lower-case class names of member (member.classKeys, made once per member table)
local function ClassKeys(member)
  local keys = member.classKeys
  if keys then return keys end
  keys = {}
  for name in pairs(member.classNames or {}) do keys[name:lower()] = true end
  member.classKeys = keys
  return keys
end

-- Whether member { classNames = { [name] = true }, profs = { [lower name] = rank | true } } meets req.
-- A reputation cannot be checked for others: never met. A profession whose rank is not known counts.
-- Lower-case names are kept on req and member, so checking many pieces builds no strings or tables.
function Upgrades.Meets(req, member)
  if req.reputation then return false end
  if req.classes then
    local names, wanted = ClassKeys(member), req.classKeys
    if not wanted then
      wanted = {}
      for i, name in ipairs(req.classes) do wanted[i] = name:lower() end
      req.classKeys = wanted
    end
    local ok = false
    for _, name in ipairs(wanted) do ok = ok or names[name] == true end
    if not ok then return false end
  end
  if req.skill then
    local key = req.skillKey
    if not key then
      key = req.skill:lower()
      req.skillKey = key
    end
    local have = (member.profs or {})[key]
    if not have then return false end
    if type(have) == "number" and req.rank and have < req.rank then return false end
  end
  return true
end

-- Upgrades --------------------------------------------------------------------------------------------

local function SortMakers(a, b)
  if a.online ~= b.online then return a.online end
  if a.offline ~= b.offline then return a.offline < b.offline end
  return a.key < b.key
end

local function IsArmour(info)
  return info ~= nil and info.classID == ARMOR_CLASS and type(info.subclassID) == "number" and info.subclassID >= 1
    and info.subclassID <= 4 and info.equipLoc ~= "INVTYPE_CLOAK"
end

local function NoRequirements() return {} end
local STAMINA = Upgrades.STAMINA

-- The index of crafted pieces -------------------------------------------------------------------------
-- What the guild's books make, worked out once per version of the books (not per member):
--   { byLoc = { [equipLoc] = { entry } }, pending = { entry }, makerKeys = { [key] = items }, unknown = { spellID },
--     left = { [itemID] = why it is never offered }, gone = items the game does not have }
--   entry = { itemID, info, makers = { { key, skillLine, online, offline } } }, a maker once per item
-- byLoc holds only pieces that can ever be offered (a slot that is not left out, a level, not bind on
-- pickup); pending the items whose info is not loaded yet (Upgrades.Resolve takes them in later). An item
-- the game does not have (itemInfo's second result true) is in neither.
-- makerKeys: the makers with at least one recipe whose item is known (and not gone), with how many such
-- items; unknown: spell IDs without an item.

-- Takes entry's makers off makerKeys (the game has no such item)
local function Drop(index, entry)
  index.gone = (index.gone or 0) + 1
  for _, m in ipairs(entry.makers) do
    local n = (index.makerKeys[m.key] or 1) - 1
    index.makerKeys[m.key] = n > 0 and n or nil
  end
end

-- Puts entry into byLoc when its info is known now; true when it is out of pending (also when itemInfo
-- says, by a second result true, that the game has no such item: it is dropped with its makers)
local function Place(index, entry, itemInfo)
  local info, gone = itemInfo(entry.itemID)
  if not info then
    if gone == true then Drop(index, entry) end
    return gone == true
  end
  entry.info = info
  local slots = Upgrades.SLOTS_OF[info.equipLoc]
  if slots and not Upgrades.LEFT_OUT[slots[1]] and type(info.level) == "number" and info.bind ~= 1 then
    local list = index.byLoc[info.equipLoc]
    if not list then
      list = {}
      index.byLoc[info.equipLoc] = list
    end
    list[#list + 1] = entry
  else -- loaded, never offered: why, for /guildy upgradeprobe
    index.left[entry.itemID] = info.bind == 1 and "bind on pickup" or not slots and "not a gear slot"
      or Upgrades.LEFT_OUT[slots[1]] and "slot left out" or "no item level"
  end
  return true
end

-- makers { { key, online, offline = hours, profs = { [skillLine] = ProfRec } } }, craft { [spellID] = itemID },
-- itemInfo(itemID) -> { equipLoc, level, reqLevel, classID, subclassID, bind, quality } | nil
function Upgrades.Index(makers, craft, itemInfo)
  local index = { byLoc = {}, pending = {}, makerKeys = {}, unknown = {}, left = {}, gone = 0 }
  local entries = {} -- itemID -> entry
  local order = {}
  for _, maker in ipairs(makers or {}) do
    for skillLine, prof in pairs(maker.profs or {}) do
      for _, spellID in ipairs(type(prof) == "table" and type(prof.recipes) == "table" and prof.recipes or {}) do
        local itemID = craft[spellID]
        if itemID then
          local entry = entries[itemID]
          if not entry then
            entry = { itemID = itemID, makers = {} }
            entries[itemID] = entry
            order[#order + 1] = entry
          end
          local known = false
          for _, m in ipairs(entry.makers) do if m.key == maker.key then known = true end end
          if not known then
            entry.makers[#entry.makers + 1] = { key = maker.key, skillLine = skillLine,
              online = maker.online and true or false, offline = maker.online and 0 or (maker.offline or 0) }
            index.makerKeys[maker.key] = (index.makerKeys[maker.key] or 0) + 1
          end
        else
          index.unknown[#index.unknown + 1] = spellID
        end
      end
    end
  end
  for _, entry in ipairs(order) do
    if not Place(index, entry, itemInfo) then index.pending[#index.pending + 1] = entry end
  end
  return index
end

-- Takes the pending items of index whose info has loaded since in; true when any came in
function Upgrades.Resolve(index, itemInfo)
  local pending, kept, moved = index.pending, {}, false
  for _, entry in ipairs(pending) do
    if Place(index, entry, itemInfo) then moved = true else kept[#kept + 1] = entry end
  end
  index.pending = kept
  return moved
end

-- Whether someone other than key has a recipe whose item is known
function Upgrades.HasMakers(index, key)
  for other in pairs(index.makerKeys) do
    if other ~= key then return true end
  end
  return false
end

-- Whether someone other than key makes entry's item
local function MadeByOther(entry, key)
  for _, m in ipairs(entry.makers) do
    if m.key ~= key then return true end
  end
  return false
end

-- Upgrades --------------------------------------------------------------------------------------------

-- Scratch of ForIndex, reused from call to call: nothing in it outlives a call
local scratch = { worn = {}, armour = {}, wornStats = {}, list = {}, missed = {}, best = {}, bestScore = {},
  bestArmor = {}, bestHave = {}, bestGain = {} }
scratch.all = { scratch.worn, scratch.armour, scratch.wornStats, scratch.list, scratch.missed, scratch.best,
  scratch.bestScore, scratch.bestArmor, scratch.bestHave, scratch.bestGain }

local function Clear(t) for k in pairs(t) do t[k] = nil end end

-- Σ weight × stat of stats under weights (Upgrades.Score without the profile table)
local function Weighted(weights, stats)
  local score = 0
  for key, value in pairs(stats) do
    local weight = WeightOf(weights, key)
    if weight and type(value) == "number" then score = score + weight * value end
  end
  return score
end

-- Better crafted pieces for member { key, level, classFile, classNames, profs, weights } wearing gearRec (Core/Gear.lua
-- record) out of index (Upgrades.Index), itemInfo as there, game { stats(itemID | worn item) -> stat table |
-- nil, requirements(itemID) -> req | nil } (nil: not loaded; nil, true: the game never gives it, the piece
-- is skipped and not missing).
-- Scores are Σ weight × stat under member.weights (the talent spec's, Core/StatWeights.lua) when given, else
-- under the profile of the worn pieces (the fallback while the spec is unknown).
-- An offer counts when it fits the slot, level, armour and binding, its requirements are met and it beats
-- the worn piece's score by MIN_RATIO and MIN_SCORE; with a weak profile and no spec weights (fewer than STRONG_ITEMS pieces with
-- stats) instead when its top primary stat is the worn piece's (empty slot: the profile's) and its level is
-- MIN_GAIN higher. Returns rows { { slot, itemID, quality, have, offer, gain, diff, makers = { { key, skillLine,
-- online } } } } (at most MAX_ROWS, largest gain first, one per slot), missing { itemID } (info or stats
-- not loaded yet, or the tooltip of a piece that would be taken) and unknown (true when a slot with crafted
-- pieces for it was skipped because its worn piece's stats cannot be known). A tooltip is read only for a piece that
-- would be taken (better than the best so far): its requirements decide then.
-- What a requirement the member does not meet asks for, as the probe names it
local function ReqText(req)
  if req.reputation then return "reputation" end
  local parts = {}
  if req.skill then parts[#parts + 1] = req.rank and ("%s %d"):format(req.skill, req.rank) or req.skill end
  if req.classes then parts[#parts + 1] = "classes " .. table.concat(req.classes, ", ") end
  return table.concat(parts, ", ")
end

-- trace (optional, /guildy upgradeprobe): a table filled with why each piece is offered or not:
--   { weights, strong, slots = { [slot] = { worn = { itemID, source = "stored"|"link"|"unknown"|"loading",
--     empty, score }, count, skipped, candidates = { { itemID, score, level, verdict } } } } }
-- candidates by score, the highest first; verdict "offered", "beaten" (a better one is offered), "threshold",
-- "stamina-only", "armour type", "level N", "requirement ...", "not loaded", "tooltip not loaded",
-- "unavailable", "own book", "top stat", "item level gain". The result is the same with or without it.
function Upgrades.ForIndex(member, gearRec, index, itemInfo, game, trace)
  local items = gearRec and gearRec.items or {}
  local requirements = game.requirements or NoRequirements
  local s = scratch
  local worn, armour, wornStats, list, missed = s.worn, s.armour, s.wornStats, s.list, s.missed
  local best, bestScore, bestArmor, bestHave, bestGain = s.best, s.bestScore, s.bestArmor, s.bestHave, s.bestGain
  for _, t in ipairs(s.all) do Clear(t) end
  local missing, unknown = {}, false
  local function Miss(itemID)
    if not missed[itemID] then
      missed[itemID] = true
      missing[#missing + 1] = itemID
    end
  end
  local function Slot(slot)
    local t = trace.slots[slot]
    if not t then
      t = { count = 0, candidates = {} }
      trace.slots[slot] = t
    end
    return t
  end
  if trace then trace.slots = {} end
  local memberKey, memberLevel = member.key, member.level or 0
  -- what is worn: armour types, stats per slot, the profile
  for slot, item in pairs(items) do
    local info = itemInfo(item.id)
    if info and info.classID == ARMOR_CLASS and info.subclassID then worn[info.subclassID] = true end
    if IsArmour(info) then armour[#armour + 1] = info.subclassID end
    local stats, gone, loading = Upgrades.WornStats(item, game, info)
    if stats then
      wornStats[slot] = stats
      list[#list + 1] = stats
      if loading then Miss(item.id) end -- stored stats whose armour the game has not given yet
    elseif not gone then
      Miss(item.id)
    end
    if trace then
      Slot(slot).worn = { itemID = item.id, level = item.l, empty = stats ~= nil and not HasStats(stats),
        source = type(item.st) == "table" and "stored" or stats and "link" or gone and "unknown" or "loading" }
      if not stats then Slot(slot).skipped = gone and "worn stats unknown" or "worn stats loading" end
    end
  end
  local profile = Upgrades.Profile(list)
  local weights = profile.weights
  local strong = profile.items >= Upgrades.STRONG_ITEMS and profile.sum > 0
  -- the talent spec's weights (Core/StatWeights.lua) where it is known: they need no worn pieces to be trusted
  if type(member.weights) == "table" then weights, strong = member.weights, true end
  local tank = ns.StatWeights ~= nil and ns.StatWeights.IsTank(member.weights)
  local prefer = Upgrades.ArmorType(armour)
  local function Note(slot, entry, stats, verdict)
    local candidates = Slot(slot).candidates
    candidates[#candidates + 1] = { itemID = entry.itemID, level = entry.info.level, verdict = verdict,
      score = stats and Weighted(weights, stats) or nil }
  end
  if trace then
    trace.weights, trace.strong, trace.prefer = weights, strong, prefer
    for slot, t in pairs(trace.slots) do
      if wornStats[slot] then t.worn.score = Weighted(weights, wornStats[slot]) end
    end
  end

  for _, entry in ipairs(index.pending) do
    if MadeByOther(entry, memberKey) then Miss(entry.itemID) end
  end
  for equipLoc, entries in pairs(index.byLoc) do
    -- the slot of the location an offer is compared with: the weaker by score (strong) or level, empty
    -- first; none while a worn piece's stats are not loaded
    local slots = Upgrades.SLOTS_OF[equipLoc]
    local slot, current, have
    for _, sl in ipairs(slots) do
      local item = items[sl]
      if item and not wornStats[sl] then
        if not missed[item.id] then unknown = true end -- its worn stats cannot be known, not loading
        if trace then Slot(sl).count = Slot(sl).count + #entries end
        slot = nil
        break
      end
      local score, level = item and Weighted(weights, wornStats[sl]) or -1, item and item.l or 0
      local better
      if not slot then better = true
      elseif strong then better = score < current or (score == current and level < have)
      else better = level < have end
      if better then slot, current, have = sl, score, level end
    end
    if slot then
      if current < 0 then current = 0 end -- an empty slot scores nothing
      local want = items[slot] and Upgrades.TopPrimary(wornStats[slot]) or profile.top
      if trace then Slot(slot).count = Slot(slot).count + #entries end
      for _, entry in ipairs(entries) do
        local info, itemID = entry.info, entry.itemID
        if MadeByOther(entry, memberKey) and (info.reqLevel or 0) <= memberLevel
          and Upgrades.Wearable(member.classFile, member.level, info, worn)
          and not (prefer and IsArmour(info) and info.subclassID < prefer) then
          local stats, statsGone = game.stats(itemID)
          if statsGone then -- the game never gives it: skipped, nothing asked
            if trace then Note(slot, entry, nil, "unavailable") end
          elseif not stats then
            Miss(itemID)
            if trace then Note(slot, entry, nil, "not loaded") end
          else
            local score, gain
            if strong then
              score = Weighted(weights, stats)
              gain = score - current
              -- stamina may add to a gain, never make it: without it the piece must still be better; for a
              -- tank (bear, protection) it is the main stat and may
              local wSta = tank and 0 or weights[STAMINA] or 0
              local wornSta = items[slot] and wornStats[slot][STAMINA] or 0
              local offerSta = type(stats[STAMINA]) == "number" and stats[STAMINA] or 0
              wornSta = type(wornSta) == "number" and wornSta or 0
              local rest = gain - wSta * (offerSta - wornSta)
              if score < current * Upgrades.MIN_RATIO or gain < Upgrades.MIN_SCORE or rest <= 0 then
                if trace then
                  Note(slot, entry, stats, (rest <= 0 and gain > 0) and "stamina-only" or "threshold")
                end
                score = nil
              end
            else
              local top = Upgrades.TopPrimary(stats)
              gain = info.level - have
              score = (top and top == want and gain >= Upgrades.MIN_GAIN) and info.level or nil
              if trace and not score then
                Note(slot, entry, stats, (not top or top ~= want) and "top stat" or "item level gain")
              end
            end
            if score then
              local armor = stats[Upgrades.ARMOR_KEY]
              armor = type(armor) == "number" and armor or 0
              local other = best[slot]
              local better = not other
              if other then -- by score, then armour, then item level, then the lower item ID
                if score ~= bestScore[slot] then better = score > bestScore[slot]
                elseif armor ~= bestArmor[slot] then better = armor > bestArmor[slot]
                elseif info.level ~= other.info.level then better = info.level > other.info.level
                else better = itemID < other.itemID end
              end
              -- the tooltip only for a piece that would be taken: reading one is the costliest part of a
              -- piece the client has but Guildy has not read yet (a table of lines from the game)
              local verdict = "offered"
              if better or trace then -- the probe reads every tooltip, to name what a piece needs
                local req, reqGone = requirements(itemID)
                if reqGone then better, verdict = false, "unavailable"
                elseif not req then
                  if better then Miss(itemID) end
                  better, verdict = false, "tooltip not loaded"
                elseif not Upgrades.Meets(req, member) then
                  better, verdict = false, "requirement " .. ReqText(req)
                end
              end
              if better then
                best[slot], bestScore[slot], bestArmor[slot], bestHave[slot], bestGain[slot] = entry, score, armor, have, gain
              end
              if trace then Note(slot, entry, stats, verdict) end
            end
          end
        elseif trace then
          Note(slot, entry, (game.stats(itemID)), not MadeByOther(entry, memberKey) and "own book"
            or (info.reqLevel or 0) > memberLevel and ("level " .. tostring(info.reqLevel)) or "armour type")
        end
      end
    end
  end
  if trace then
    for slot, t in pairs(trace.slots) do
      for _, c in ipairs(t.candidates) do
        if c.verdict == "offered" and not (best[slot] and best[slot].itemID == c.itemID) then c.verdict = "beaten" end
        if not c.score then c.score = -1 end
      end
      table.sort(t.candidates, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.itemID < b.itemID
      end)
    end
  end
  local rows = {}
  for slot, entry in pairs(best) do
    local info = entry.info
    local row = { slot = slot, itemID = entry.itemID, quality = info.quality, have = bestHave[slot], offer = info.level,
      gain = bestGain[slot], diff = Upgrades.Diff(game.stats(entry.itemID), wornStats[slot], weights), makers = {} }
    local sorted = {}
    for _, m in ipairs(entry.makers) do
      if m.key ~= memberKey then sorted[#sorted + 1] = m end
    end
    table.sort(sorted, SortMakers)
    for i, m in ipairs(sorted) do row.makers[i] = { key = m.key, skillLine = m.skillLine, online = m.online } end
    rows[#rows + 1] = row
  end
  table.sort(rows, function(a, b)
    if a.gain ~= b.gain then return a.gain > b.gain end
    return a.slot < b.slot
  end)
  for i = #rows, Upgrades.MAX_ROWS + 1, -1 do rows[i] = nil end
  for _, t in ipairs(s.all) do Clear(t) end
  return rows, missing, unknown
end

-- Upgrades.ForIndex with the index built from makers and craft for this one call (see Upgrades.Index)
function Upgrades.For(member, gearRec, makers, craft, itemInfo, game)
  return Upgrades.ForIndex(member, gearRec, Upgrades.Index(makers, craft, itemInfo), itemInfo, game)
end
