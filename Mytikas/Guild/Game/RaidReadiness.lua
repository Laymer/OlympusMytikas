-- Raid readiness, the game side: gathers a member's stored gear and talents, scores it (Core/RaidReadiness.lua)
-- and keeps the results for the session. Shown by UI/TabReadiness.lua.
-- It sends nothing, inspects nobody and stores nothing but the roles picked by hand:
--   guild.raidRoles = { [nameKey] = profile } (local; Game/Roster.lua forgets members who left)
-- Scoring the guild reads only items the client has at hand; only the member being looked at may have an
-- item loaded from the server. Nothing runs until the tab is opened, and guild-wide work stops with it.
-- Fires READINESS (at most once a second) when results changed.
local _, ns = ...
local RR, DATA = ns.RaidReadiness, ns.RaidProfiles

local Game = {}
ns.GameReadiness = Game

Game.BATCH, Game.STEP = 10, 0.1 -- members scored per step, seconds between steps
Game.COMBAT = 2                 -- seconds until the next try while in combat
Game.WARM, Game.WARM_TRIES = 2, 60 -- waiting for the item warm-up after login (Game/Gear.lua), at most two minutes
Game.PAUSE, Game.PASSES = 5, 3  -- members with items still loading are looked at again after a pause, a few times
Game.FIRE = 1
Game.RECHECK = 3600             -- a snapshot's age moves its confidence: looked at again after an hour

local cache = {}  -- nameKey -> entry
local dirty = {}  -- nameKey -> true: score again before showing
local run         -- { guild, list, pos, pass, tries } of the guild-wide scoring, nil when idle
Game.hits, Game.misses = 0, 0

-- Whether this is WoW Forever: the model's numbers are wrong on every other client
function Game.Supported()
  local camelot = rawget(_G, "WOW_PROJECT_CAMELOT")
  if camelot ~= nil and rawget(_G, "WOW_PROJECT_ID") == camelot then return true end
  local interface = select(4, ns.Try(rawget(_G, "GetBuildInfo")))
  return type(interface) == "number" and interface >= 16000 and interface < 17000
end

-- Results belong to one guild: another one's data starts from nothing. Returns the guild data.
function Game.Check()
  local guild = ns.HasGuildAccess() and not ns.Anon.on and ns.GuildData() or nil
  if Game.guild ~= guild then
    Game.guild, Game.selected = guild, nil
    cache, dirty, run = {}, {}, nil
  end
  return guild
end

function Game.Active()
  return Game.panel and Game.panel:IsVisible() and Game.Supported() and Game.Check()
    and ns.Try(rawget(_G, "InCombatLockdown")) ~= true
end

local function Current(m)
  return type(m) == "table" and type(m.name) == "string" and ns.Roster.Find(m.name) == m
end

-- A delayed load belongs to the member selected when it was requested.
function Game.RequestGate(m)
  local guild = Game.guild
  return function()
    return Game.Active() and Game.guild == guild and Game.selected == m and Current(m)
  end
end

local fireTimer
local function Changed()
  if fireTimer or not Game.panel or not Game.panel:IsVisible() then return end
  fireTimer = true
  C_Timer.After(Game.FIRE, function()
    fireTimer = nil
    if Game.panel:IsVisible() then ns.Fire("READINESS") end
  end)
end

-- Own talents ---------------------------------------------------------------------------------------------
-- { node, spell, defense or hit rating per rank }: checked against the spell, so a changed tree reads as unknown
local ANTICIPATION = { WARRIOR = { 105975, 12297, 4 }, PALADIN = { 105636, 20096, 4 } }
local PALADIN_HIT, ROGUE_HIT, HUNTER_HIT = { 105638, 20189, 10 }, { 105737, 13705, 10 }, { 104987, 19290, 10 }
local MAGE_HIT, WARLOCK_HIT = { 105778, 29438, 20 }, { 105925, 18174, 10 }
-- Profiles whose hit talent is one node. Not here: the ones with further sources, which stay assumed.
local HIT = {
  PALADIN_PROT = PALADIN_HIT, PALADIN_RET = PALADIN_HIT, ROGUE_ASN = ROGUE_HIT, ROGUE_COMBAT = ROGUE_HIT,
  ROGUE_SUB = ROGUE_HIT, HUNTER_BM = HUNTER_HIT, HUNTER_MM = HUNTER_HIT, HUNTER_SV = HUNTER_HIT, MAGE_ARCANE = MAGE_HIT,
  MAGE_FIRE = MAGE_HIT, WARLOCK_AFF = WARLOCK_HIT, WARLOCK_DEMO = WARLOCK_HIT, WARLOCK_DESTRO = WARLOCK_HIT,
  PRIEST_SHADOW = { 110851, 15260, 10 }, SHAMAN_ELE = { 104729, 16179, 10 }, DRUID_BALANCE = { 104929, 16819, 20 },
}

local function Field(t, key)
  if type(t) ~= "table" or ns.IsRestricted(t) then return nil end
  local v = t[key]
  if ns.IsSecret(v) then return nil end
  return v
end

-- What the own ranks in a node give; nil when the client does not say or the node is another talent now
local function NodeValue(node)
  local traits, talents = rawget(_G, "C_Traits"), rawget(_G, "C_ClassTalents")
  local config = ns.Try(Field(talents, "GetActiveConfigID"))
  if type(config) ~= "number" or ns.IsSecret(config) then return nil end
  local info = ns.Try(Field(traits, "GetNodeInfo"), config, node[1])
  if type(info) ~= "table" or ns.IsRestricted(info) then return nil end
  local active = info.activeEntry
  if ns.IsRestricted(active) then return nil end
  local entry = Field(active, "entryID") or Field(Field(info, "entryIDs"), 1)
  if type(entry) ~= "number" then return nil end
  local definition = Field(ns.Try(Field(traits, "GetEntryInfo"), config, entry), "definitionID")
  if type(definition) ~= "number" then return nil end
  if Field(ns.Try(Field(traits, "GetDefinitionInfo"), definition), "spellID") ~= node[2] then return nil end
  local ranks = Field(info, "ranksPurchased") or Field(info, "activeRank") or Field(info, "currentRank")
  if type(ranks) ~= "number" or ranks % 1 ~= 0 or ranks < 0 or ranks > (node == ROGUE_HIT and 3 or 5) then return nil end
  return ranks * node[3]
end

-- Hit rating and defense from the own talents for a profile, and whether everything it needs was read
local function OwnTalents(name)
  local p = DATA.profiles[name]
  local hit = HIT[name] and NodeValue(HIT[name])
  local node = p.tank and ANTICIPATION[p.class]
  local anticipation = node and NodeValue(node) or nil
  local read = (hit ~= nil or not HIT[name] and p.hitTalent == 0) and (anticipation ~= nil or not node)
  return hit or nil, anticipation, read
end

-- Gear ----------------------------------------------------------------------------------------------------

-- A stored item without its enchant: the client's answer for an enchanted link may count the enchant's stats,
-- which the model adds itself. Validate saved fields before building a link.
local function Integer(v, low)
  return not ns.IsSecret(v) and type(v) == "number" and v >= low and v < 2147483648 and v % 1 == 0
end

local itemFields = { "e", "s", "u", "l", "q" }
local function ValidItem(item)
  if ns.IsSecret(item) or type(item) ~= "table" or not Integer(item.id, 1) then return false end
  for _, key in ipairs(itemFields) do
    local v = item[key]
    if ns.IsSecret(v) or v ~= nil and not Integer(v, (key == "s" or key == "u") and -2147483647 or 0) then return false end
  end
  if (item.e or 0) > 1000000 then return false end
  if (item.s or 0) < 0 and (item.u or 0) == 0 then return false end
  if ns.IsSecret(item.b) or ns.IsSecret(item.st) then return false end
  if item.b ~= nil then
    if type(item.b) ~= "table" or #item.b > ns.Gear.MAX_BONUS then return false end
    local n = 0
    for k, v in pairs(item.b) do
      if not Integer(k, 1) or k > #item.b or not Integer(v, 1) then return false end
      n = n + 1
    end
    if n ~= #item.b then return false end
  end
  if item.st ~= nil then
    if type(item.st) ~= "table" then return false end
    local n = 0
    for k, v in pairs(item.st) do
      n = n + 1
      if ns.IsSecret(k) or type(k) ~= "string" or not Integer(v, -100) or v > 10000 or n > ns.Gear.MAX_STATS then return false end
    end
  end
  return true
end

-- A fresh key for the per-table item caches, even if a saved item was edited in place.
local function Bare(item)
  return { id = item.id, e = 0, s = item.s, u = item.u, b = item.b, st = item.st, q = item.q }
end

local function Stats(item)
  return ns.GameGear.ItemStats(item, true)
end
local reader = { stats = Stats }
local function CopyValues(t)
  if ns.IsSecret(t) or type(t) ~= "table" then return t end
  local copy = {}
  for k, v in pairs(t) do copy[k] = v end
  return copy
end

-- The roster can reuse a record and its item tables. Retain the actual values.
local function Snapshot(items)
  local saved = {}
  if type(items) == "table" then
    for _, slot in ipairs(RR.SLOTS) do
      local item = items[slot]
      if ValidItem(item) then
        saved[slot] = { item.id, item.e, item.s, item.u, item.q, item.l, CopyValues(item.st), CopyValues(item.b) }
      elseif item ~= nil then
        saved[slot] = false
      end
    end
  end
  return saved
end

local function SameValues(a, b)
  if a == b then return true end
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  for k, v in pairs(a) do if b[k] ~= v then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function Unchanged(saved, items)
  if type(items) ~= "table" then return true end
  for _, slot in ipairs(RR.SLOTS) do
    local old, item = saved[slot], items[slot]
    if old == false then
      if ValidItem(item) or item == nil then return false end
    elseif old ~= item and (type(old) ~= "table" or type(item) ~= "table" or old[1] ~= item.id or old[2] ~= item.e
      or old[3] ~= item.s or old[4] ~= item.u or old[5] ~= item.q or old[6] ~= item.l
      or old[7] ~= item.st and not SameValues(old[7], item.st) or old[8] ~= item.b and not SameValues(old[8], item.b)) then return false end
  end
  return true
end

local function IsMe(m)
  local me = ns.Roster.Me()
  return me ~= nil and me.key == m.key
end

-- The own character's slots that are empty right now, and only when the client shows the stored gear being worn:
-- a stored record never says that a slot is empty (Core/Gear.lua drops what it cannot read)
local function OwnEmpty(items)
  local get, empty, seen = rawget(_G, "GetInventoryItemID"), {}, false
  if type(get) ~= "function" then return empty end
  for _, slot in ipairs(RR.SLOTS) do
    local id = ns.Try(get, "player", slot)
    if ns.IsSecret(id) then return {} end
    if id == nil then
      empty[slot] = true
    elseif ValidItem(items[slot]) and items[slot].id == id then
      seen = true
    else
      return {}
    end
  end
  return seen and empty or {}
end

-- The pieces of a gear record: worn, missing (Core/RaidReadiness.lua) and the item IDs that still load
local function Gather(m, rec, ask, snapshot)
  local GameGear = ns.GameGear
  local worn, missing, pending = {}, {}, {}
  local items = type(rec.items) == "table" and rec.items or {}
  local empty = IsMe(m) and OwnEmpty(items) or {}
  local allowed = ask and Game.RequestGate(m)
  for _, slot in ipairs(RR.SLOTS) do
    local item = items[slot]
    if snapshot[slot] then
      local id = item.id
      local info, gone
      if ask then info, gone = GameGear.ItemInfo(id, allowed) else info, gone = GameGear.CachedItemInfo(id) end
      if info then
        local group = slot == 16 and "2h" or slot == 17 and "oh" or (slot == 11 or slot == 12) and "ring"
          or (slot == 13 or slot == 14) and "trinket" or slot
        local stats, loading
        if RR.Usable(m.classFile, id) and ns.Gear.Fits(info.equipLoc, group) and (info.reqLevel or 0) <= DATA.level then
          stats, gone, loading = ns.Upgrades.WornStats(Bare(item), reader, info)
          local piece = RR.Piece(id, item.e, stats, info.equipLoc)
          if piece and not loading and (piece.e == 0 or not DATA.enchants[piece.e * 100 + RR.KIND[slot]]
              or RR.Compatible(slot, piece, piece.e, m.classFile)) then
            piece.stored = item
            worn[slot] = piece
          end
          if loading or not stats and not gone then pending[#pending + 1] = id end
        end
        if not worn[slot] then missing[slot] = "stats" end
      elseif gone or GameGear.IsGone(id) then
        missing[slot] = "gone"
      else
        missing[slot] = "loading"
        pending[#pending + 1] = id
      end
    else
      missing[slot] = item == nil and empty[slot] and "empty" or "unknown"
    end
  end
  local invalid = {}
  for slot, piece in pairs(worn) do
    if not RR.Fits(worn, slot, piece)
      or slot == 17 and not piece.held and not piece.shield and m.classFile ~= "WARRIOR"
        and m.classFile ~= "ROGUE" and m.classFile ~= "HUNTER"
      or piece.shield and m.classFile ~= "WARRIOR" and m.classFile ~= "PALADIN" and m.classFile ~= "SHAMAN" then
      invalid[slot] = true
    end
  end
  for slot in pairs(invalid) do worn[slot], missing[slot] = nil, "unknown" end
  return worn, missing, pending
end

-- Scoring -------------------------------------------------------------------------------------------------

local function Table(guild, field, key)
  local book = guild and guild[field]
  local rec = type(book) == "table" and book[key] or nil
  return type(rec) == "table" and rec or nil
end

function Game.Role(m)
  local guild = Game.Check()
  local roles = guild and guild.raidRoles
  return type(roles) == "table" and roles[m.key] or nil
end

local function Age(ts)
  if not Integer(ts, 1) then return nil end
  local age = ns.Now() - ts
  if age < -86400 then return nil end -- from the future: a wrong clock says nothing
  return math.max(0, age)
end

-- One member's entry: { key, level, classFile, status, r, input, confidence, why, basis, ... }. status: "level" (not
-- 60 yet), "nodata" (no gear snapshot), "loading", "sparse" (too little known), "range" (the unknown slots leave
-- two labels open) or "score"
local function Trees(tal)
  local trees = tal and tal.trees
  if type(trees) ~= "table" then return nil end
  for i = 1, 3 do
    if not Integer(trees[i], 0) or trees[i] > 51 then return nil end
  end
  return trees
end

local function Work(m, ask)
  local guild = Game.guild
  local entry = { key = m.key, level = m.level, classFile = m.classFile, checked = ns.Now(), pending = {} }
  if (m.level or 0) < DATA.level then
    entry.status = "level"
    return entry
  end
  local rec = Table(guild, "gear", m.key)
  local names, basis
  local tal = Table(guild, "talents", m.key)
  entry.rec, entry.tal, entry.role = rec, tal, Game.Role(m)
  entry.items, entry.revision = rec and rec.items, DATA.revision
  entry.snapshot = Snapshot(entry.items)
  local trees = Trees(tal)
  if trees then entry.a, entry.b, entry.c = trees[1], trees[2], trees[3] end
  names, basis = RR.Candidates(m.classFile, trees, entry.role)
  entry.names, entry.basis = names, basis
  if not rec or type(rec.items) ~= "table" or next(rec.items) == nil or #names == 0 then
    entry.status = "nodata"
    return entry
  end
  entry.ts, entry.src, entry.age = Integer(rec.ts, 1) and rec.ts or nil, rec.src, Age(rec.ts)
  if not entry.age or not ns.Gear.SOURCES[rec.src] then
    entry.status = "nodata"
    return entry
  end
  local worn, missing, pending = Gather(m, rec, ask, entry.snapshot)
  entry.pending = pending
  local own, best = IsMe(m), nil
  for _, name in ipairs(names) do
    local input = { worn = worn, missing = missing }
    local read = false
    if own then input.hitTalent, input.anticipation, read = OwnTalents(name) end
    local r = RR.Score(name, input)
    if not best or r.low > best.r.low then best = { r = r, input = input, read = read } end
  end
  entry.r, entry.input, entry.read = best.r, best.input, best.read
  entry.known = 0
  for _ in pairs(worn) do entry.known = entry.known + 1 end
  entry.slots = entry.known + #best.r.unknown + #best.r.empty
  entry.unscored = RR.Unscored(best.r.profile, best.input)
  entry.confidence, entry.why = RR.Confidence(best.r, { age = entry.age, basis = basis, talents = best.read,
    choices = #names, unscored = #entry.unscored })
  if not best.r.enough then
    entry.status = #pending > 0 and "loading" or "sparse"
  elseif not best.r.label then
    entry.status = "range"
  else
    entry.status = "score"
  end
  return entry
end

local function Valid(entry, m)
  if not entry or dirty[m.key] or entry.level ~= m.level or entry.classFile ~= m.classFile
    or ns.Now() - entry.checked >= Game.RECHECK then return false end
  if entry.status == "level" then return true end
  local rec, tal = Table(Game.guild, "gear", m.key), Table(Game.guild, "talents", m.key)
  local trees = Trees(tal) or {}
  local roles = Game.guild.raidRoles
  return entry.revision == DATA.revision and entry.rec == rec and entry.tal == tal
    and (not rec or entry.items == rec.items and (not entry.ts or entry.ts == rec.ts and entry.src == rec.src))
    and entry.a == trees[1] and entry.b == trees[2] and entry.c == trees[3]
    and entry.role == (type(roles) == "table" and roles[m.key] or nil)
    and Unchanged(entry.snapshot, entry.items)
end

function Game.Peek(m)
  if not Game.Check() or not Game.Supported() or not Current(m) then return nil end
  local entry = cache[m.key]
  if Valid(entry, m) then return entry end
end

-- The entry of roster member m, worked out when needed. ask: this member is being looked at, so items the
-- client does not have may be loaded. nil without guild data or on another client.
function Game.Get(m, ask)
  if not Game.Active() or not Current(m) then return nil end
  local newlySelected = ask and Game.selected ~= m
  if ask then Game.selected = m end
  local entry = cache[m.key]
  if Valid(entry, m) and not (ask and #entry.pending > 0 and (newlySelected or not entry.asked)) then
    Game.hits = Game.hits + 1
    return entry
  end
  local attempts = entry and entry.member == m and entry.attempts or 0
  if newlySelected or ask and entry and not entry.asked then attempts = 0 end
  Game.misses = Game.misses + 1
  entry = ns.Perf.Call("readiness:", "score", Work, m, ask)
  entry.member, entry.asked = m, ask or nil
  cache[m.key], dirty[m.key] = entry, nil
  if #entry.pending > 0 then
    entry.attempts = attempts + 1
    if entry.attempts >= Game.PASSES then
      if entry.status == "loading" then entry.status = "sparse" end
      for slot, reason in pairs(entry.input.missing) do
        if reason == "loading" then entry.input.missing[slot] = "unknown" end
      end
    elseif ask then
      C_Timer.After(Game.PAUSE, function()
        if cache[m.key] ~= entry or Game.selected ~= m then return end
        dirty[m.key] = true
        Changed()
      end)
    end
  end
  return entry
end

-- What the detail page shows beyond the score: categories, gaps and the best three changes. Kept with the entry.
function Game.Detail(entry)
  if not Game.Active() or cache[entry.key] ~= entry or not Current(entry.member) or not Valid(entry, entry.member) or not entry.r then return nil end
  if not entry.detail then
    local list, after = ns.Perf.Call("readiness:", "improvements", RR.Improvements, entry.r, entry.input)
    entry.detail = { categories = RR.Categories(entry.r, entry.input), improvements = list, after = after,
      gaps = RR.Deficiencies(entry.r, entry.input) }
  end
  return entry.detail
end

-- Roles ---------------------------------------------------------------------------------------------------

-- Whether a role may be stored for member m: only for real members of the own guild
function Game.CanSetRole(m)
  if not Game.Supported() or ns.Anon.on or ns.Stress.on or not Game.Check() then return false end
  return Current(m) and #RR.Profiles(m.classFile) > 0
end

-- Scores m as profile (one of the member's class), nil: by the talents again. Stays on this computer.
function Game.SetRole(m, profile)
  if not Game.CanSetRole(m) then return false end
  if profile ~= nil and not (DATA.profiles[profile] and DATA.profiles[profile].class == m.classFile) then return false end
  local guild = Game.guild
  if type(guild.raidRoles) ~= "table" then
    if profile == nil then return true end
    guild.raidRoles = {}
  end
  guild.raidRoles[m.key] = profile
  dirty[m.key] = true
  Changed()
  return true
end

-- Guild-wide scoring --------------------------------------------------------------------------------------

local Step
local function Later(seconds)
  local mine = run
  C_Timer.After(seconds, function()
    if run == mine and run then ns.SafeCall(Step) end
  end)
end

local function Body()
  local guild = Game.Check()
  if not run or run.guild ~= guild or not Game.panel:IsVisible() or not Game.Supported() then
    run = nil
    return
  end
  if ns.Try(rawget(_G, "InCombatLockdown")) == true then return Later(Game.COMBAT) end
  if run.tries < Game.WARM_TRIES and not ns.GameGear.WarmDone() then
    run.tries = run.tries + 1
    return Later(Game.WARM)
  end
  local done = 0
  while run.pos <= #run.list and done < Game.BATCH do
    local m = run.list[run.pos]
    run.pos = run.pos + 1
    if Current(m) and (not Valid(cache[m.key], m) or run.pass > 1 and #cache[m.key].pending > 0) then
      dirty[m.key] = true
      Game.Get(m, run.selected == m)
      done = done + 1
    end
  end
  if done > 0 then Changed() end
  if run.pos <= #run.list then return Later(Game.STEP) end
  if run.pass < Game.PASSES then
    local left = {}
    for _, m in ipairs(run.list) do
      local entry = cache[m.key]
      if entry and #entry.pending > 0 then
        left[#left + 1] = m
      end
    end
    if #left > 0 then
      run.list, run.pos, run.pass = left, 1, run.pass + 1
      return Later(Game.PAUSE)
    end
  end
  run = nil
  Changed()
end
function Step() ns.Perf.Call("readiness:", "step", Body) end

-- Scores every member of list that has no result yet, a few at a time
function Game.Start(list, selected)
  if not Game.panel or not Game.panel:IsVisible() or not Game.Supported() then return end
  local guild = Game.Check()
  if not guild then return end
  local open, queued, entries = {}, {}, {}
  if run then
    run.selected = selected
    for i = run.pos, #run.list do queued[run.list[i]] = true end
  end
  for _, m in ipairs(list) do
    local entry = cache[m.key]
    local valid = Valid(entry, m)
    if not queued[m] and not valid then open[#open + 1] = m end
    if valid or entry and entry.member == m and entry.r and entry.r.enough then entries[m] = entry end
  end
  if run then
    for _, m in ipairs(open) do run.list[#run.list + 1] = m end
    return entries
  end
  if #open == 0 then return entries end
  run = { guild = guild, list = open, pos = 1, pass = 1, tries = 0, selected = selected }
  Later(0)
  return entries
end

function Game.Stop()
  run, Game.selected = nil, nil
  for key, entry in pairs(cache) do
    if #entry.pending > 0 then dirty[key] = true end
  end
end
function Game.Running() return run ~= nil and #run.list - run.pos + 1 or nil end

local function Forget(key)
  if type(key) ~= "string" or not cache[key] then return end
  dirty[key], cache[key].attempts = true, nil
  Changed()
end
ns.On("GEAR", Forget)
ns.On("TALENTS", Forget)
-- Items came in: members who waited for one of them are scored again
ns.On("GEAR_INFO", function()
  if not next(cache) then return end
  local active, any = Game.Active(), false
  for key, entry in pairs(cache) do
    for _, id in ipairs(entry.pending) do
      if not dirty[key] and (not active or ns.GameGear.IsGone(id) or ns.GameGear.CachedItemInfo(id)) then dirty[key], any = true, true end
    end
  end
  if any then Changed() end
end)
ns.On("ROSTER", function()
  if not Game.guild or not Game.Check() then return end
  for key, entry in pairs(cache) do
    local m = ns.Roster.Find(entry.member.name)
    if not m or m.key ~= key or m.guid ~= entry.member.guid then
      cache[key], dirty[key] = nil, nil
    else
      if entry.member ~= m and #entry.pending > 0 then dirty[key] = true end
      entry.member = m
    end
  end
end)
ns.On("GUILD", function()
  Game.guild = false
  Game.Check()
end)
ns.On("READINESS_SELF", function()
  local me = ns.Roster.Me()
  if me then Forget(me.key) end
end)
