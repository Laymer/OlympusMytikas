-- Real GUILDY encoder, assembler and transport queue, synthetic guild and client.
local ns = {}
local function loadModule(name)
  assert(loadfile("Mytikas/Guild/" .. name .. ".lua"))("Mytikas", ns)
end
loadModule("Libs/json/json")
loadModule("Libs/LibDeflate/LibDeflate")
for _, name in ipairs({ "Names", "Protocol", "Stats", "Gear", "Talents", "Cooldowns", "Family", "Professions",
  "Bank", "Tenure", "News", "Blacklist", "FameStandard", "EventHint", "EventRoles", "Perf" }) do
  loadModule("Core/" .. name)
end

local P = ns.Protocol
local now, access, guild, attempts, accepted, refuse, ticker, timers, refreshed, sync
function UnitName() return "Test", "Owner" end
function GetTime() return now end
function GetServerTime() return 1800000000 + now end
function IsInGuild() return access end
function geterrorhandler() return error end
C_Timer = {}
function C_Timer.NewTicker(_, callback)
  assert(not ticker)
  ticker = { run = callback, Cancel = function() ticker = nil end }
  return ticker
end
function C_Timer.After(_, callback) timers[#timers + 1] = callback end
C_ChatInfo = {}
function C_ChatInfo.SendAddonMessage(prefix, part, channel)
  attempts = attempts + 1
  assert(prefix == "GUILDY" and channel == "GUILD")
  if attempts == refuse then return 3 end -- client throttle
  accepted[#accepted + 1] = part
  return 0
end

local me, alt, other = "test owner", "test alt", "test relay"
local function fixture()
  now, access, attempts, accepted, refuse, ticker, timers, refreshed = 0, true, 0, {}, nil, nil, {}, 0
  GuildyDB = { settings = { share = true }, ownChars = { [me] = true, [alt] = 2 } }
  guild = { members = {}, gear = {}, talents = {}, gearBest = {}, families = {}, cooldowns = {} }
  for _, key in ipairs({ me, alt, other }) do
    local ts = GetServerTime()
    guild.members[key] = { name = key, profs = {}, stats = { ts = ts, v = { [1] = 2 } } }
    guild.gear[key] = { ts = ts, src = key == other and "seen" or "self", items = { [1] = { id = 1001 } } }
    guild.talents[key] = { ts = ts, trees = { 10, 11, 12 } }
    guild.gearBest[key] = { [1] = { [1002] = { n = 1, l = 55 } } }
    guild.families[key] = { ts = ts, chars = { key } }
    guild.cooldowns[key] = { ts = ts, cd = { [123] = ts + 9 } }
  end
  loadModule("Core/Runtime")
  ns.HasGuildAccess = IsInGuild
  ns.GuildData = function() if access then return guild end end
  ns.Stress = { on = false }
  ns.Roster = { Find = function() end }
  ns.GameNews = { Fresh = function() return {} end }
  ns.GameEvents = { Now = GetServerTime }
  ns.GameGear = { ReadOwn = function() refreshed = refreshed + 1 end }
  loadModule("Game/Sync")
  sync = ns.Sync
end

local function drain()
  for _, callback in ipairs(timers) do callback() end
  timers = {}
  for _ = 1, 200 do
    if not ticker then break end
    now = now + 2
    ticker.run()
  end
  assert(sync.Waiting() == 0 and not ticker, "queue did not drain")
end

local function messages()
  local assembler, decoded = P.NewAssembler(), {}
  for _, part in ipairs(accepted) do
    local payload = P.AddPart(assembler, me, part, now)
    if payload then decoded[#decoded + 1] = assert(P.Decode(payload)) end
  end
  assert(not next(assembler.pending), "unexpected partial delivery")
  return decoded
end

local function request(data)
  for _, part in ipairs(P.Chunk("request", P.Encode("SUM", data))) do
    sync.OnAddonMessage(P.PREFIX, part, "GUILD", "Test Peer")
  end
end

-- Reproduce the original leak without using a settings callback. Every raw attempt matters,
-- including the first retry and fragments too short to produce a decoded message.
fixture()
refuse = 1
sync.ShareGear(me)
assert(sync.Waiting() == 1 and attempts == 1 and #accepted == 0)
ns.Settings().share = false
drain()
assert(attempts == 1 and #accepted == 0, "queued personal gear reached the sender after opt-out")

-- A partial message must not continue after a throttle, even after the protocol restart deadline.
for _, delay in ipairs({ 0, P.EXPIRE }) do
  fixture()
  for slot = 1, 18 do
    guild.gear[me].items[slot] = { id = 1000 + slot, u = slot * 1337, b = { slot, slot * 91, slot * 13 } }
  end
  refuse = 2
  sync.ShareGear(me)
  assert(attempts == 2 and #accepted == 1 and sync.Waiting() == 1)
  ns.Settings().share = false
  now = now + delay
  drain()
  assert(attempts == 2 and #accepted == 1, "personal fragment retried or restarted")
end

-- Cancelling through the options path is immediate. The queued relay survives even if sharing
-- is switched back on before the next tick. A fresh request still gets the full personal record.
fixture()
refuse = 1
sync.ShareGear(me)
guild.gear[alt] = nil -- talent-only message
sync.ShareGear(alt)
sync.ShareGear(other)
sync.SendSummary()
assert(sync.Waiting() == 4)
sync.SetSharing(false)
assert(not ns.Settings().share and sync.Waiting() == 1)
sync.SetSharing(true)
drain()
local sent = messages()
assert(#sent == 1 and sent[1].t == "GEAR" and sent[1].d.m == other and not sent[1].d.g.c)
request({ g = { [other] = GetServerTime() } })
drain()
sent = messages()
assert(#sent == 2 and sent[2].t == "GEAR" and sent[2].d.m == me)
assert(sent[2].d.g.c[1] == "1:1002:1" and sent[2].d.k.p[2] == 11)

-- Guard ownership both at encoding and at dispatch. The active character need not have completed
-- a profession scan, and the account's character list can change while a message is in flight.
fixture()
GuildyDB.ownChars[me] = nil
refuse = 1
sync.ShareGear(me)
sync.ShareGear(alt)
sync.ShareGear(other)
GuildyDB.ownChars[alt], GuildyDB.ownChars[other] = nil, true
ns.Settings().share = false
drain()
assert(attempts == 1, "account changes bypassed the personal data check")

-- A new SUM after opt-out carries only other members' timestamps. Queued profession, stat,
-- cooldown, family and gear payloads and an older SUM are subject to the same guard.
fixture()
guild.members[me].profs[171] = { ts = GetServerTime(), src = "self", rank = 1, max = 75 }
refuse = 1
sync.Share(me)
sync.ShareStats(me)
sync.ShareCooldowns(me)
sync.SendSummary()
request({ d = { [me] = GetServerTime() }, f = { [alt] = GetServerTime(), [other] = GetServerTime() } })
assert(#timers == 1)
timers[1]()
timers = {}
assert(sync.Waiting() == 5)
ns.Settings().share = false
sync.ShareGear(me)
sync.SendSummary()
drain()
sent = messages()
assert(#sent == 1 and sent[1].t == "SUM")
for _, field in ipairs({ "d", "s", "f", "c", "g", "k" }) do
  local map = sent[1].d[field]
  assert(not map[me] and not map[alt] and (field == "d" or map[other]), "digest leak in " .. field)
end

-- A newer remote reading schedules an own refresh. An older one schedules a delayed offer.
fixture()
request({ g = { [me] = GetServerTime() + 1, [other] = GetServerTime() } })
assert(#timers == 2)
sync.SetSharing(false)
sync.SetSharing(true)
drain()
assert(attempts == 0 and refreshed == 0, "opt-out revived an old offer or refresh")

-- A large SUM has a delayed second slice containing all three fixture members.
-- A stale slice can still relay other members after opt-out. It cannot cross a guild boundary.
for _, loseGuild in ipairs({ false, true }) do
  fixture()
  assert(P.SliceOf(me, 2) == 1 and P.SliceOf(alt, 2) == 1 and P.SliceOf(other, 2) == 1)
  for i = 1, 600 do guild.gear["member" .. i] = { ts = GetServerTime() } end
  sync.SendSummary()
  assert(#timers == 1 and sync.Waiting() == 0)
  local before = attempts
  if loseGuild then
    sync.Start()
    request({ k = { [me] = GetServerTime() + 1, [other] = GetServerTime() } })
    assert(#timers == 5)
    access = false
    ns.Fire("GUILD")
    access = true
    ns.Fire("GUILD")
  else
    sync.SetSharing(false)
    GuildyDB.ownChars[alt] = nil
    sync.SetSharing(true)
  end
  drain()
  sent = messages()
  if loseGuild then
    assert(attempts == before and refreshed == 0, "delayed work survived guild access loss")
  else
    assert(#sent == 2 and sent[2].d.r[1] == 1 and sent[2].d.g[other])
    assert(not sent[2].d.g[me] and not sent[2].d.k[alt], "stale personal digest in a delayed slice")
  end
end

-- A stale options panel must not mutate saved settings after losing access.
fixture()
access = false
sync.SetSharing(false)
assert(ns.Settings().share == true)
ns.Settings().share = false
sync.SetSharing(true)
assert(ns.Settings().share == false)

-- Guild access can be revoked between send attempts, with or without a guild event.
for _, event in ipairs({ false, true }) do
  fixture()
  refuse = 1
  sync.ShareGear(me)
  sync.ShareGear(other)
  access = false
  if event then ns.Fire("GUILD") access = true end
  drain()
  assert(attempts == 1, "stale guild traffic survived loss of access")
end
print("gear privacy: queued sends, fragments, retries, relays, offers, digests and access checked")

-- Verify that the actual options checkbox reaches the cancellation path.
do
  local env, om, fire = assert(loadfile("tests/addon-load.lua"))("fixture")
  fire("ADDON_LOADED", "Mytikas")
  fire("PLAYER_LOGIN")
  om.UI.OpenGuildTab("professions")
  om.UI.ShowOptions("professions")
  local check = assert(om.UI.Options().Panels.professions.Share)
  local changes, set = 0, om.Sync.SetSharing
  om.Sync.SetSharing = function(on) changes = changes+1; return set(on) end
  for _, on in ipairs({true,false,true}) do
    check:SetChecked(on)
    check:GetScript("OnClick")(check)
    assert(om.Settings().share == on)
  end
  assert(changes == 3, "Professions checkbox bypassed queue cancellation")
  for _, language in ipairs(om.Locale.Languages()) do
    local text = om.LocaleTables[language]
    assert(text.SHARE and text.SHARE_TIP and text.OPTIONS_SHARE_HEAD)
    assert(text.FAQ_SHARE_A:find(text.SHARE, 1, true), language.." refers to the wrong sharing toggle")
  end
end
