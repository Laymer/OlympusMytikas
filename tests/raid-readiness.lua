-- Raid readiness: the pure model (Core/RaidReadiness.lua) against the Python model's numbers, its rules, and the
-- game side (Game/RaidReadiness.lua) with a made-up guild. Synthetic characters only.
local ns = {}
local function Load(path) assert(loadfile("Mytikas/Guild/" .. path))("Mytikas", ns) end
Load("Core/Names.lua")
Load("Core/Stats.lua")
Load("Core/Gear.lua")
Load("Core/StatWeights.lua")
Load("Core/Upgrades.lua")
Load("Core/Talents.lua")
Load("Core/RaidProfiles.lua")
Load("Core/RaidReadiness.lua")
local RR, DATA = ns.RaidReadiness, ns.RaidProfiles
local FIX = assert(loadfile("tests/raid-readiness-data.lua"))()

local checks = 0
local function ok(value, text)
  checks = checks + 1
  if not value then error(text or "check failed", 2) end
end
local function near(a, b, text, slack)
  ok(type(a) == "number" and math.abs(a - b) <= (slack or 1e-4), ("%s: %s, expected %s"):format(text or "value", tostring(a), tostring(b)))
end

-- A piece as the client describes it: fixture items by their stats, reference items from the data file
local SCHOOL = { rFire = 2, rNature = 3, rFrost = 4, rShadow = 5, rArcane = 6 }
local CLIENT = {}
for key, stats in pairs(RR.KEYS) do if #stats == 1 then CLIENT[stats[1]] = key .. (key:find("^ITEM") and "_SHORT" or "") end end
local LOC = { "HEAD", "NECK", "SHOULDER", "CLOAK", "CHEST", "WRIST", "HAND", "WAIST", "LEGS", "FEET", "FINGER", "TRINKET" }
local function RefRaw(key)
  local item = DATA.items[key]
  local raw = {}
  for stat, v in pairs(item.s) do
    if CLIENT[stat] and stat ~= "barmor" and not (item.shield and stat == "blockv") then raw[CLIENT[stat]] = v end
  end
  raw.ITEM_MOD_ATTACK_POWER_SHORT = item.s.ap -- counts for melee and ranged
  raw.ITEM_MOD_RANGED_ATTACK_POWER_SHORT = item.s.rap and item.s.rap - (item.s.ap or 0) or nil
  local armor = (item.s.armor or 0) + (item.s.barmor or 0)
  if armor > 0 then raw.RESISTANCE0_NAME = armor end
  if item.dps then raw.ITEM_MOD_DAMAGE_PER_SECOND_SHORT = item.dps end
  local loc = item.shield and "SHIELD" or item.two and "2HWEAPON" or item.held and "HOLDABLE" or LOC[item.kind] or item.kind == 13 and "WEAPON"
    or item.dps and "RANGED" or "RELIC"
  return item.id, "INVTYPE_" .. loc, raw
end
local function Piece(key, enchant)
  local id, loc, raw
  if DATA.items[key] then id, loc, raw = RefRaw(key) else id, loc, raw = unpack(FIX.items[key]) end
  return assert(RR.Piece(id, enchant, raw, loc), "piece " .. tostring(key))
end
local function Input(kit)
  local input = { worn = {}, missing = {} }
  for slot, entry in pairs(kit) do input.worn[slot] = Piece(entry[1], entry[2]) end
  for _, slot in ipairs(RR.SLOTS) do if not input.worn[slot] then input.missing[slot] = "empty" end end
  return input
end
local function Copy(input)
  local new = { worn = {}, missing = {}, hitTalent = input.hitTalent, anticipation = input.anticipation }
  for k, v in pairs(input.worn) do new.worn[k] = v end
  for k, v in pairs(input.missing) do new.missing[k] = v end
  return new
end

-- 1. Same numbers as the Python model, for every profile's reference and sampled kits
local seen = {}
for _, row in ipairs(FIX.kits) do
  local name, tier, points, gear, limit, worn = unpack(row)
  local r = RR.Score(name, Input(worn))
  local what = name .. " " .. tier
  near(r.points, points, what .. " points", 1e-3)
  near(r.gear, gear, what .. " gear")
  near(r.limit, limit, what .. " limit")
  near(r.low, math.min(gear, limit), what .. " score")
  ok(r.low == r.high and r.label == RR.Label(r.low), what .. " label")
  seen[name] = true
end
local profiles = 0
for name, p in pairs(DATA.profiles) do
  profiles = profiles + 1
  ok(seen[name], name .. " has a fixture")
  ok(#p.anchors == 4 and p.survival > 0, name .. " calibrated")
  for i = 2, 4 do ok(p.anchors[i] >= 1.08 * p.anchors[i - 1], name .. " anchors apart") end
  for stat, w in pairs(p.w) do ok(w >= 0, name .. " weight of " .. stat) end
  ok((p.w.hitOver or 0) <= (p.w.hit or 0), name .. " hit past the cap is worth no more")
  for _, tiers in ipairs({ p.pre, p.raid }) do
    ok(#tiers > 0, name .. " has reference kits")
    for _, kit in ipairs(tiers) do for _, entry in pairs(kit) do ok(DATA.items[entry[1]], name .. " item " .. entry[1]) end end
  end
end
ok(profiles == 28 and #DATA.order == 28, "28 profiles")

-- 2. Rules that hold for every profile: bounds, the same answer every time, more never scores lower
local random = 7
local function Random(n) random = (random * 16807) % 2147483647 return random % n + 1 end
local STATS = { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_INTELLECT_SHORT",
  "ITEM_MOD_SPIRIT_SHORT", "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_CRIT_RATING_SHORT", "ITEM_MOD_HASTE_RATING_SHORT",
  "ITEM_MOD_EXPERTISE_RATING_SHORT", "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "ITEM_MOD_DODGE_RATING_SHORT",
  "ITEM_MOD_PARRY_RATING_SHORT", "ITEM_MOD_BLOCK_RATING_SHORT", "ITEM_MOD_BLOCK_VALUE_SHORT", "ITEM_MOD_ATTACK_POWER_SHORT",
  "ITEM_MOD_SPELL_POWER_SHORT", "ITEM_MOD_SPELL_HEALING_DONE_SHORT", "ITEM_MOD_MANA_REGENERATION_SHORT", "RESISTANCE0_NAME" }
for _, name in ipairs(DATA.order) do
  for _ = 1, 12 do
    local input = { worn = {}, missing = {} }
    for _, slot in ipairs(RR.SLOTS) do
      if Random(5) > 1 then
        input.worn[slot] = RR.Piece(1, 0, { [STATS[Random(#STATS)]] = Random(60), [STATS[Random(#STATS)]] = Random(60) }, "INVTYPE_HEAD")
      else
        input.missing[slot] = Random(2) == 1 and "empty" or "unknown"
      end
    end
    local r = RR.Score(name, input)
    ok(r.low >= 0 and r.low <= r.high and r.high <= 100 and r.low == r.low, name .. " in bounds")
    local again = RR.Score(name, input)
    ok(again.low == r.low and again.high == r.high and again.points == r.points, name .. " deterministic")
    local stat = STATS[Random(#STATS)]
    local slot = next(input.worn)
    local more = Copy(input)
    more.worn[slot] = { id = 1, e = 0, dps = 0, s = {} }
    for k, v in pairs(input.worn[slot].s) do more.worn[slot].s[k] = v end
    for _, k in ipairs(RR.KEYS[(stat:gsub("_SHORT$", ""))]) do more.worn[slot].s[k] = (more.worn[slot].s[k] or 0) + 25 end
    ok(RR.Score(name, more).low >= r.low - 1e-9, name .. ": more " .. stat .. " never scores lower")
  end
end
local nothing = RR.Score("MAGE_FIRE", { worn = {}, missing = {} })
ok(not nothing.enough and nothing.label == nil, "no known slot: no score")
ok(#nothing.unknown == #RR.SLOTS, "every slot unknown")
local naked = Input({})
ok(RR.Score("MAGE_FIRE", naked).low == 0, "seen naked: zero")

-- 3. Hit counts in full up to the cap, and the talent moves the cap
local function WithHit(name, hit, talent)
  local input = Input({})
  input.worn[2] = RR.Piece(1, 0, { ITEM_MOD_HIT_RATING_SHORT = hit }, "INVTYPE_NECK")
  input.hitTalent = talent
  return RR.Score(name, input).points
end
for _, name in ipairs({ "WARRIOR_ARMS", "MAGE_FIRE", "HUNTER_BM" }) do
  local p = DATA.profiles[name]
  local room = p.hitCap - p.hitTalent
  near(WithHit(name, room) - WithHit(name, room - 10), 10 * p.w.hit, name .. " below the cap")
  near(WithHit(name, room + 10) - WithHit(name, room), 10 * (p.w.hitOver or 0), name .. " above the cap")
end
ok(WithHit("MAGE_FIRE", 120, 0) > WithHit("MAGE_FIRE", 120, 60), "without the talent, hit from gear counts longer")

-- 4. Pieces: names with and without _SHORT are one stat, secrets of the format, nothing invented
local piece = RR.Piece(1, 0, { ITEM_MOD_STAMINA = 9, ITEM_MOD_STAMINA_SHORT = 9, ITEM_MOD_ATTACK_POWER_SHORT = 20,
  ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 5, ITEM_MOD_SPELL_POWER_SHORT = 7, ITEM_MOD_SPELL_HEALING_DONE_SHORT = 10,
  SOMETHING_NEW = 50, ITEM_MOD_AGILITY_SHORT = 0 / 0, ITEM_MOD_SPIRIT_SHORT = "12" }, "INVTYPE_HEAD")
ok(piece.s.sta == 9 and piece.s.ap == 20 and piece.s.rap == 25 and piece.s.sd == 7 and piece.s.heal == 17, "stat names")
ok(piece.s.agi == nil and piece.s.spi == nil, "not a number: ignored")
ok(RR.Piece(1, 0, {}, "INVTYPE_HEAD") == nil, "a helmet without any stats is not known")
ok(RR.Piece(1, 0, {}, "INVTYPE_TRINKET") == nil, "a trinket with unavailable stats is unknown")
ok(RR.Piece(1, 0, nil, "INVTYPE_HEAD") == nil, "no answer")
local bareID = next(DATA.bare)
ok(RR.Piece(bareID, 0, {}, "INVTYPE_HEAD") ~= nil, "an item known to have no plain stats")
local shieldID, block = next(DATA.block)
ok(RR.Piece(shieldID, 0, { ITEM_MOD_BLOCK_VALUE_SHORT = 3 }, "INVTYPE_SHIELD").s.blockv == block, "a shield's block value counts once")
local armorID, armor = next(DATA.armor)
local extra = RR.Piece(armorID, 0, { RESISTANCE0_NAME = armor[1] + armor[2] }, "INVTYPE_HEAD")
ok(extra.s.armor == armor[1] and extra.s.barmor == armor[2], "extra armor kept apart")

-- 5. An enchant counts once, sets by pieces, unknown enchants are named and not guessed
local p = DATA.profiles.WARRIOR_ARMS
local plain, enchanted = Input(p.pre[1]), Input(p.pre[1])
plain.worn[16] = Piece(p.pre[1][16][1], 0)
near(RR.Score("WARRIOR_ARMS", enchanted).points - RR.Score("WARRIOR_ARMS", plain).points, p.enchantEffects[190013], "Crusader once", 1e-6)
local odd = Copy(plain)
odd.worn[16] = Piece(p.pre[1][16][1], 999999)
ok(RR.Score("WARRIOR_ARMS", odd).points == RR.Score("WARRIOR_ARMS", plain).points, "an unknown enchant adds nothing")
local named = false
for _, entry in ipairs(RR.Unscored("WARRIOR_ARMS", odd)) do named = named or entry.enchant == 999999 end
ok(named, "and is named as not scored")
local setID, set = next(DATA.sets)
for id, candidate in pairs(DATA.sets) do if id == 143 then setID, set = id, candidate end end
ok(setID == 143, "Devilsaur is known")
local two, one = { [7] = { id = set.items[1], e = 0, s = {}, dps = 0 }, [10] = { id = set.items[2], e = 0, s = {}, dps = 0 } }, {}
one[7] = two[7]
ok(RR.Total(p, one).hit == 0 and RR.Total(p, two).hit == 20, "two pieces: 2% hit")

-- 6. Item level says little: a caster's raid gear does not prepare a warrior
local wrong = Input(DATA.profiles.MAGE_FIRE.raid[1])
ok(RR.Score("WARRIOR_ARMS", wrong).low < RR.CUTS[2], "high item level with the wrong stats is not prepared")
ok(RR.Score("WARRIOR_ARMS", wrong).low < RR.Score("WARRIOR_ARMS", Input(p.pre[1])).low - 25,
  "and far below a pre-raid kit of lower item level")
ok(RR.Score("MAGE_FIRE", wrong).label >= 3, "the same gear on its own class is prepared")

-- 7. A Human Protection Warrior with a shield and 5/5 Anticipation: defense and threat, looked at apart
local tank = Input(DATA.profiles.WARRIOR_PROT.pre[1])
tank.anticipation = 20
local with = RR.Score("WARRIOR_PROT", tank)
local swings, facts = RR.Survival("WARRIOR", with.x, 20)
ok(with.x.shield and with.label and with.label >= 3, "a published pre-raid shield kit is prepared")
ok(facts.defense == 320 + with.x.def, "defense: 300 + 20 from Anticipation + gear")
local untalented = Copy(tank)
untalented.anticipation = 0
local without = RR.Survival("WARRIOR", with.x, 0)
ok(without < swings, "without Anticipation the same gear survives less")
near(RR.Points(DATA.profiles.WARRIOR_PROT, with.x, DATA.profiles.WARRIOR_PROT.threat),
  RR.Points(DATA.profiles.WARRIOR_PROT, RR.Score("WARRIOR_PROT", untalented).x, DATA.profiles.WARRIOR_PROT.threat),
  "Anticipation does not change threat")
local shieldless = Copy(tank)
shieldless.worn[17], shieldless.missing[17] = nil, "empty"
local open = RR.Score("WARRIOR_PROT", shieldless)
ok(RR.Survival("WARRIOR", open.x, 20) < 0.85 * swings and open.low < with.low, "without the shield both fall")
ok(RR.Deficiencies(open, shieldless)[1].code == "shield", "the missing shield is named first")
local bareArm = {}
for k, v in pairs(with.x) do bareArm[k] = v end
bareArm.shield = false
ok(RR.Survival("WARRIOR", bareArm, 20) < swings, "block rating and block value do nothing without a shield")
local cats = {}
for _, c in ipairs(RR.Categories(with, tank)) do cats[c.key] = c end
ok(cats.survival and cats.threat and cats.survival.percent > 100 and cats.threat.percent < 100,
  "the balanced kit: more survival, less threat than the reference average")
local offensive = Input(DATA.profiles.WARRIOR_PROT.pre[2])
offensive.anticipation = 20
local fast = {}
for _, c in ipairs(RR.Categories(RR.Score("WARRIOR_PROT", offensive), offensive)) do fast[c.key] = c end
ok(fast.threat.percent > cats.threat.percent and fast.survival.percent < cats.survival.percent, "the offensive kit: the reverse")

-- 8. Weapons: a two-hander leaves no off hand to miss; one hand does
local arms = Input(p.pre[1])
arms.missing[17] = "unknown"
ok(#RR.Score("WARRIOR_ARMS", arms).unknown == 0, "two-hander: the off hand does not count")
local fury = Input(DATA.profiles.WARRIOR_FURY.pre[1])
fury.worn[17], fury.missing[17] = nil, "unknown"
local half = RR.Score("WARRIOR_FURY", fury)
ok(#half.unknown == 1 and half.unknown[1] == 17 and half.high > half.low, "dual wield: an unknown off hand widens the score")
fury.missing[17] = "empty"
local gone = RR.Score("WARRIOR_FURY", fury)
ok(#gone.unknown == 0 and gone.empty[1] == 17 and gone.low == gone.high and gone.low == half.low, "seen empty: a fact")

-- 9. Unknown slots: a range around the truth, a label only when both ends agree
for _, name in ipairs(DATA.order) do
  local full = Input(DATA.profiles[name].pre[1])
  local truth = RR.Score(name, full)
  for _, slot in ipairs({ 1, 13, 16 }) do
    local part = Copy(full)
    if part.worn[slot] then
      part.worn[slot], part.missing[slot] = nil, "loading"
      local r = RR.Score(name, part)
      ok(r.low <= truth.low + 1e-9 and r.high >= truth.low - 1e-9, name .. " range holds the truth, slot " .. slot)
      ok((r.label ~= nil) == (r.enough and RR.Label(r.low) == RR.Label(r.high)), name .. " label only when sure")
    end
  end
end

-- 10. Confidence lowers for reasons and never touches the score
local sure = RR.Score("WARRIOR_ARMS", Input(p.pre[1]))
local before = sure.low
local level, why = RR.Confidence(sure, { age = 60, basis = "talents", talents = true, choices = 1, unscored = 0 })
ok(level == (p.failed and 1 or 3) and #why == (p.failed and 1 or 0), "everything known: high")
level = RR.Confidence(sure, { age = 10 * 86400, basis = "talents", talents = true, choices = 1 })
ok(level <= 2, "ten days old: at most medium")
level, why = RR.Confidence(sure, { age = 40 * 86400, basis = "guess", talents = true, choices = 3 })
ok(level == 1 and #why >= 2, "old and guessed: low, with both reasons")
ok(RR.Confidence(sure, { age = 40 * 86400, basis = "talents", talents = true, choices = 1 }) == 1, "forty days old: low")
ok(RR.Shown(62.49) == 62 and RR.Shown(87.999) == 88 and RR.Shown(75) == 75 and RR.Label(62.49) == 2 and RR.Label(62.5) == 3,
  "shown rounded down, labels by the exact score")
level = RR.Confidence(sure, { basis = "talents", talents = true, choices = 1 })
ok(level <= 2, "no time known: not high")
ok(RR.Confidence(RR.Score("PRIEST_HOLY", Input(DATA.profiles.PRIEST_HOLY.pre[1])), { age = 60, basis = "chosen", talents = true }) == 1,
  "healers are judgement: low")
ok(sure.low == before, "the score stays")
local recent = RR.Score("ROGUE_ASN", Input(DATA.profiles.ROGUE_ASN.pre[1]))
ok(RR.Confidence(recent, { age = 40 * 86400, basis = "talents", talents = true }) == 1, "old unflagged spec")

-- 11. Which profile: a hand-picked role of the own class, the talents, else a marked guess
local names, basis = RR.Candidates("WARRIOR", { 5, 3, 43 }, nil)
ok(#names == 1 and names[1] == "WARRIOR_PROT" and basis == "talents", "by talents")
names, basis = RR.Candidates("DRUID", { 0, 40, 11 }, nil)
ok(#names == 2 and basis == "talents", "feral: cat and bear")
names, basis = RR.Candidates("DRUID", { 0, 40, 11 }, "DRUID_BEAR")
ok(#names == 1 and names[1] == "DRUID_BEAR" and basis == "chosen", "chosen")
names, basis = RR.Candidates("WARRIOR", { 5, 3, 43 }, "MAGE_FIRE")
ok(names[1] == "WARRIOR_PROT" and basis == "talents", "another class's role is ignored")
names, basis = RR.Candidates("WARRIOR", nil, nil)
ok(#names == 3 and basis == "guess", "no talents: guessed from all")
names, basis = RR.Candidates("WARRIOR", { 20, 20, 11 }, nil)
ok(#names == 2 and basis == "guess", "a tie is a guess")
ok(#RR.Candidates("WARRIOR", { "x", {}, false }, {}) == 3, "malformed talents")
ok(#RR.Candidates("DEATHKNIGHT", nil, nil) == 0, "an unknown class has none")
ok(RR.Best(RR.Profiles("WARRIOR"), tank).profile == "WARRIOR_PROT", "a tank's gear is recognised")

-- 12. Improvements: real gains, added up one after the other, nothing worn twice, unknowns left alone
for _, row in ipairs(FIX.kits) do
  local name, tier, _, _, _, worn = unpack(row)
  local input = Input(worn)
  local r = RR.Score(name, input)
  local list, after = RR.Improvements(r, input)
  local sum = r.low
  ok(#list <= 3, "at most three")
  for _, entry in ipairs(list) do
    ok(entry.gain > 0, name .. " gains")
    ok(entry.kind == "enchant" or entry.id ~= (input.worn[entry.slot] or {}).id, name .. " offers something new")
    sum = sum + entry.gain
  end
  near(sum, after, name .. " " .. tier .. " gains add up")
  ok(after <= 100, name .. " stays in bounds")
end
local mystery = Input(p.pre[1])
local special = nil
for id in pairs(DATA.special) do if not p.effects[id] then special = id break end end
mystery.worn[13] = RR.Piece(special, 0, { ITEM_MOD_STAMINA_SHORT = 2 }, "INVTYPE_TRINKET")
mystery.worn[1], mystery.missing[1] = nil, "unknown"
local r = RR.Score("WARRIOR_ARMS", mystery)
for _, entry in ipairs((RR.Improvements(r, mystery))) do
  ok(entry.slot ~= 13, "an item with an effect nobody measured is never called weak")
  ok(entry.slot ~= 1, "nothing is offered for a slot that is not known")
end
ok(#RR.Unenchanted("WARRIOR_ARMS", plain) == #RR.Unenchanted("WARRIOR_ARMS", enchanted) + 1, "a missing enchant is listed")

-- Revision 2. Pinned mechanics, missing references and legal upgrade paths.
ok(DATA.revision == 2 and DATA.profiles.WARRIOR_PROT.failed and DATA.profiles.DRUID_BEAR.failed, "failed validation is visible")
ok(DATA.profiles.ROGUE_ASN.hitTalent == 30 and DATA.profiles.ROGUE_COMBAT.hitTalent == 30
  and DATA.profiles.ROGUE_SUB.hitTalent == 20, "Precision ranks from the simulated builds")
ok(DATA.profiles.SHAMAN_ENH.weapons == "2h" and DATA.profiles.SHAMAN_ENH.pre[1][17] == nil, "no dual-wield Enhancement")
ok(DATA.sets[2102][4].ap == 24 and DATA.sets[2098][4].sd == 14 and DATA.sets[492][3].def == 15,
  "class and multiple-effect set bonuses")
local bear = DATA.profiles.DRUID_BEAR
near(bear.w.barmor, bear.w.armor, "bear bonus armor weight")
near(DATA.profiles.WARRIOR_PROT.w.barmor, 0.07, "Protection armor weight")
local x = RR.Total(bear, {})
x.barmor, x.armorx = 100, 30
local _, armorFacts = RR.Survival("DRUID", x)
near(armorFacts.armor, 610, "bear multiplies bonus armor, leaves unmodified armor alone")
near(with.points, 1136, "Human Warrior balanced points", 0.1)
near(facts.armor, 6520, "Human Warrior armor")
near(facts.defense, 338, "Human Warrior defense with five ranks")
near(swings, 3.95, "Human Warrior survival", 0.01)
ok(RR.Shown(with.low) == 78 and RR.Shown(open.low) == 49, "shield comparison")
local minimum = Input(DATA.profiles.MAGE_FIRE.pre[1])
minimum.worn[16] = RR.Piece(1, 0, { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 20 }, "INVTYPE_WEAPON")
minimum.missing[17] = "unknown"
local floor = RR.Score("MAGE_FIRE", minimum)
ok(floor.minimum and floor.enough and not floor.label and floor.high == floor.low, "no off-hand reference gives an incomplete minimum")
for _, gap in ipairs(RR.Deficiencies(floor, minimum)) do
  ok(gap.code ~= "hit" and gap.code ~= "health" and gap.code ~= "survival", "no speculative gaps")
end
local _, hunterWhy = RR.Confidence(RR.Score("HUNTER_BM", Input(DATA.profiles.HUNTER_BM.pre[1])),
  { age = 1, talents = false })
ok(hunterWhy[#hunterWhy].code == "talents", "hunter with assumed zero hit")
local structural = { RESISTANCE0_NAME = 57, ITEM_MOD_STAMINA_SHORT = 10 }
ok(not RR.Piece(10504, 0, structural, "INVTYPE_HEAD"), "base stats alone cannot resolve a Green Lens")
ok(not RR.Piece(10504, 0, { RESISTANCE0_NAME = 57 }, "INVTYPE_HEAD"), "armor does not resolve random items")
ok(not RR.Piece(11684, 0, { ITEM_MOD_STAMINA_SHORT = 9 }, "INVTYPE_WEAPON"), "missing weapon DPS")
ok(not RR.Compatible(16, tank.worn[16], 2618), "two-handed enchant cannot move to Ironfoe")
ok(not RR.Compatible(17, tank.worn[17], 1900), "weapon enchant cannot move to a shield")
ok(not RR.Usable("MAGE", 11684), "a mage cannot use a mace")
ok(not RR.Usable("PRIEST", 18717), "a priest cannot use a two-handed mace")
ok(not RR.Compatible(18, { id = 13938, dps = 60 }, 664), "a scope cannot go on a wand")
local unique = { id = 13965 }
ok(not RR.Fits({ [13] = unique }, 14, unique), "unique trinket")
ok(not RR.Fits({ [16] = arms.worn[16] }, 17, tank.worn[17]), "off hand occupied by staff")
local grouped = {}
for id, group in pairs(DATA.limits) do
  if DATA.quantity[id] == 2 then
    grouped[group] = grouped[group] or {}
    table.insert(grouped[group], id)
  end
end
for _, ids in pairs(grouped) do
  if #ids >= 3 then
    local pieces = { [1] = { id = ids[1] } }
    ok(RR.Fits(pieces, 2, { id = ids[2] }), "category allows two")
    pieces[2] = { id = ids[2] }
    ok(not RR.Fits(pieces, 3, { id = ids[3] }), "category disallows three")
    break
  end
end
local unpriced = Input({})
unpriced.worn[13] = RR.Piece(special, 999999, { ITEM_MOD_STAMINA_SHORT = 1 }, "INVTYPE_TRINKET")
ok(#RR.Unscored("WARRIOR_ARMS", unpriced) == 1, "one slot with two unknown effects counted once")
-- Apply every step independently from the displayed IDs. No implicit enchant transfer.
for _, row in ipairs(FIX.kits) do
  local name, input = row[1], Input(row[6])
  local initial = RR.Score(name, input)
  local steps = RR.Improvements(initial, input)
  local before = initial.low
  for _, step in ipairs(steps) do
    local slot = step.slot
    if step.kind == "item" then
      input.worn[slot] = Piece(step.key, 0)
      if slot == 16 and input.worn[slot].two then input.worn[17] = nil end
      if step.with then input.worn[17] = Piece(step.with, 0) end
    else
      ok(RR.Compatible(slot, input.worn[slot], step.enchant, DATA.profiles[name].class), "compatible enchant")
      input.worn[slot].e = step.enchant
    end
    local after = RR.Score(name, input).low
    near(after - before, step.gain, name .. " actual improvement", 1e-3)
    before = after
  end
end

-- The game side ---------------------------------------------------------------------------------------------
-- A made-up guild, a clock and timers of our own. Everything that could reach another player fails the test.
local now, timers, fired = 1000000, {}, {}
local listeners = {}
local function Forbidden(what) return function() error("raid readiness must not call " .. what) end end
SendAddonMessage, NotifyInspect, SendChatMessage = Forbidden("SendAddonMessage"), Forbidden("NotifyInspect"), Forbidden("SendChatMessage")
C_ChatInfo = { SendAddonMessage = Forbidden("C_ChatInfo.SendAddonMessage") }
C_Timer = { After = function(seconds, fn) timers[#timers + 1] = { at = now + seconds, fn = fn } end }
local function Advance(seconds)
  local stop, guard = now + seconds, 0
  while true do
    table.sort(timers, function(a, b) return a.at < b.at end)
    if not timers[1] or timers[1].at > stop then break end
    guard = guard + 1
    assert(guard < 10000, "timers never end")
    local timer = table.remove(timers, 1)
    now = math.max(now, timer.at)
    timer.fn()
  end
  now = stop
end
GetTime = function() return now end
local interface, project, combat = 16001, nil, false
GetBuildInfo = function() return "1.60.1", "1", "", interface end
InCombatLockdown = function() return combat end
Load("Core/Runtime.lua")
local SECRET = {}
ns.IsSecret = function(v) return v == SECRET end
ns.AnySecret = function(...) for i = 1, select("#", ...) do if (select(i, ...)) == SECRET then return true end end return false end
ns.Try = function(fn, ...)
  if type(fn) ~= "function" then return nil end
  local result = { pcall(fn, ...) }
  if result[1] then return unpack(result, 2, 10) end
end
ns.SafeCall = function(fn, ...) fn(...) return true end
ns.Perf = { Call = function(_, _, fn, ...) return fn(...) end }
ns.On = function(event, fn) listeners[event] = listeners[event] or {} table.insert(listeners[event], fn) end
ns.Fire = function(event, ...) fired[event] = (fired[event] or 0) + 1 for _, fn in ipairs(listeners[event] or {}) do fn(...) end end
ns.Now = function() return now end
ns.Anon, ns.Stress = { on = false }, { on = false }
local access, guild = true, nil
ns.HasGuildAccess = function() return access end
ns.GuildData = function() return guild end
local members, byKey, me = {}, {}, nil
ns.Roster = { Me = function() return me end, Find = function(name) return byKey[name:lower()] end, Members = function() return members end }
local itemState, requests, warmed = {}, {}, true -- itemState[id]: nil loaded, "wait", "gone"
local function Known(id) return FIX.items[id] or DATA.items[id] and { RefRaw(id) } end
local infos = {}
local function Info(id)
  if itemState[id] == "gone" then return nil, true end
  local known = itemState[id] == nil and Known(id)
  if not known then return nil end
  infos[id] = infos[id] or { equipLoc = DATA.items[id] and select(2, RefRaw(id)) or known[2] }
  return infos[id]
end
local statsRead = {}
ns.GameGear = {
  WarmDone = function() return warmed end,
  IsGone = function(id) return itemState[id] == "gone" end,
  CachedItemInfo = Info,
  ItemInfo = function(id) requests[id] = (requests[id] or 0) + 1 return Info(id) end,
  ItemStats = function(item)
    ok((item.e or 0) == 0, "stats are read without the enchant")
    if statsRead[item] then return statsRead[item] end
    local known = Known(item.id)
    statsRead[item] = known and (DATA.items[item.id] and select(3, RefRaw(item.id)) or known[3])
    return statsRead[item]
  end,
}
Load("Game/RaidReadiness.lua")
local Game = ns.GameReadiness
local visible = true
Game.panel = { IsVisible = function() return visible end }

local function Gear(name, ts)
  local items = {}
  for slot, entry in pairs(DATA.profiles[name].pre[1]) do
    if type(entry[1]) == "number" then items[slot] = { id = entry[1], e = entry[2] or 0 } end
  end
  return { ts = ts or now - 3600, src = "seen", items = items }
end
local function Member(name, class, profile, trees)
  local m = { name = name, key = name:lower(), classFile = class, level = 60, online = false }
  members[#members + 1], byKey[m.key] = m, m
  guild.gear[m.key] = profile and Gear(profile) or nil
  guild.talents[m.key] = trees and { ts = now, trees = trees } or nil
  return m
end
guild = { gear = {}, talents = {} }
local tankM = Member("Aldra", "WARRIOR", "WARRIOR_PROT", { 5, 3, 43 })
local mage = Member("Borin", "MAGE", "MAGE_FIRE", { 10, 41, 0 })
local bareM = Member("Cedra", "ROGUE")
local young = Member("Doran", "ROGUE", "ROGUE_COMBAT", { 0, 40, 0 })
young.level = 59

-- 13. One member: score, provenance, and what is missing stays unknown
local e = Game.Get(tankM)
ok(e.status == "score" and e.r.profile == "WARRIOR_PROT" and e.basis == "talents", "scored by talents")
ok(e.src == "seen" and e.age == 3600 and e.known == 17 and e.slots == 17, "provenance, age and completeness")
ok(e.confidence <= 2, "another player's talents are assumed: not high")
ok(not next(requests), "no item was asked from the server")
ok(Game.Get(bareM).status == "nodata" and Game.Get(bareM).r == nil, "no snapshot: no score")
ok(Game.Get(young).status == "level", "below 60: no score")
local hits = Game.hits
ok(Game.Get(tankM) == e and Game.hits == hits + 1, "kept")
guild.gear.aldra.items[16] = nil
ns.Fire("GEAR", "aldra")
e = Game.Get(tankM)
ok(#e.r.unknown == 1 and #e.r.empty == 0 and e.known == 16, "a slot missing from a stored record is unknown, never empty")

local rec = guild.gear.aldra
local helm = rec.items[1]
local shield = rec.items[17]
rec.items[17] = nil
ok(not Game.Get(tankM).r.x.shield, "in-place slot deletion")
rec.items[17] = shield
ok(Game.Get(tankM).r.x.shield, "in-place restoration")
local savedEnchant = helm.e
helm.e = 0
ok(not Game.Peek(tankM), "enchant edit invalidates cache")
helm.e, helm.b = savedEnchant, { 11 }
e = Game.Get(tankM)
helm.b[1] = 12
ok(Game.Get(tankM) ~= e, "bonus ID edit invalidates cache")
rec.items[1] = { id = 10504, st = { ITEM_MOD_INTELLECT_SHORT = 11 } }
infos[10504] = { equipLoc = "INVTYPE_HEAD" }
FIX.items[10504] = { 10504, "INVTYPE_HEAD", structural }
ok(Game.Get(tankM).input.worn[1].s.int == 11, "stored suffix merged")
rec.items[1].st.ITEM_MOD_INTELLECT_SHORT = 13
ok(Game.Get(tankM).input.worn[1].s.int == 13, "stored stats changed")
for _, bad in ipairs({ { id = 10504, st = {} }, { id = 10504, b = { "x" } }, { id = 10504, s = -5, st = {} },
  { id = 10504, st = { ITEM_MOD_STAMINA_SHORT = -99999 } }, { id = 10504, e = false }, { id = 10504, e = 0/0 }, { id = SECRET } }) do
  rec.items[1] = bad
  local result = Game.Get(tankM)
  ok(Game.Peek(tankM) == result, "malformed item does not endlessly invalidate")
  ok(not result.input.worn[1] and result.r.low >= 0, "malformed variant stays unknown")
end
rec.items[1], helm.b = helm, nil
rec.items[16] = { id = 11684, e = 2618 }
ok(not Game.Get(tankM).input.worn[16], "incompatible stored enchant")
rec.items[16] = nil
Game.Get(tankM)

-- 14. Only what changed is scored again
Game.Get(mage)
local misses = Game.misses
guild.gear.borin = Gear("MAGE_FIRE", now)
ns.Fire("GEAR", "borin")
Game.Get(tankM) Game.Get(mage) Game.Get(bareM)
ok(Game.misses == misses + 1, "one member's new gear scores one member")
guild.talents.borin.trees[1] = 0/0
ok(Game.Get(mage).basis == "guess" and Game.Peek(mage), "invalid tree does not pin the queue")
guild.talents.borin = { ts = now, trees = { 41, 10, 0 } }
ns.Fire("TALENTS", "borin")
ok(Game.Get(mage).r.profile == "MAGE_ARCANE", "new talents, new profile")
ns.Fire("GEAR", "nobody")
young.level = 60
ok(Game.Get(young).status ~= "level", "a level gained is noticed")

-- 15. Loading, gone and malformed items
itemState[12640] = "wait"
local arm = Member("Edda", "WARRIOR", "WARRIOR_ARMS", { 40, 11, 0 })
e = Game.Get(arm)
ok(e.status ~= "nodata" and e.pending[1] == 12640 and #e.r.unknown >= 1 and e.r.high > e.r.low, "a loading item widens the score")
local beforeCold = Game.misses
visible = false
ok(not Game.Get(arm, true) and Game.misses == beforeCold and not next(requests), "hidden detail does no work")
visible, combat = true, true
ok(not Game.Get(arm, true) and Game.misses == beforeCold and not next(requests), "combat blocks selected requests")
combat = false
Game.Get(arm, true)
ok(requests[12640], "selected member may request an item")
local gate = Game.RequestGate(arm)
Game.Get(mage, true)
ok(not gate(), "switching members cancels old retry")
local count = requests[12640]
Game.Get(arm, true)
ok(requests[12640] > count, "reselecting retries a cancelled request")
Advance(Game.PAUSE + 1)
Game.Get(arm, true)
Advance(Game.PAUSE + 1)
ok(Game.Get(arm, true).input.missing[1] == "unknown", "expired pending detail stops showing loading")
itemState[12640], combat = nil, true
ns.Fire("GEAR_INFO")
combat = false
ok(#Game.Get(arm).pending == 0, "it is scored again when the item came")
itemState[12640] = "gone"
ns.Fire("GEAR", "edda")
e = Game.Get(arm)
ok(#e.pending == 0 and #e.r.unknown >= 1, "an item the game does not have: unknown, not waited for")
itemState[12640] = nil
for i, rec in ipairs({ { ts = "x", items = { [1] = 5, [2] = { id = "7" }, [3] = {}, [5] = { id = -1 }, [16] = { id = 647, e = "z" } } },
  { items = {} }, { items = "none" }, {}, { ts = now + 9e9, items = { [16] = { id = 647 } } } }) do
  guild.gear.edda = rec
  ns.Fire("GEAR", "edda")
  e = Game.Get(arm)
  ok(e.status == "nodata" or e.status == "sparse" and e.age == nil and not e.r.label, "malformed record " .. i .. ": no score")
end
guild.gear.edda = 5
ns.Fire("GEAR", "edda")
ok(Game.Get(arm).status == "nodata", "a record that is no table")

-- 16. The own character: slots seen empty are empty, talents are read and checked
me = Member("Fenna", "WARRIOR", "WARRIOR_PROT", { 5, 3, 43 })
guild.gear.fenna.src = "self"
local worn = {}
for slot, item in pairs(guild.gear.fenna.items) do worn[slot] = item.id end
GetInventoryItemID = function(_, slot) return worn[slot] end
guild.gear.fenna.items[2], worn[2] = nil, nil
e = Game.Get(me)
ok(#e.r.empty == 1 and e.r.empty[1] == 2 and #e.r.unknown == 0, "seen empty on the own character")
worn = {}
ns.Fire("GEAR", "fenna")
ok(#Game.Get(me).r.empty == 0, "nothing worn that matches (still loading): not empty")
GetInventoryItemID = nil
local spell = 12297
C_ClassTalents = { GetActiveConfigID = function() return 1 end }
C_Traits = { GetNodeInfo = function(_, node) return { ranksPurchased = node == 105975 and 3 or 0, activeEntry = { entryID = node } } end,
  GetEntryInfo = function(_, entry) return { definitionID = entry } end,
  GetDefinitionInfo = function(id) return { spellID = id == 105975 and spell or 0 } end }
ns.Fire("TALENTS", "fenna")
e = Game.Get(me)
ok(e.read and e.input.anticipation == 12, "three points in Anticipation: 12 defense")
C_Traits.GetNodeInfo = function(_, node) return { ranksPurchased = 5, activeEntry = { entryID = node } } end
ns.Fire("READINESS_SELF")
ok(Game.Get(me).input.anticipation == 20, "redistributing points in one tree")
spell = 99
ns.Fire("TALENTS", "fenna")
e = Game.Get(me)
ok(not e.read and e.input.anticipation == nil, "another talent in that place: assumed, and said so")
C_Traits.GetNodeInfo = function() return SECRET end
ns.Fire("TALENTS", "fenna")
ok(not Game.Get(me).read, "secret talents are not read")
-- The baseline predates the client table access predicate.
if arg[1] ~= "base" or ns.IsRestricted then
  local blocked = setmetatable({}, { __index = function() error("indexed restricted talent row") end })
  canaccesstable = function(value) return value ~= blocked end
  spell = 12297
  for _, row in ipairs({ blocked, { activeEntry = blocked, entryIDs = { 105975 }, ranksPurchased = 3 },
    { entryIDs = blocked, ranksPurchased = 3 } }) do
    C_Traits.GetNodeInfo = function() return row end
    ns.Fire("READINESS_SELF")
    ok(not Game.Get(me).read, "restricted talent row leaves the bonus unknown")
  end
  canaccesstable = nil
  C_Traits.GetNodeInfo = function() return { activeEntry = { entryID = 105975 }, ranksPurchased = 3 } end
  ns.Fire("READINESS_SELF")
  ok(Game.Get(me).input.anticipation == 12, "talent bonuses recover after access returns")
end
C_Traits, C_ClassTalents = nil, nil

-- 17. Roles: local, checked at every change
ok(Game.SetRole(tankM, "WARRIOR_FURY") and guild.raidRoles.aldra == "WARRIOR_FURY", "a role is stored")
ok(Game.Get(tankM).r.profile == "WARRIOR_FURY" and Game.Get(tankM).basis == "chosen", "and used")
ok(not Game.SetRole(tankM, "MAGE_FIRE") and not Game.SetRole(tankM, "NONSENSE") and guild.raidRoles.aldra == "WARRIOR_FURY",
  "not another class's, not an unknown one")
ok(not Game.SetRole({ name = "Stranger", key = "stranger", classFile = "WARRIOR" }, "WARRIOR_ARMS") and not guild.raidRoles.stranger,
  "not for someone outside the guild")
interface = 11509
ok(not Game.CanSetRole(tankM) and not Game.SetRole(tankM, nil), "unsupported client cannot edit roles")
interface = 16001
ok(not Game.CanSetRole({name = tankM.name, key = tankM.key, classFile = "MAGE"}), "stale member object")
byKey.aldra = nil
ns.Fire("ROSTER")
ok(not Game.Get(tankM) and not Game.Peek(tankM) and not Game.CanSetRole(tankM), "member left")
byKey.aldra = tankM
e = Game.Get(tankM)
access = false
ok(not Game.Peek(tankM) and not Game.Detail(e), "withdrawal hides cached scores and detail")
ok(not Game.SetRole(tankM, "WARRIOR_ARMS") and Game.Get(tankM) == nil, "without guild access nothing is written or shown")
access = true
for _, mode in ipairs({ ns.Anon, ns.Stress }) do
  mode.on = true
  ok(not Game.SetRole(tankM, "WARRIOR_ARMS") and guild.raidRoles.aldra == "WARRIOR_FURY", "not while names are made up")
  mode.on = false
end
guild.raidRoles.aldra = "GONE_PROFILE"
ns.Fire("GEAR", "aldra")
ok(Game.Get(tankM).r.profile == "WARRIOR_PROT", "a stored role that no longer exists is ignored")
ok(Game.SetRole(tankM, nil) and guild.raidRoles.aldra == nil, "back to the talents")
guild.raidRoles = nil
ok(Game.Role(tankM) == nil and Game.SetRole(tankM, nil) and guild.raidRoles == nil, "saved data from before this version")

-- 18. Guild-wide: small steps, not in combat, after the warm-up, stops when told to and with the guild
Advance(60)
for i = 1, 45 do Member("Unit" .. i, "MAGE", "MAGE_FIRE", { 10, 41, 0 }) end
warmed = false
Game.Start(members)
Advance(1)
ok(not Game.Peek(members[#members]), "waits for the item warm-up")
warmed, combat = true, true
Advance(10)
ok(not Game.Peek(members[#members]), "waits in combat")
combat = false
fired.READINESS = 0
local start = Game.misses
for _ = 1, 100 do
  misses = Game.misses
  Advance(Game.STEP)
  ok(Game.misses - misses <= 20, "a few members per step")
end
ok(Game.misses - start >= 45, "work was done")
for _, m in ipairs(members) do ok(Game.Peek(m), m.name .. " is scored") end
ok(fired.READINESS >= 1 and fired.READINESS <= 3, "events are drawn together")
ok(Game.Running() == nil, "and it ends")
Advance(30)
ok(#timers == 0, "no timer is left behind")
for _, m in ipairs(members) do ns.Fire("GEAR", m.key) end
Game.Start(members)
Game.Stop()
misses = Game.misses
Advance(30)
ok(Game.misses == misses and #timers == 0, "stopped with the tab")
Game.Get(tankM)
ok(Game.Peek(tankM), "a result to forget")
misses = Game.misses
Game.Start(members)
local previous = guild
guild = { gear = previous.gear, talents = previous.talents }
Advance(30)
ok(Game.misses == misses and not Game.Peek(tankM), "another guild: nothing carries over")
guild = { gear = {}, talents = {} }
ok(Game.Get(tankM).status == "nodata", "and its own data counts")

-- 19. Other clients: nothing is computed with the wrong numbers
interface = 11509
ok(not Game.Supported() and Game.Get(tankM) == nil, "Classic Era is not supported")
WOW_PROJECT_CAMELOT, WOW_PROJECT_ID = 99, 99
ok(Game.Supported(), "the client names itself")
WOW_PROJECT_CAMELOT, WOW_PROJECT_ID = nil, nil
GetBuildInfo = nil
ok(not Game.Supported(), "no answer: not supported")

print(("raid readiness: %d checks passed"):format(checks))
