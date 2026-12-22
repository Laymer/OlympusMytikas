-- Raid readiness, pure: how well a member's stored gear is prepared for The Barrow Deeps (level 60, ten
-- players), as an explainable 0-100 score. Data: Core/RaidProfiles.lua. Method, sources and limits:
-- docs/engineering/raid-readiness.md. The game side is Game/RaidReadiness.lua.
--   1. points = stats * weights + weapon damage + effects; hit counts in full up to the cap.
--   2. gear = points placed between four reference kits: fresh 60 = 25, dungeon = 50, pre-raid = 75, raid = 100.
--   3. score = the lower of gear and the survivability limit.
-- What is not known stays unknown: it widens the score to a range, never counts as zero without saying so.
local _, ns = ...

local RR = {}
ns.RaidReadiness = RR
local DATA = ns.RaidProfiles

RR.CUTS = { 37.5, 62.5, 87.5 } -- fresh 60 | dungeon | prepared | raid
RR.MARKS = { 25, 50, 75, 100 }
RR.MIN_KNOWN = 0.5             -- share of the reference kit's value the known slots must carry
RR.FRESH, RR.OLD = 7 * 86400, 30 * 86400 -- snapshot age: high confidence, medium, then low
RR.TOP = 3

-- The gear slots that count, in the order everything is added up in
RR.SLOTS = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
local SLOTS = RR.SLOTS
local KIND = { [1] = 1, [2] = 2, [3] = 3, [15] = 4, [5] = 5, [9] = 6, [10] = 7, [6] = 8, [7] = 9, [8] = 10, [11] = 11,
  [12] = 11, [13] = 12, [14] = 12, [16] = 13, [17] = 13, [18] = 14 }
RR.KIND = KIND
local MAIN, OFF, RANGED = 16, 17, 18

local STATS = { "str", "agi", "sta", "int", "heal", "sd", "arcane", "fire", "frost", "holy", "nature", "shadow", "spen",
  "spi", "ap", "rap", "fap", "hit", "crit", "haste", "arp", "exp", "def", "blockr", "blockv", "dodge", "parry", "armor",
  "barmor", "health", "mana", "mp5", "rArcane", "rFire", "rFrost", "rNature", "rShadow", "phys", "armorx", "hp5" }
RR.STATS = STATS
RR.RESISTANCES = { "rArcane", "rFire", "rFrost", "rNature", "rShadow" }

-- The client's stat names (GetItemStats) -> the stats above. With and without _SHORT is one stat.
local KEYS = {
  ITEM_MOD_STRENGTH = { "str" }, ITEM_MOD_AGILITY = { "agi" }, ITEM_MOD_STAMINA = { "sta" },
  ITEM_MOD_INTELLECT = { "int" }, ITEM_MOD_SPIRIT = { "spi" }, ITEM_MOD_HIT_RATING = { "hit" },
  ITEM_MOD_CRIT_RATING = { "crit" }, ITEM_MOD_HASTE_RATING = { "haste" }, ITEM_MOD_EXPERTISE_RATING = { "exp" },
  ITEM_MOD_DEFENSE_SKILL_RATING = { "def" }, ITEM_MOD_DODGE_RATING = { "dodge" }, ITEM_MOD_PARRY_RATING = { "parry" },
  ITEM_MOD_BLOCK_RATING = { "blockr" }, ITEM_MOD_BLOCK_VALUE = { "blockv" }, ITEM_MOD_ATTACK_POWER = { "ap", "rap" },
  ITEM_MOD_RANGED_ATTACK_POWER = { "rap" }, ITEM_MOD_FERAL_ATTACK_POWER = { "fap" },
  ITEM_MOD_SPELL_POWER = { "sd", "heal" }, ITEM_MOD_SPELL_DAMAGE_DONE = { "sd" },
  ITEM_MOD_SPELL_HEALING_DONE = { "heal" }, ITEM_MOD_ARCANE_DAMAGE_DONE = { "arcane" },
  ITEM_MOD_FIRE_DAMAGE_DONE = { "fire" }, ITEM_MOD_FROST_DAMAGE_DONE = { "frost" },
  ITEM_MOD_HOLY_DAMAGE_DONE = { "holy" }, ITEM_MOD_NATURE_DAMAGE_DONE = { "nature" },
  ITEM_MOD_SHADOW_DAMAGE_DONE = { "shadow" }, ITEM_MOD_SPELL_PENETRATION = { "spen" },
  ITEM_MOD_ARMOR_PENETRATION_RATING = { "arp" }, ITEM_MOD_MANA_REGENERATION = { "mp5" },
  ITEM_MOD_HEALTH_REGENERATION = { "hp5" }, ITEM_MOD_HEALTH = { "health" }, ITEM_MOD_MANA = { "mana" },
  RESISTANCE0_NAME = { "armor" }, RESISTANCE2_NAME = { "rFire" }, RESISTANCE3_NAME = { "rNature" },
  RESISTANCE4_NAME = { "rFrost" }, RESISTANCE5_NAME = { "rShadow" }, RESISTANCE6_NAME = { "rArcane" },
}
RR.KEYS = KEYS
local DPS = "ITEM_MOD_DAMAGE_PER_SECOND"
local MAX_STAT = 100000 -- anything beyond is not an item's stat

local function IsNumber(v) return type(v) == "number" and v == v and v > -MAX_STAT and v < MAX_STAT end

-- The model's stats and weapon damage of the client's stat table raw; nil when it says nothing. Kept per table:
-- members of a guild wear many of the same items, and the client's answers are kept by Game/Gear.lua.
local parsed = setmetatable({}, { __mode = "k" })
local function Parse(id, raw, loc)
  local known = parsed[raw]
  if known and known.id == id then return known end
  local seen, dps, any = {}, 0, false
  for key, v in pairs(raw) do
    if type(key) == "string" and IsNumber(v) then
      local name = key:gsub("_SHORT$", "")
      if name == DPS then
        dps, any = math.max(dps, v), true
      elseif KEYS[name] then
        any = true
        if seen[name] == nil or v > seen[name] then seen[name] = v end
      end
    end
  end
  if not any and not DATA.bare[id] then
    return nil
  end
  local s = {}
  for name, v in pairs(seen) do
    for _, stat in ipairs(KEYS[name]) do s[stat] = (s[stat] or 0) + v end
  end
  if DATA.random[id] then
    local suffix, base = false, DATA.randomBase[id] or {}
    for stat, value in pairs(s) do
      if stat ~= "armor" and stat ~= "blockv" and value > (base[stat] or 0) then suffix = true end
    end
    if not suffix then return nil end
  end
  local block, armor = DATA.block[id], DATA.armor[id]
  if block then s.blockv = block end
  if armor then s.armor, s.barmor = armor[1], armor[2] end
  known = { id = id, s = s, dps = dps }
  parsed[raw] = known
  return known
end

-- A piece of gear: { id, e = enchant, s = stats, dps, two = two-hander, shield }. raw: the client's stats of
-- the item WITHOUT its enchant, loc: its equip location. nil when the client's answer says nothing: an empty
-- table for an item that should have stats means they are not known. s is shared: not to be changed.
function RR.Piece(id, enchant, raw, loc)
  if type(id) ~= "number" or id <= 0 or id % 1 ~= 0 then return nil end
  if enchant ~= nil and (type(enchant) ~= "number" or enchant < 0 or enchant > 1000000 or enchant % 1 ~= 0) then return nil end
  local known = type(raw) == "table" and Parse(id, raw, loc) or nil
  if not known then return nil end
  if (loc == "INVTYPE_2HWEAPON" or loc == "INVTYPE_WEAPON" or loc == "INVTYPE_WEAPONMAINHAND"
      or loc == "INVTYPE_WEAPONOFFHAND" or loc == "INVTYPE_RANGED" or loc == "INVTYPE_RANGEDRIGHT"
      or loc == "INVTYPE_THROWN") and known.dps <= 0 then return nil end
  return { id = id, e = enchant or 0, s = known.s, dps = known.dps, two = loc == "INVTYPE_2HWEAPON",
    held = loc == "INVTYPE_HOLDABLE", shield = loc == "INVTYPE_SHIELD" }
end

-- The piece of a reference item (a key of DATA.items) with an enchant
local refPieces = {}
local function RefPiece(key, enchant)
  local id = key .. "+" .. (enchant or 0)
  local piece = refPieces[id]
  if not piece then
    local item = DATA.items[key]
    piece = { id = item.id, e = enchant or 0, s = item.s, dps = item.dps or 0, two = item.two == true,
      held = item.held, shield = item.shield == true, key = key }
    refPieces[id] = piece
  end
  return piece
end

local function RefKit(kit)
  local pieces = {}
  for slot, entry in pairs(kit) do pieces[slot] = RefPiece(entry[1], entry[2]) end
  return pieces
end

local setOf -- itemID -> its set, built on the first use
local function SetOf(id)
  if not setOf then
    setOf = {}
    for setID, set in pairs(DATA.sets) do
      for _, item in ipairs(set.items) do setOf[item] = setID end
    end
  end
  return setOf[id]
end

local function EnchantKey(slot, enchant) return enchant * 100 + KIND[slot] end

-- Everything pieces ({ [slot] = piece }) add up to for profile p; into: a table to use again
function RR.Total(p, pieces, into)
  local x = into or {}
  x.mhDps, x.ohDps, x.rDps, x.shield, x.bonus = 0, 0, 0, false, 0
  for _, stat in ipairs(STATS) do x[stat] = 0 end
  local sets, counted
  for _, slot in ipairs(SLOTS) do
    local piece = pieces[slot]
    if piece then
      for stat, v in pairs(piece.s) do x[stat] = x[stat] + v end
      if slot == MAIN then x.mhDps = piece.dps elseif slot == OFF then x.ohDps = piece.dps
      elseif slot == RANGED then x.rDps = piece.dps end
      if piece.shield then x.shield = true end
      x.bonus = x.bonus + (p.effects[piece.id] or 0)
      if piece.e ~= 0 then
        local key = EnchantKey(slot, piece.e)
        for stat, v in pairs(DATA.enchants[key] or {}) do x[stat] = x[stat] + v end
        x.bonus = x.bonus + (p.enchantEffects[key] or 0)
      end
      local set = SetOf(piece.id)
      if set then
        sets, counted = sets or {}, counted or {}
        if not counted[piece.id] then
          counted[piece.id] = true
          sets[set] = (sets[set] or 0) + 1
        end
      end
    end
  end
  for set, worn in pairs(sets or {}) do
    for need = 2, worn do
      for stat, v in pairs(DATA.sets[set][need] or {}) do x[stat] = x[stat] + v end
    end
  end
  return x
end

local function HitRoom(p, hitTalent) return math.max(0, p.hitCap - (hitTalent or p.hitTalent)) end
RR.HitRoom = HitRoom

-- Points of the totals x with weights w. Always added in the same order: the same gear gives the same number.
local EXPERTISE = 65
local function Points(p, x, w, hitTalent)
  local j = 0
  for _, stat in ipairs(STATS) do
    if stat ~= "hit" and stat ~= "exp" then j = j + (w[stat] or 0) * x[stat] end
  end
  local room = HitRoom(p, hitTalent)
  j = j + (w.hit or 0) * math.min(x.hit, room) + (w.hitOver or 0) * math.max(0, x.hit - room)
  j = j + (w.exp or 0) * math.min(x.exp, EXPERTISE)
  j = j + (w.mhDps or 0) * x.mhDps + (w.ohDps or 0) * x.ohDps + (w.rDps or 0) * x.rDps
  return j + x.bonus
end
RR.Points = Points

-- 0-100 on the line through the reference kits' points
function RR.Place(anchors, j)
  local low, floor = 0, 0
  for i, mark in ipairs(RR.MARKS) do
    local a = anchors[i]
    if j <= a then return floor + (mark - floor) * math.max(0, j - low) / (a - low) end
    low, floor = a, mark
  end
  return 100
end

-- Level 60 values without gear: health before Stamina, Stamina, Agility, Strength of a typical race
local BASE = {
  WARRIOR = { 1689, 110, 80, 120 }, PALADIN = { 1381, 100, 65, 105 }, HUNTER = { 1467, 90, 125, 55 },
  ROGUE = { 1523, 75, 130, 80 }, PRIEST = { 1397, 50, 40, 35 }, SHAMAN = { 1280, 95, 55, 85 },
  MAGE = { 1370, 45, 35, 30 }, WARLOCK = { 1414, 65, 50, 45 }, DRUID = { 1483, 70, 60, 65 },
}
RR.SWING = 5200 -- one boss swing before armor: the simulator's level 63 raid target
-- block, uptime: active block bonus and the share of swings it covers. stance: damage taken. value: block value
-- multiplier. parry, dodge, talentBlock: percent without gear. anticipation: defense from the talent.
local TANKS = {
  WARRIOR = { block = 75, uptime = 0.9, stance = 0.9, value = 1, parry = 9, dodge = 0, talentBlock = 5, anticipation = 20 },
  PALADIN = { block = 30, uptime = 0.9, stance = 1, value = 1.3, parry = 5, dodge = 0.7, talentBlock = 0, anticipation = 20 },
  DRUID = { block = 0, uptime = 0, stance = 1, value = 0, parry = 0, dodge = 0.9, talentBlock = 0, anticipation = 0,
    armor = 4.6, health = 1240 },
}
RR.TANKS = TANKS

function RR.Health(class, x)
  local base = BASE[class]
  return base[1] + 20 + 15 * (base[2] + x.sta - 20) + x.health
end

-- The reference swings a tank survives without healing: health / mean damage of one swing, and what is behind it
function RR.Survival(class, x, anticipation)
  local base, t = BASE[class], TANKS[class]
  local health = base[1] + (t.health or 0) + 20 + 15 * (base[2] + x.sta - 20) + x.health
  local agility = base[3] + x.agi
  local armor = math.max(0, (x.armor + x.barmor) * (t.armor or 1) + x.armorx + 2 * agility)
  local reduction = math.min(0.75, armor / (armor + 400 + 85 * 63))
  local skill = (x.def + (anticipation or t.anticipation) - 15) * 0.04 -- against a level 63 boss
  local miss = math.max(0, 5 + skill)
  local dodge = math.max(0, t.dodge + agility * 0.05 + x.dodge / 12 + skill)
  local parry = t.parry > 0 and math.max(0, t.parry + x.parry / 15 + skill) or 0
  local hit = RR.SWING * (1 - reduction) * t.stance
  local value = (x.blockv + 0.05 * (base[4] + x.str)) * t.value
  local function Mean(extra)
    local left = 100 - math.min(100, miss + dodge + parry)
    local block = 0
    if t.value > 0 and x.shield then
      block = math.min(left, math.max(0, 5 + t.talentBlock + x.blockr / 5 + skill + extra))
    end
    left = left - block
    local crit = math.min(left, math.max(0, 5 - skill))
    left = left - crit
    local crush = math.min(left, 15)
    left = left - crush
    return (block * math.max(0, hit - value) + crit * 2 * hit + crush * 1.5 * hit + left * hit) / 100
  end
  local mean = Mean(t.block) * t.uptime + Mean(0) * (1 - t.uptime)
  return math.max(0, health) / math.max(mean, 1), { health = health, armor = armor, reduction = reduction * 100, dodge = dodge,
    parry = parry, defense = 300 + x.def + (anticipation or t.anticipation), swing = mean }
end

-- The survivability limit of the score, 0-100
local nothing = {}
for _, stat in ipairs(STATS) do nothing[stat] = 0 end
function RR.Limit(p, x, anticipation)
  if p.tank then return math.min(100, 75 * RR.Survival(p.tank, x, anticipation) / p.survival) end
  local low = RR.Health(p.class, nothing)
  return math.min(100, 50 + 50 * math.max(0, RR.Health(p.class, x) - low) / (p.survival - low))
end

function RR.Label(score)
  local label = 1
  for _, cut in ipairs(RR.CUTS) do
    if score >= cut then label = label + 1 end
  end
  return label
end

-- Whole points for display. Allow half a tenth for the precision of the anchors.
function RR.Shown(score) return math.floor(score + 0.05) end

-- What a reference kit's slots are worth to the profile, and the best reference piece per slot
local refs = {}
local function Ref(name)
  local ref = refs[name]
  if ref then return ref end
  local p = DATA.profiles[name]
  ref = { pre = {}, kits = {}, best = {}, share = {}, offence = 0, mana = 0, health = 0, survival = 0 }
  local function Worth(slot, piece) return Points(p, RR.Total(p, { [slot] = piece }), p.w) end
  local total, best = 0, {}
  for tier, kits in ipairs({ p.pre, p.raid }) do
    for i, kit in ipairs(kits) do
      local pieces = RefKit(kit)
      if tier == 1 then ref.pre[i] = pieces end
      ref.kits[#ref.kits + 1] = pieces
      for _, slot in ipairs(SLOTS) do
        local piece = pieces[slot]
        if piece then
          local worth = Worth(slot, piece)
          if tier == 1 and i == 1 then
            ref.share[slot] = worth
            total = total + worth
          end
          if not best[slot] or worth > best[slot] then ref.best[slot], best[slot] = piece, worth end
        end
      end
    end
  end
  for slot, worth in pairs(ref.share) do ref.share[slot] = worth / total end
  ref.kits[#ref.kits + 1] = ref.best
  for _, pieces in ipairs(ref.pre) do
    local x = RR.Total(p, pieces)
    local parts = RR.Parts(p, x)
    for key, v in pairs(parts) do ref[key] = ref[key] + v / #ref.pre end
  end
  refs[name] = ref
  return ref
end
RR.Ref = Ref

local MANA = { "int", "spi", "mp5" }
-- The categories' raw values of totals x
function RR.Parts(p, x, talents)
  local hit, anticipation = talents and talents.hit, talents and talents.anticipation
  local parts = { health = RR.Health(p.class, x) }
  if p.tank then
    parts.survival = RR.Survival(p.tank, x, anticipation)
    parts.offence = Points(p, x, p.threat, hit)
  elseif p.role == "heal" then
    parts.mana = 0
    for _, stat in ipairs(MANA) do parts.mana = parts.mana + (p.w[stat] or 0) * x[stat] end
    parts.offence = Points(p, x, p.w, hit) - parts.mana
  else
    parts.offence = Points(p, x, p.w, hit)
  end
  return parts
end

-- Which slots count and what is known about them. input.worn: { [slot] = piece }, input.missing: { [slot] =
-- "empty" (seen empty on the own character) | "loading" | anything else (not known) }.
local function Sort(input)
  local worn, unknown, empty = input.worn, {}, {}
  local main = worn[MAIN]
  for _, slot in ipairs(SLOTS) do
    if not worn[slot] and not (slot == OFF and main and main.two) then
      if input.missing[slot] == "empty" then empty[#empty + 1] = slot else unknown[#unknown + 1] = slot end
    end
  end
  return unknown, empty
end

-- Check the complete result, including the other hand and any unique-equipped groups.
local function Fits(pieces, slot, piece)
  if slot == MAIN and piece.two and pieces[OFF] or slot == OFF and pieces[MAIN] and pieces[MAIN].two then return false end
  local group, count = DATA.limits[piece.id], 1
  if DATA.unique[piece.id] or group then
    for s, other in pairs(pieces) do
      if s ~= slot then
        if DATA.unique[piece.id] and other.id == piece.id then return false end
        if group and DATA.limits[other.id] == group then count = count + 1 end
      end
    end
  end
  return count <= (DATA.quantity[piece.id] or 1)
end
RR.Fits = Fits

local allowed
function RR.Usable(class, id)
  if not allowed then
    allowed = {}
    for _, group in ipairs(DATA.restricted) do
      for _, item in ipairs(group.ids) do allowed[item] = group.classes end
    end
  end
  return not allowed[id] or allowed[id][class] == true
end

local function Compatible(slot, piece, enchant, class)
  local key = EnchantKey(slot, enchant)
  if class and DATA.enchantClasses[key] and not DATA.enchantClasses[key][class] then return false end
  if not DATA.enchants[key] then return false end
  local shape = DATA.shape[key]
  if (shape == 2) ~= (piece.shield == true) or (shape == 5) ~= (piece.held == true) then return false end
  if shape == 1 and not piece.two or shape == 4 and not DATA.staff[piece.id] then return false end
  return slot ~= RANGED or DATA.scope[piece.id] == true
end
RR.Compatible = Compatible

local filled, trial = {}, {} -- used again for every member with unknown slots

-- The score of input for the profile called name:
--   { profile, low, high, label (nil when low and high disagree), enough, points, gear, limit, limited, unknown,
--     empty, x (the totals) }
-- low counts unknown slots as empty, high as the reference kit's items that help most. Without unknown slots they are equal.
-- enough is false when the known slots carry less than half of the reference kit's value: no score then.
function RR.Score(name, input)
  local p = DATA.profiles[name]
  local hit, anticipation = input.hitTalent, input.anticipation
  local unknown, empty = Sort(input)
  local x = RR.Total(p, input.worn)
  local points = Points(p, x, p.w, hit)
  local gear, limit = RR.Place(p.anchors, points), RR.Limit(p, x, anticipation)
  local r = { profile = name, x = x, points = points, gear = gear, limit = limit, limited = limit < gear,
    low = math.min(gear, limit), unknown = unknown, empty = empty, enough = true }
  r.high = r.low
  if #unknown > 0 then
    local ref, missing = Ref(name), 0
    for _, slot in ipairs(unknown) do missing = missing + math.max(0, ref.share[slot] or 0) end
    r.enough = 1 - missing >= RR.MIN_KNOWN
    -- each reference kit's pieces are tried, not only the best single ones: a set bonus or the hit cap can
    -- make a kit worth more than its parts
    for _, kit in ipairs(ref.kits) do
      for _, slot in ipairs(SLOTS) do filled[slot] = input.worn[slot] end
      local complete = true
      for _, slot in ipairs(unknown) do
        if kit[slot] and Fits(filled, slot, kit[slot]) then
          filled[slot] = kit[slot]
        elseif not (slot == OFF and filled[MAIN] and filled[MAIN].two) then
          complete = false
        end
      end
      if complete then r.covered = true end
      local y = RR.Total(p, filled, trial)
      r.high = math.max(r.high, math.min(RR.Place(p.anchors, Points(p, y, p.w, hit)), RR.Limit(p, y, anticipation)))
    end
  end
  if #unknown > 0 and not r.covered then
    r.minimum, r.high = true, r.low
    return r
  end
  local label = RR.Label(r.low)
  if r.enough and label == RR.Label(r.high) then r.label = label end
  return r
end

-- The profiles a member can be scored with. chosen: a role picked by hand, trees: points per talent tree.
-- Returns the names and how they were found: "chosen", "talents", "guess" (no usable talents).
local byClass
function RR.Profiles(class)
  if not byClass then
    byClass = {}
    for _, name in ipairs(DATA.order) do
      local p = DATA.profiles[name]
      byClass[p.class] = byClass[p.class] or {}
      table.insert(byClass[p.class], name)
    end
  end
  return byClass[class] or {}
end

function RR.Candidates(class, trees, chosen)
  local all = RR.Profiles(class)
  if type(chosen) == "string" and DATA.profiles[chosen] and DATA.profiles[chosen].class == class then
    return { chosen }, "chosen"
  end
  if type(trees) == "table" then
    local top, list, tied = 0, {}, 0
    for i = 1, 3 do top = math.max(top, type(trees[i]) == "number" and trees[i] or 0) end
    if top >= ns.Talents.MIN_POINTS then
      for i = 1, 3 do
        if trees[i] == top then tied = tied + 1 end
      end
      for _, name in ipairs(all) do
        if trees[DATA.profiles[name].tree] == top then list[#list + 1] = name end
      end
      if tied == 1 then return list, "talents" end
      return list, "guess"
    end
  end
  return all, "guess"
end

-- The best of the member's possible profiles, and all scores when there was a choice
function RR.Best(names, input)
  local best
  for _, name in ipairs(names) do
    local r = RR.Score(name, input)
    if not best or r.low > best.low then best = r end
  end
  return best
end

-- Confidence 3 high, 2 medium, 1 low, and the reasons that lower it ({ { code, level, value } }). It never
-- changes the score. ctx: { age = seconds, basis = Candidates' second value, talents = whether hit talents and
-- Anticipation were read, choices = number of profiles compared }
function RR.Confidence(r, ctx)
  local p, level, why = DATA.profiles[r.profile], 3, {}
  local function Lower(to, code, value)
    level = math.min(level, to)
    why[#why + 1] = { code = code, level = to, value = value }
  end
  if p.failed then Lower(1, "failed") end
  if p.source == "judgement" then Lower(1, "judgement") elseif p.source == "measured" then Lower(2, "measured") end
  if ctx.basis == "guess" then Lower(1, "guess") elseif (ctx.choices or 1) > 1 then Lower(2, "choice") end
  if #r.unknown > 2 then Lower(1, "unknown", #r.unknown) elseif #r.unknown > 0 then Lower(2, "unknown", #r.unknown) end
  if ctx.age and ctx.age > RR.OLD then Lower(1, "age") elseif not ctx.age or ctx.age > RR.FRESH then Lower(2, "age") end
  if not ctx.talents and (p.class == "HUNTER" or p.hitTalent > 0 or p.tank and TANKS[p.tank].anticipation > 0) then Lower(2, "talents") end
  if ctx.unscored and ctx.unscored > 0 then Lower(ctx.unscored > 2 and 1 or 2, "effects", ctx.unscored) end
  return level, why
end

-- The worn pieces whose effect (item or enchant) has no measured value for the profile: { { slot, enchant } }
-- Keep sets with an unpriced proc or conditional bonus intact. Where the
-- database gives no effect threshold, err on the side of keeping the pair.
local function UnknownSet(set, count)
  if not set or count < 2 then return false end
  if set == 143 or set == 41 then return false end
  if set >= 2098 and set <= 2115 then return count >= 3 end
  if set == 1778 or set >= 1667 and set <= 1681 then return count >= 4 end
  return true
end

function RR.Unscored(name, input)
  local p, list, counts, seen = DATA.profiles[name], {}, {}, {}
  for _, piece in pairs(input.worn) do
    local set = SetOf(piece.id)
    if set and not seen[piece.id] then
      counts[set], seen[piece.id] = (counts[set] or 0) + 1, true
    end
  end
  for _, slot in ipairs(SLOTS) do
    local piece = input.worn[slot]
    if piece then
      local set = SetOf(piece.id)
      local effect = DATA.special[piece.id] and not p.effects[piece.id] or UnknownSet(set, counts[set])
      local key = EnchantKey(slot, piece.e)
      local stats = DATA.enchants[key]
      local enchant = piece.e ~= 0 and (not stats or not next(stats) or DATA.proc[key]) and not p.enchantEffects[key]
      if effect or enchant then list[#list + 1] = { slot = slot, enchant = enchant and piece.e or nil } end
    end
  end
  return list
end

-- Worn slots without an enchant although the profile gains from one, and how many could have one
function RR.Unenchanted(name, input)
  local p, list, can = DATA.profiles[name], {}, 0
  for _, slot in ipairs(SLOTS) do
    local piece = input.worn[slot]
    local eligible
    for _, enchant in ipairs(p.enchants[slot] or {}) do
      if piece and Compatible(slot, piece, enchant, p.class) then eligible = true break end
    end
    if eligible then
      can = can + 1
      if piece.e == 0 then list[#list + 1] = slot end
    end
  end
  return list, can
end

-- The category bars: percent of the pre-raid reference kit. They explain the score and are not added into it.
-- { { key = "offence"|"threat"|"healing"|"survival"|"health"|"hit"|"enchants"|"mana", percent, have, want } }
function RR.Categories(r, input)
  local name = r.profile
  local p, ref, list = DATA.profiles[name], Ref(name), {}
  local parts = RR.Parts(p, r.x, { hit = input.hitTalent, anticipation = input.anticipation })
  local function Add(key, have, want) list[#list + 1] = { key = key, percent = want > 0 and 100 * have / want or 100,
    have = have, want = want } end
  Add(p.tank and "threat" or p.role == "heal" and "healing" or "offence", parts.offence, ref.offence)
  if p.tank then Add("survival", parts.survival, ref.survival) else Add("health", parts.health, ref.health) end
  if p.role == "heal" then Add("mana", parts.mana, ref.mana) end
  local room = HitRoom(p, input.hitTalent)
  if room > 0 and (p.w.hit or 0) > 0 then Add("hit", math.min(r.x.hit, room), room) end
  local bare, can = RR.Unenchanted(name, input)
  if can > 0 then Add("enchants", can - #bare, can) end
  return list
end

-- pieces with one change made; nil when the change makes no sense
local function Changed(p, pieces, slot, piece)
  local new = {}
  for s, worn in pairs(pieces) do new[s] = worn end
  new[slot] = piece
  if slot == MAIN and piece.two then new[OFF] = nil end
  if not Fits(new, slot, piece) then return nil end
  return new
end

-- The changes that raise the score most, picked one at a time and scored again after each, so gains do not
-- overlap: { { kind = "enchant"|"item", slot, id, enchant, key, gain (score points), points } }. Candidates: a
-- missing or weaker enchant, and the published pre-raid kits' items. Not offered: slots whose item is not
-- known, and replacing an item whose effect nobody measured.
function RR.Improvements(r, input)
  local name = r.profile
  local p, ref, list = DATA.profiles[name], Ref(name), {}
  local pieces, blocked = input.worn, {}
  for _, slot in ipairs(r.unknown) do blocked[slot] = true end
  local used = {}
  for _, entry in ipairs(RR.Unscored(name, input)) do
    blocked[entry.slot] = true
  end
  local hit, anticipation = input.hitTalent, input.anticipation
  local function Value(set)
    local x = RR.Total(p, set)
    local points = Points(p, x, p.w, hit)
    return math.min(RR.Place(p.anchors, points), RR.Limit(p, x, anticipation)), points
  end
  local score, points = Value(pieces)
  for _ = 1, RR.TOP do
    local best
    local function Try(kind, slot, piece, partner)
      if used[slot] or blocked[slot] or not RR.Usable(p.class, piece.id) then return end
      if slot == MAIN and (piece.two or partner) and (blocked[OFF] or used[OFF]) then return end
      if slot == OFF and not pieces[MAIN] then return end
      if partner then
        local item = DATA.items[partner.key]
        if item.craft or item.faction or item.nosource or item.suffix then return end
      end
      local new = Changed(p, pieces, slot, piece)
      if new and partner then new = Changed(p, new, OFF, partner) end
      if not new then return end
      for _, unknown in ipairs(RR.Unscored(name, { worn = new })) do
        if not blocked[unknown.slot] then return end
      end
      local after, sum = Value(new)
      if after > score + 0.05 and (not best or after > best.after or after == best.after and sum > best.sum) then
        best = { kind = kind, slot = slot, piece = piece, partner = partner, after = after, sum = sum, new = new }
      end
    end
    for _, slot in ipairs(SLOTS) do
      local worn = pieces[slot]
      if worn and p.enchants[slot] and not blocked[slot] and (slot ~= OFF or worn.shield or worn.dps > 0) then
        for _, enchant in ipairs(p.enchants[slot]) do
          if enchant ~= worn.e and Compatible(slot, worn, enchant, p.class) then
            Try("enchant", slot, { id = worn.id, e = enchant, s = worn.s, dps = worn.dps, two = worn.two,
              shield = worn.shield, held = worn.held, key = worn.key, stored = worn.stored })
          end
        end
      end
      if not blocked[slot] then
        for _, kit in ipairs(ref.pre) do
          local piece = kit[slot]
          -- a ring or trinket of the kit fits either of its two slots
          local twin = slot == 11 and kit[12] or slot == 12 and kit[11] or slot == 13 and kit[14] or slot == 14 and kit[13]
          for _, offer in ipairs({ piece or false, twin or false }) do
            if offer and not DATA.items[offer.key].faction and not DATA.items[offer.key].suffix and not DATA.items[offer.key].nosource and not DATA.items[offer.key].craft
              and (not worn or worn.id ~= offer.id) then
              -- one hand for a two-hander: only together with the kit's off hand
              local partner = slot == MAIN and worn and worn.two and not offer.two and not blocked[OFF] and kit[OFF] or nil
              -- New items arrive unenchanted. A staff swap also loses the old off hand.
              if not (slot == MAIN and worn and worn.two and not offer.two and not partner) then
                Try("item", slot, RefPiece(offer.key, 0), partner and RefPiece(partner.key, 0))
              end
            end
          end
        end
      end
    end
    if not best then break end
    list[#list + 1] = { kind = best.kind, slot = best.slot, id = best.piece.id, key = best.piece.key, stored = best.piece.stored,
      enchant = best.kind == "enchant" and best.piece.e or nil, with = best.partner and best.partner.id or nil,
      gain = best.after - score, points = best.sum - points }
    if best.kind == "enchant" then used[best.slot] = true end
    pieces, score, points = best.new, best.after, best.sum
  end
  return list, score
end

-- What is missing, worst first: { { code = "shield"|"empty"|"survival"|"health"|"hit"|"enchant"|"unknown", slot,
-- have, want } }
function RR.Deficiencies(r, input)
  local p, list = DATA.profiles[r.profile], {}
  local function Add(code, slot, have, want) list[#list + 1] = { code = code, slot = slot, have = have, want = want } end
  local off = input.worn[OFF]
  if p.weapons == "shield" and p.tank and not r.x.shield and (off or input.missing[OFF] == "empty"
    or input.worn[MAIN] and input.worn[MAIN].two) then Add("shield", OFF) end
  for _, slot in ipairs(r.empty) do Add("empty", slot) end
  if #r.unknown == 0 and r.limited then Add(p.tank and "survival" or "health", nil, r.limit, r.gear) end
  local room = HitRoom(p, input.hitTalent)
  if #r.unknown == 0 and (p.w.hit or 0) > 0 and r.x.hit < room then Add("hit", nil, r.x.hit, room) end
  for _, slot in ipairs((RR.Unenchanted(r.profile, input))) do Add("enchant", slot) end
  for _, slot in ipairs(r.unknown) do Add("unknown", slot) end
  return list
end
