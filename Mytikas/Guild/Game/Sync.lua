-- Sharing profession data between Guildy users on the guild addon channel.
--   SUM  {d = {nameKey = newestTs}}            "this is what I know" (after login)
--   PROF {m = name, p = {["171"] = ProfRec}}   records of one member
--   SUM also carries s = {nameKey = statsTs}, STAT {m = name, s = StatRec} (Core/Stats.lua): statistics
--   of one member, own or read nearby; older Guildy versions ignore both.
--   SUM also carries f = {ownerKey = ts}, FAM {m = owner, f = FamilyRec} (Core/Family.lua): the characters
--   a Guildy user has in the guild (main and twinks); sent only with settings.share, relayed like the rest.
--   SUM also carries b = {at, ts, n} (Core/Bank.lua: newest reading, newest entry, entries), BANK {at, by,
--   money, tabs, logs}: what was read of the guild bank at a banker. Whoever knows more than a summary
--   says offers the entries after its newest one; a reading is shared right after it was taken.
--   SUM also carries j = {n, x, s} (Core/Tenure.lua: join dates known, those from the event log, the sum
--   of their days), JOIN {j = {{name, day, 1 | 0}, ...}}: since when members are in the guild. Whoever
--   sees a summary that differs from what they know offers their dates; both sides end on the same.
--   PROF records carry spec = {id, src, ts} (Core/Specs.lua) where a specialization is known.
--   SUM also carries c = {nameKey = ts}, CD {m = name, c = {ts, cd = {{spellID, readyAt}, ...}}}
--   (Core/Cooldowns.lua): a character's profession cooldowns as read in the game. Own ones are sent only
--   with settings.share, others are relayed like the rest.
--   SUM also carries g = {nameKey = ts}, GEAR {m = name, g = {ts, src, r, x, i = {"slot:id:e:s:l:q", ...},
--   u = {"slot:uniqueID", ...}, t = {"slot:AGILITY=13,...", ...}, b = {"slot:bonusID,bonusID", ...},
--   c = {"group:itemID:n", ...}}} (u, t, b and c optional; older clients ignore them). c (since 1.29.1): the
--   member's own best item per slot, sent by them and relayed with the record; each client checks it with
--   the game (Core/Gear.lua, rec.claim)
--   (Core/Gear.lua): a member's gear item by item, own or read nearby, records younger than 60 days.
--   Own gear only with settings.share; older Guildy versions have no handler for GEAR and drop it.
--   SUM also carries k = {nameKey = ts}, GEAR also k = {ts, src, p = {p1, p2, p3}} (Core/Talents.lua): a
--   member's talent points per tree ride with the gear (no message of their own); a GEAR may carry k
--   without g, which older Guildy versions drop as a GEAR without items. Offered on a summary that names
--   older talents (k), never to a Guildy that sends no k. Own talents only with settings.share.
--   SUM may carry r = {i, n} (since 1.9.2, Core/Protocol.lua SliceOf): too long for one message (a few
--   hundred members on), the summary goes out in n slices, each naming only the members of slice i; b and
--   j ride in every slice and count with the first. A Guildy before it reads a slice as a whole summary
--   and offers too much, at most MAX_OFFERS records of each kind per slice.
--   SUM also carries x = {n, m, s} (Core/Blacklist.lua: entries incl. removed ones, newest event, a
--   checksum of times), with the first slice only; BL {e = {entry, ...}}: entries of the guild's blacklist,
--   one change right away or the whole list (40 entries a message). Whoever sees a summary that knows less
--   offers the whole list once per pair of fingerprints.
--   SUM also carries n = {n, m, s, z} (Core/News.lua: entries, newest, a checksum of times and witnesses,
--   entries with an instance ID: a Guildy before 1.31 sends no z), with
--   the first slice only; NEWS {e = {entry, ...}}: the guild's news, one new entry right away or the whole
--   store (20 entries a message), offered the blacklist's way. Queued behind everything else.
--   SUM also carries h = ts (Core/FameStandard.lua: when the guild standard of the Hall of Fame was published,
--   0 for none), with the first slice only; FAME {h = record}: the whole standard, sent when an officer publishes
--   or removes it and offered to a summary with an older h. Taken from an officer of the receiver's roster only.
--   SUM also carries a = ts (Core/EventHint.lua: when an officer set the guild's sign-up hint for event lines,
--   0 for none), with the first slice only; EVH {a = record}: the hint, sent when an officer sets it and
--   offered to a summary with an older a, the Hall of Fame standard's way. Taken from an officer only.
--   EVR  {k = key}: "I post the guild chat reminder of this event" (Game/Events.lua, Core/Events.lua: title@start);
--   goes first in line, older Guildy versions have no handler and drop it.
--   HI   {q = true}                         "I use Guildy" (q: please answer); every envelope since 0.3
--   carries the sender's addon version (v), so any message marks its sender as a Guildy user.
-- On a SUM, everyone who knows newer data about some member offers it after a random delay, unless
-- someone else sent it first. Own changes are sent right away (debounced). The member's own data is
-- marked "self" by the receiver; everything else counts as "relay". Sending own data can be switched
-- off (settings.share); relaying others still works.
local _, ns = ...
local P, Proto = ns.Professions, ns.Protocol

local Sync = {}
ns.Sync = Sync

-- The game lets an addon send ten messages in a row and then one a second, per prefix; what goes
-- beyond that it drops without a word, and a message that lost a part never arrives. Up to 1.6.1
-- Guildy sent by bytes (about three parts a second), so after a login, when a member who knows little
-- is offered statistics, professions and the bank at once, most of it was lost. Now it counts messages
-- and stays under the game's limit, and what the game still refuses stays in the queue.
local SEND_BURST, SEND_PER_SECOND = 9, 0.9
local EXPIRE_ROOM = 45 -- parts a message can still send at that rate before its receivers give it up
-- receivers drop what they have of a message EXPIRE seconds after its last part (Protocol.AddPart): a message
-- whose next part the game refused for nearly that long starts again from its first part under a new id,
-- at most MAX_RESTARTS times (eggntoast, 2026-12-03: the rest alone never made a message, yet sent() ran)
local RESTART_AFTER, MAX_RESTARTS = Proto.EXPIRE - 10, 2
local queue, allowance, lastRefill, ticker = {}, SEND_BURST, nil, nil -- queue: { { parts, next = index } }
local msgCounter = 0
local assembler = Proto.NewAssembler()
local limiter = Proto.NewLimiter(30, 10)
local seen = {}          -- nameKey -> { ts = newest ts seen on the channel, at = GetTime() } (to skip duplicate offers)
local seenStats = {}     -- same for statistics
local seenFamilies = {}  -- same for families
local seenCooldowns = {} -- same for cooldowns
local seenGear = {}      -- same for gear
local seenTalents = {}   -- same for talents (they ride in GEAR)

-- GetTime() the message being handled began to arrive at (OnAddonMessage), nil outside a handler
local arriving

-- A record of member key, dated ts, went over the channel, its first part at `at` (GetTime(); default: the
-- message being received, else now). A member who logged in after the first part went out never got it.
local function Saw(book, key, ts, at)
  at = at or arriving or GetTime()
  local e = book[key]
  if e and (e.ts > ts or (e.ts == ts and e.at > at)) then return end
  book[key] = { ts = ts, at = at }
end

-- True when a record of key at least as new as ts went over the channel since `since` (GetTime()). Only
-- what began to go out after a summary arrived reached its sender: up to 1.22.1 any send earlier in the
-- session counted, so a record shared once was never offered to a member who logged in afterwards (found in
-- game 2026-11-30: "no one can see my gear", a guild master's gear went out at a change and never again).
-- 1.23.0 and 1.23.1 dated a send by its last part, so a long record on its way when a member logged in
-- counted as theirs although they missed its first parts (found by review 2026-12-03).
local function SentSince(book, key, ts, since)
  local e = book[key]
  return e ~= nil and e.ts >= ts and e.at >= since
end
local seenBank, bankMessages = 0, 0 -- newest bank reading seen on the channel, how many of them
local joinMessages = 0   -- JOIN messages seen on the channel
local joinOffered = {}   -- nameKey of a member -> the state of my dates I offered on their summary
local blacklistMessages = 0 -- BL messages seen on the channel
local blacklistOffered = {} -- nameKey of a member -> "mine|theirs" fingerprints I offered the list on
local newsMessages = 0      -- NEWS messages seen on the channel
local newsOffered = {}      -- nameKey of a member -> "mine|theirs" fingerprints I offered the news on
local fameMessages = 0      -- FAME messages seen on the channel
local rolesMessages = 0     -- EROL messages seen on the channel
local rolesOffered = {}     -- nameKey of a member -> the pair of digests I offered the event roles on
local fameOffered = {}      -- nameKey of a member -> "mine|theirs" times I offered the Hall of Fame standard on
local hintMessages = 0      -- EVH messages seen on the channel
local hintOffered = {}      -- nameKey of a member -> "mine|theirs" times I offered the sign-up hint on
local MAX_BYTES = 14000  -- a message of more parts than Protocol.MAX_PARTS is dropped by its receivers
local warnedNewer = false
local ownTimer
local MAX_OFFERS = 25
local users = {}         -- nameKey -> { name, v = addon version or nil (Guildy before 0.3), at }
local lastHello = -math.huge

function Sync.Register()
  local register = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or rawget(_G, "RegisterAddonMessagePrefix")
  if register then pcall(register, Proto.PREFIX) end
end

-- /guildy sync: what is sent and received, line by line in the chat, until it is switched off again
-- (for finding out why something does not arrive; nothing is stored)
Sync.debug = false
local function Debug(text, ...)
  if Sync.debug then ns.Print("|cff8fb0ffsync|r " .. text:format(...)) end
end
function Sync.ToggleDebug()
  Sync.debug = not Sync.debug
  ns.Print("sync: " .. (Sync.debug and "on. Every message sent and received is listed here; /guildy sync switches it off." or "off"))
  if Sync.debug then
    local guild = ns.GuildData()
    local bank = guild and ns.Bank.Digest(guild.bank)
    ns.Print(("sync: Mytikas %s, bank known: %s, messages waiting: %d"):format(ns.Version(),
      bank and (bank.n .. " entries") or "nothing", #queue))
    if Sync.lastBlocked then ns.Print("sync: the game last stopped an addon here: " .. Sync.lastBlocked) end
    if ns.lastThrottle then ns.Print("sync: the server's last \"too fast\": " .. ns.lastThrottle) end
  end
end

-- The game stopped an addon from doing something ("Interface action failed because of an AddOn"): the
-- last one is remembered and named by /guildy sync, so it shows whether Guildy was the addon
function Sync.OnBlocked(kind, addon, func)
  Sync.lastBlocked = ("%s: %s in %s"):format(kind, tostring(func), tostring(addon))
  Debug("the game stopped an addon: %s", Sync.lastBlocked)
end

-- The current character can be known before its first profession scan adds it to ownChars.
local function IsOwnKey(key)
  local db = ns.DB()
  return (db and type(db.ownChars) == "table" and db.ownChars[key]) or key == ns.Names.Key(ns.PlayerName())
end

local function OwnKeys()
  local db, keys = ns.DB(), { [ns.Names.Key(ns.PlayerName())] = true }
  for key in pairs(db and type(db.ownChars) == "table" and db.ownChars or {}) do keys[key] = true end
  return keys
end

-- Keep ownership at encoding time even if a character is later removed from ownChars.
-- Check again at dispatch in case a relay has since been identified as our own.
local function Personal(message)
  if message.personal then return true end
  if message.key then return IsOwnKey(message.key) end
  if message.summary then
    for key in pairs(OwnKeys()) do
      if message.summary[key] then return true end
    end
  end
  return false
end

local function StopIfEmpty()
  if not queue[1] and ticker then
    ticker:Cancel()
    ticker = nil
  end
end

local shareRevision, guildRevision = 0, 0
local function CancelPersonalTimers()
  shareRevision = shareRevision + 1
  if ownTimer then ownTimer:Cancel() ownTimer = nil end
end

function Sync.SetSharing(enabled)
  if not ns.HasGuildAccess() then return end
  ns.Settings().share = enabled and true or false
  if enabled then return end
  -- Cancel even a partially sent message. A quick off/on must not revive stale payloads or offers.
  CancelPersonalTimers()
  for i = #queue, 1, -1 do
    if Personal(queue[i]) then table.remove(queue, i) end
  end
  StopIfEmpty()
end

ns.On("GUILD", function()
  if not ns.HasGuildAccess() then
    guildRevision = guildRevision + 1
    CancelPersonalTimers()
    queue = {}
    StopIfEmpty()
  end
end)

-- Check every part, including a retry or restart. nil cancels the message, false retries later.
local function RawSend(message)
  if not ns.HasGuildAccess() or ns.Stress.on then return nil end
  if not ns.Settings().share and Personal(message) then return nil end
  local text = message.parts[message.next]
  local send = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or rawget(_G, "SendAddonMessage")
  if not send then return true end
  local ok, result = pcall(send, Proto.PREFIX, text, "GUILD")
  if not ok or type(result) ~= "number" then return true end -- (older clients return nothing or true)
  local codes = rawget(_G, "Enum") and Enum.SendAddonMessageResult or {}
  if result ~= 0 then Debug("the game answered %s to a part", tostring(result)) end
  -- its limit, or addon messages are locked for the moment: later again. Anything else will not get better.
  return not (result == (codes.AddonMessageThrottle or 3) or result == (codes.ChannelThrottle or 8)
    or (codes.AddOnMessageLockdown ~= nil and result == codes.AddOnMessageLockdown))
end

local function NewId()
  msgCounter = msgCounter + 1
  return string.format("%x", ns.Now() % 65536) .. msgCounter
end

local function Pump()
  local now = GetTime()
  allowance = math.min(SEND_BURST, allowance + (now - (lastRefill or now)) * SEND_PER_SECOND)
  lastRefill = now
  while queue[1] and allowance >= 1 do
    local message = queue[1]
    -- an offer that waited: left out when someone else sent the same since (opts.still, Enqueue)
    while message and message.next == 1 and message.still and not message.still() do
      table.remove(queue, 1)
      Debug("dropped %s: someone else sent it while it waited, %d messages still wait", message.kind, #queue)
      message = queue[1]
    end
    if not message then break end
    if message.next > 1 and now - message.lastAt > RESTART_AFTER then
      message.restarts = (message.restarts or 0) + 1
      if message.restarts > MAX_RESTARTS then
        table.remove(queue, 1)
        Debug("given up %s: the game refused its parts too long, %d messages still wait", message.kind, #queue)
        message = nil
      else
        message.parts = Proto.Chunk(NewId(), message.payload)
        message.next, message.began = 1, nil
        Debug("starting %s again: the game refused its parts too long", message.kind)
      end
    end
    if message then
      -- a long message only starts once it can be through before its receivers drop what they have of it
      if message.next == 1 and #message.parts - allowance > EXPIRE_ROOM then break end
      local sent = RawSend(message)
      if sent == nil then
        table.remove(queue, 1) -- cancelled messages do not count as sent (Saw)
        message = nil
      elseif not sent then
        allowance = 0 -- the game's own count is lower than ours: wait
        break
      end
    end
    if message then
      if message.next == 1 then message.began = GetTime() end -- (Saw: who logs in later missed it)
      message.lastAt = GetTime()
      allowance = allowance - 1
      message.next = message.next + 1
      if message.next > #message.parts then
        table.remove(queue, 1)
        Debug("sent %s (%d parts), %d messages still wait", message.kind, #message.parts, #queue)
        if message.sent then ns.SafeCall(message.sent, message.began) end
      end
    end
  end
  StopIfEmpty()
end

-- How many messages wait to be sent (for /guildy debug and tests)
function Sync.Waiting()
  return #queue
end

-- Sends what waits as far as the game's limit allows now (the ticker does that; tests call it)
function Sync.Pump()
  Pump()
end

-- Puts an encoded message in line (nothing when it is too long for its receivers). opts (optional):
-- still() is asked right before its first part goes out, false leaves it out (an offer someone else answered
-- while it waited: after a login the line can be minutes long, found in game 2026-11-30); sent(began) runs once
-- its last part went out, with the GetTime() its first part went out at. key identifies a member record,
-- summary is a set of keys in a SUM slice, personal marks a correction for a character just disowned.
local function Enqueue(kind, payload, opts)
  local message = { parts = Proto.Chunk(NewId(), payload), payload = payload, next = 1, kind = kind,
    still = opts and opts.still, sent = opts and opts.sent, key = opts and opts.key, summary = opts and opts.summary,
    personal = opts and opts.personal }
  message.personal = Personal(message)
  -- receivers drop a message of more parts than that, and Pump never starts one beyond EXPIRE_ROOM: it
  -- would hold up everything behind it for good (a summary of a guild of a thousand, 2026-11-16)
  if #message.parts > math.min(Proto.MAX_PARTS, EXPIRE_ROOM + SEND_BURST) then
    Debug("not sent %s: %d parts, more than its receivers take", kind, #message.parts)
    return
  end
  -- the bank is one small message a member waits for: ahead of the statistics and professions in line
  -- (behind a message that is already on its way)
  local at = #queue + 1
  -- news is worth less than anything else in line: a later message goes ahead of news not yet on its way
  -- (after a login a whole store is twenty messages, gear and statistics must not wait behind it)
  if kind ~= "NEWS" then
    while at > 1 and queue[at - 1].kind == "NEWS" and queue[at - 1].next == 1 do at = at - 1 end
  end
  -- an event reminder claim (EVR) is only worth anything within seconds: first of all
  if kind == "EVR" then
    at = 1
    while queue[at] and (queue[at].next > 1 or queue[at].kind == "EVR") do at = at + 1 end
  elseif kind == "BANK" or kind == "HI" then
    at = 1
    while queue[at] and (queue[at].next > 1 or queue[at].kind == "BANK" or queue[at].kind == "HI" or queue[at].kind == "EVR") do at = at + 1 end
  end
  table.insert(queue, at, message)
  Debug("queued %s: %d parts, place %d of %d", kind, #message.parts, at, #queue)
  Pump()
  if queue[1] and not ticker then ticker = C_Timer.NewTicker(0.25, Pump) end
end

local function SendNow(kind, data, opts)
  if not ns.HasGuildAccess() then return end
  if not IsInGuild() or ns.Stress.on then return end -- (/guildy stress: made-up members stay here)
  Enqueue(kind, Proto.Encode(kind, data, ns.Version()), opts)
end

-- encoding and compressing a message is the expensive part of sending (measured: /guildy perf)
local function Send(kind, data, opts)
  ns.Perf.Call("send", kind, SendNow, kind, data, opts)
end

-- offers (sorted keys) with the summary sender's own and then the player's own character first: the
-- offers stop at MAX_OFFERS in name order, and these two must not wait behind it (found in game
-- 2026-11-14: a member named "wuzuw ..." never got his own record back, so his gear never went out)
local function FirstOffers(offers, senderKey)
  local front = { senderKey, ns.Names.Key(ns.PlayerName()) }
  for f = #front, 1, -1 do
    for i, key in ipairs(offers) do
      if key == front[f] then
        table.remove(offers, i)
        table.insert(offers, 1, key)
        break
      end
    end
  end
  return offers
end

-- Someone holds a newer record of the player's gear or talents than the player's own reading (bnet-sync's
-- carries the last login, while an unchanged reading keeps its time for a day): read and share them anew,
-- once per moment. Only with settings.share; the reading itself is the game's (Game/Gear.lua, Game/Talents.lua).
local ownRefresh
local function RefreshOwnGear()
  if ownRefresh == shareRevision or not ns.Settings().share then return end
  local revision = shareRevision
  ownRefresh = revision
  C_Timer.After(3 + math.random() * 4, function()
    if revision ~= ownRefresh then return end
    ownRefresh = nil
    if revision ~= shareRevision or not ns.Settings().share or not ns.HasGuildAccess() then return end
    if ns.GameTalents then ns.SafeCall(ns.GameTalents.ReadOwn, true) end
    if ns.GameGear then ns.SafeCall(ns.GameGear.ReadOwn, true) end
  end)
end

local function SendMember(key, still)
  local guild = ns.GuildData()
  local record = guild and guild.members[key]
  if not record or not next(record.profs or {}) then return end
  if IsOwnKey(key) and not ns.Settings().share then return end
  local profs = {}
  local any = false
  for skillLine, rec in pairs(record.profs) do
    if rec.src ~= "note" then -- everyone reads guild notes themselves
      profs[tostring(skillLine)] = { ts = rec.ts, src = rec.src, rank = rec.rank, max = rec.max, recipes = rec.recipes,
        spec = rec.spec }
      any = true
    end
  end
  if not any then return end
  local digest = P.Digest({ members = { [key] = record } })
  Send("PROF", { m = record.name, p = profs }, { key = key, still = still, sent = function(at) Saw(seen, key, digest[key] or 0, at) end })
end

-- The summary in slices (Protocol.SliceOf) once it is too long for one message: from a few hundred
-- members on, depending on how much is known of them. A slice has at most SUMMARY_PARTS parts; the
-- slices go out a few seconds apart, so the encoding is no single hitch. Bank and join dates (small)
-- ride in every slice: a Guildy before slices reads each as a whole summary and would offer the bank to
-- one that names none.
local SUMMARY_PARTS = 40          -- (well under what Pump starts and receivers take)
local SUMMARY_ENTRIES = 600       -- entries a slice is planned with; a slice that turns out longer splits
local SUMMARY_GAP = 2             -- seconds between slices
local SUMMARY_MAPS = { "d", "s", "f", "c", "g", "k" }

local function SendSummarySlice(full, i, n)
  if full.guildRevision ~= guildRevision or not ns.HasGuildAccess() or ns.Stress.on then return end
  local slice = n > 1 and { i, n } or nil
  local data = { b = full.b, j = full.j, x = (not slice or i == 0) and full.x or nil,
    n = (not slice or i == 0) and full.n or nil, h = (not slice or i == 0) and full.h or nil,
    a = (not slice or i == 0) and full.a or nil, r = slice }
  -- Timestamps also reveal which characters we track. Preserve other members' digests on opt-out.
  local summary, personal = {}, false
  local share = full.revision == shareRevision and ns.Settings().share
  local own = OwnKeys()
  for _, field in ipairs(SUMMARY_MAPS) do
    local map = Proto.SliceMap(full[field], slice)
    for key in pairs(map) do
      if full.own[key] or own[key] then
        if share then personal = true else map[key] = nil end
      end
      if map[key] then summary[key] = true end
    end
    data[field] = map
  end
  local payload = Proto.Encode("SUM", data, ns.Version())
  if Proto.PartCount(payload) > SUMMARY_PARTS and n < Proto.MAX_SLICES then
    SendSummarySlice(full, i, n * 2)
    SendSummarySlice(full, i + n, n * 2)
    return
  end
  Enqueue("SUM", payload, { summary = summary, personal = personal })
end

function Sync.SendSummary()
  local guild = ns.GuildData()
  if not guild then return end
  ns.EventRoles.Prune(guild, ns.GameEvents.Now()) -- (the roles of events long over go before they are counted)
  -- (b also when nothing of the bank is known yet: "I can take it", so someone offers it)
  local full = { guildRevision = guildRevision, revision = ns.Settings().share and shareRevision, own = OwnKeys(),
    d = P.Digest(guild), s = ns.Stats.Digest(guild), f = ns.Family.Digest(guild),
    b = ns.Bank.Digest(guild.bank) or { at = 0, ts = 0, n = 0 }, j = ns.Tenure.Digest(guild.joined),
    c = ns.Cooldowns.Digest(guild.cooldowns, ns.Now()), g = ns.Gear.Digest(guild.gear, ns.Now()),
    k = ns.Talents.Digest(guild.talents, ns.Now()), x = ns.Blacklist.Digest(guild.blacklist),
    n = ns.News.Digest(ns.GameNews.Fresh()), h = ns.FameStandard.Digest(guild), e = ns.EventRoles.Digest(guild),
    a = ns.EventHint.Digest(guild) }
  local entries = 0
  for _, field in ipairs(SUMMARY_MAPS) do
    for _ in pairs(type(full[field]) == "table" and full[field] or {}) do entries = entries + 1 end
  end
  local n = 1
  while entries > n * SUMMARY_ENTRIES and n < Proto.MAX_SLICES do n = n * 2 end
  ns.Perf.Call("send", "SUM", SendSummarySlice, full, 0, n)
  for i = 1, n - 1 do
    C_Timer.After(i * SUMMARY_GAP, function() ns.Perf.Call("send", "SUM", SendSummarySlice, full, i, n) end)
  end
  if n > 1 then Debug("summary: %d entries in %d slices", entries, n) end
end

-- Since when the members are in the guild, all that is known (a large guild in several messages)
local function SendJoins()
  local guild = ns.GuildData()
  if not guild or type(guild.joined) ~= "table" then return end
  local names = {}
  for _, m in ipairs(ns.Roster.Members()) do names[m.key] = m.fullName end
  for _, list in ipairs(ns.Tenure.Wire(guild.joined, names)) do
    Send("JOIN", { j = list })
  end
  joinMessages = joinMessages + 1
end

-- The blacklist: the given entries (one change) or, without them, the whole list in messages of 40
function Sync.ShareBlacklist(entries)
  if entries then
    -- (deleting the removed list sends many at once: WIRE_ENTRIES a message, as the whole list goes)
    local items = {}
    for _, entry in ipairs(entries) do
      items[#items + 1] = ns.Blacklist.Item(entry)
      if #items == ns.Blacklist.WIRE_ENTRIES then
        Send("BL", { e = items })
        items = {}
      end
    end
    if #items > 0 then Send("BL", { e = items }) end
    return
  end
  local guild = ns.GuildData()
  if not guild then return end
  for _, list in ipairs(ns.Blacklist.Wire(guild.blacklist)) do Send("BL", { e = list }) end
end

-- The guild news: the given entries (new ones) or, without them, the whole store in messages of 20
function Sync.ShareNews(entries)
  if entries then
    local items = {}
    for i, entry in ipairs(entries) do items[i] = ns.News.Item(entry) end
    Send("NEWS", { e = items })
    return
  end
  local book = ns.GameNews.Fresh()
  if not book then return end
  -- what is still in line is left out once someone else's news came (they answered the same summary)
  local before = newsMessages
  local function still() return newsMessages == before end
  for _, list in ipairs(ns.News.Wire(book)) do Send("NEWS", { e = list }, { still = still }) end
end

local function OnNews(data)
  local guild = ns.GuildData()
  if not guild or (ns.Anon and ns.Anon.on) or type(data) ~= "table" then return end
  newsMessages = newsMessages + 1
  if ns.News.Apply(ns.News.Book(guild), data.e, ns.Now()) then ns.Fire("NEWS") end
end

-- The guild standard of the Hall of Fame as this client knows it (one message, it is small)
function Sync.ShareFame()
  local guild = ns.GuildData()
  if not guild or type(guild.fameStandard) ~= "table" then return end
  Send("FAME", { h = guild.fameStandard })
end

-- An officer published (or removed: a record without pages) the guild standard: it counts here at once
-- and goes out to the guild
function Sync.PublishFame(rec)
  local guild = ns.GuildData()
  if not guild or type(rec) ~= "table" then return false end
  guild.fameStandard = rec
  guild.fameSeen = rec.ts -- (what the player sees is what they published)
  ns.Fire("FAME")
  Sync.ShareFame()
  return true
end

-- Before the roster is there nobody counts as officer: standards wait for it (at most 10)
local fameWaiting = {}

local function ApplyFame(rec)
  local guild = ns.GuildData()
  if not guild then return end
  if ns.FameStandard.Apply(guild, rec, ns.Now(), ns.Roster.IsOfficer) then ns.Fire("FAME") end
end

local function OnFame(data)
  local guild = ns.GuildData()
  if not guild or (ns.Anon and ns.Anon.on) or type(data) ~= "table" then return end
  fameMessages = fameMessages + 1
  if #ns.Roster.Members() == 0 then
    if #fameWaiting < 10 then fameWaiting[#fameWaiting + 1] = data.h end
    return
  end
  ApplyFame(data.h)
end

ns.On("ROSTER", function()
  if #fameWaiting == 0 or #ns.Roster.Members() == 0 then return end
  local waiting = fameWaiting
  fameWaiting = {}
  for _, rec in ipairs(waiting) do ns.SafeCall(ApplyFame, rec) end
end)

-- The guild's sign-up hint for event lines in guild chat (Core/EventHint.lua; one message, it is small)
function Sync.ShareEventHint()
  local guild = ns.GuildData()
  if not guild or type(guild.eventHint) ~= "table" then return end
  Send("EVH", { a = guild.eventHint })
end

-- An officer set the hint (or brought Guildy's own back: a record without t): it counts here at once and goes
-- out to the guild
function Sync.PublishEventHint(rec)
  local guild = ns.GuildData()
  if not guild or type(rec) ~= "table" then return false end
  guild.eventHint = rec
  ns.Fire("EVENTS", "hint")
  Sync.ShareEventHint()
  return true
end

-- Before the roster is there nobody counts as officer: hints wait for it (at most 10)
local hintWaiting = {}

local function ApplyEventHint(rec)
  local guild = ns.GuildData()
  if not guild then return end
  if ns.EventHint.Apply(guild, rec, ns.Now(), ns.Roster.IsOfficer) then ns.Fire("EVENTS", "hint") end
end

local function OnEventHint(data)
  local guild = ns.GuildData()
  if not guild or (ns.Anon and ns.Anon.on) or type(data) ~= "table" then return end
  hintMessages = hintMessages + 1
  if #ns.Roster.Members() == 0 then
    if #hintWaiting < 10 then hintWaiting[#hintWaiting + 1] = data.a end
    return
  end
  ApplyEventHint(data.a)
end

ns.On("ROSTER", function()
  if #hintWaiting == 0 or #ns.Roster.Members() == 0 then return end
  local waiting = hintWaiting
  hintWaiting = {}
  for _, rec in ipairs(waiting) do ns.SafeCall(ApplyEventHint, rec) end
end)

-- The roles members chose for guild events (Core/EventRoles.lua): the given choices, or all known ones
function Sync.ShareEventRoles(entries)
  if entries then
    Send("EROL", { e = entries })
    return
  end
  local guild = ns.GuildData()
  if not guild then return end
  local before = rolesMessages
  local function still() return rolesMessages == before end
  for _, list in ipairs(ns.EventRoles.Wire(guild)) do Send("EROL", { e = list }, { still = still }) end
end

-- Before the roster is there nobody counts as officer: choices wait for it (at most 10 messages)
local rolesWaiting = {}

local function ApplyEventRoles(list)
  local guild = ns.GuildData()
  if not guild or type(list) ~= "table" then return end
  local taken = false
  for i = 1, math.min(#list, ns.EventRoles.MAX_WIRE) do
    if ns.EventRoles.Apply(guild, list[i], ns.Now(), ns.GameEvents.RoleAllowed, ns.GameEvents.Now()) then taken = true end
  end
  if taken then ns.Fire("EVENTS", "role") end
end

local function OnEventRoles(data)
  local guild = ns.GuildData()
  if not guild or (ns.Anon and ns.Anon.on) or type(data) ~= "table" then return end
  rolesMessages = rolesMessages + 1
  if #ns.Roster.Members() == 0 then
    if #rolesWaiting < 10 then rolesWaiting[#rolesWaiting + 1] = data.e end
    return
  end
  ApplyEventRoles(data.e)
end

ns.On("ROSTER", function()
  if #rolesWaiting == 0 or #ns.Roster.Members() == 0 then return end
  local waiting = rolesWaiting
  rolesWaiting = {}
  for _, list in ipairs(waiting) do ns.SafeCall(ApplyEventRoles, list) end
end)

-- Claims the guild chat reminder of an event (Game/Events.lua)
function Sync.SendClaim(key)
  Send("EVR", { k = key })
end

local function OnClaim(data, sender)
  ns.GameEvents.OnClaim(data, sender)
end

-- Before the roster is there nobody counts as officer or guild member: messages wait for it (at most 50)
local blacklistWaiting = {}

local function ApplyBlacklist(list)
  local guild = ns.GuildData()
  if not guild then return end
  if ns.Blacklist.Apply(ns.Blacklist.Book(guild), list, ns.Now(), ns.GameBlacklist.Ctx()) then
    ns.Fire("BLACKLIST")
  end
end

local function OnBlacklist(data)
  local guild = ns.GuildData()
  if not guild or (ns.Anon and ns.Anon.on) then return end
  blacklistMessages = blacklistMessages + 1
  if #ns.Roster.Members() == 0 then
    if #blacklistWaiting < 50 then blacklistWaiting[#blacklistWaiting + 1] = data.e end
    return
  end
  ApplyBlacklist(data.e)
end

ns.On("ROSTER", function()
  if #blacklistWaiting == 0 or #ns.Roster.Members() == 0 then return end
  local waiting = blacklistWaiting
  blacklistWaiting = {}
  for _, list in ipairs(waiting) do ns.SafeCall(ApplyBlacklist, list) end
end)

-- The guild bank as far as it is newer than `since` (a time, nil: all of it). Too much for one message:
-- first without the tabs' contents, then fewer entries.
function Sync.ShareBank(since)
  local guild = ns.GuildData()
  local bank = guild and guild.bank
  if type(bank) ~= "table" or not bank.at then return end
  bank = ns.Bank.Get(guild)
  for _, try in ipairs({ { ns.Bank.WIRE_ENTRIES, true }, { ns.Bank.WIRE_ENTRIES, false }, { 80, false }, { 25, false } }) do
    local data = ns.Bank.Excerpt(bank, since, try[1], try[2])
    local size = #Proto.Encode("BANK", data, ns.Version())
    Debug("bank: %d bytes with %d entries at most%s", size, try[1], size > MAX_BYTES and ", too much" or "")
    if size <= MAX_BYTES then
      Send("BANK", data)
      seenBank, bankMessages = math.max(seenBank, bank.at), bankMessages + 1
      return
    end
  end
end

-- The account's characters in this guild as the own family records, one per player on the account
-- (kept while they stay the same). Returns the keys of the records that changed.
local function UpdateOwnFamily()
  local guild, db = ns.GuildData(), ns.DB()
  if not guild or not db then return {} end
  local keys, names = {}, {}
  for _, m in ipairs(ns.Roster.Members()) do
    keys[m.key] = true
    names[m.key] = m.name
  end
  local me = ns.Names.Key(ns.PlayerName())
  guild.families = type(guild.families) == "table" and guild.families or {}
  local changed = {}
  for key, rec in pairs(ns.Family.OwnRecords(db.ownChars, keys, names, guild.families, me, ns.Now())) do
    guild.families[key] = rec
    changed[#changed + 1] = key
  end
  table.sort(changed)
  if #changed > 0 then ns.Fire("FAMILY") end -- the activity scores count the account's characters as one player
  return changed
end

local function SendFamily(ownerKey, still, personal)
  local guild = ns.GuildData()
  local rec = guild and type(guild.families) == "table" and guild.families[ownerKey]
  if type(rec) ~= "table" or not rec.ts then return end
  if IsOwnKey(ownerKey) and not ns.Settings().share then return end
  local owner = guild.members[ownerKey] and guild.members[ownerKey].name or ownerKey
  Send("FAM", { m = owner, f = ns.Family.Wire(rec) },
    { key = ownerKey, personal = personal, still = still, sent = function(at) Saw(seenFamilies, ownerKey, rec.ts, at) end })
end

-- A character's profession cooldowns (own ones only with settings.share)
local function SendCooldowns(key, still)
  local guild = ns.GuildData()
  local rec = guild and type(guild.cooldowns) == "table" and guild.cooldowns[key]
  if type(rec) ~= "table" or type(rec.ts) ~= "number" or type(rec.cd) ~= "table" then return end
  if ns.Now() - rec.ts > ns.Cooldowns.MAX_AGE then return end -- nobody would take it
  if IsOwnKey(key) and not ns.Settings().share then return end
  local member, m = guild.members[key], ns.Roster.Find(key)
  local name = (member and member.name) or (m and ns.Names.Normalize(m.fullName)) or key
  Send("CD", { m = name, c = ns.Cooldowns.Wire(rec) }, { key = key, still = still, sent = function(at) Saw(seenCooldowns, key, rec.ts, at) end })
end

-- Cooldowns of a character changed (the own ones, read in the game): share them
function Sync.ShareCooldowns(key)
  SendCooldowns(key)
end

-- A member's gear and talents, what is known of them (own ones only with settings.share)
local function SendGear(key, still)
  local guild = ns.GuildData()
  if not guild or (IsOwnKey(key) and not ns.Settings().share) then return end
  local rec = type(guild.gear) == "table" and guild.gear[key]
  if type(rec) ~= "table" or type(rec.ts) ~= "number" or type(rec.items) ~= "table" or ns.Now() - rec.ts > ns.Gear.MAX_AGE then
    rec = nil
  end
  local tal = type(guild.talents) == "table" and guild.talents[key]
  if type(tal) ~= "table" or type(tal.ts) ~= "number" or type(tal.trees) ~= "table" or ns.Now() - tal.ts > ns.Talents.MAX_AGE then
    tal = nil
  end
  if not rec and not tal then return end
  local member, m = guild.members[key], ns.Roster.Find(key)
  local name = (member and member.name) or (m and ns.Names.Normalize(m.fullName)) or key
  -- the own character's best item per slot rides along, so every client reaches the same item level
  local claim = IsOwnKey(key) and type(guild.gearBest) == "table" and guild.gearBest[key] or nil
  Send("GEAR", { m = name, g = rec and ns.Gear.Wire(rec, claim) or nil, k = tal and ns.Talents.Wire(tal) or nil },
    { key = key, still = still, sent = function(at)
      if rec then Saw(seenGear, key, rec.ts, at) end
      if tal then Saw(seenTalents, key, tal.ts, at) end
    end })
end

-- Gear or talents of a member changed (own or read nearby): share them
function Sync.ShareGear(key)
  SendGear(key)
end

local function SendStats(key, still)
  local guild = ns.GuildData()
  local record = guild and guild.members[key]
  local stats = record and record.stats
  if type(stats) ~= "table" or not stats.ts or not stats.v then return end
  if IsOwnKey(key) and not ns.Settings().share then return end
  Send("STAT", { m = record.name, s = ns.Stats.Wire(stats) }, { key = key, still = still, sent = function(at) Saw(seenStats, key, stats.ts, at) end })
end

-- Statistics of a member changed (own or read nearby): share them
function Sync.ShareStats(key)
  SendStats(key)
end

-- Data of another member changed (their recipe book was opened through a link): share it
function Sync.Share(key)
  SendMember(key)
end

-- Own data changed: share it a few seconds later (several scans in a row become one message)
function Sync.OwnChanged()
  if ownTimer then ownTimer:Cancel() ownTimer = nil end
  if not ns.Settings().share then return end
  ownTimer = C_Timer.NewTimer(5, function()
    ownTimer = nil
    SendMember(ns.Names.Key(ns.PlayerName()))
  end)
end

-- What this client knows, per member and kind, for comparing with a summary. In a big guild with many
-- Guildy users summaries come in slices from everyone who logs in, and working all of it out anew for
-- each slice (seven passes over a thousand members) was the main cost of receiving them ("quite
-- resource-intensive", 2026-11-29). Each digest is kept DIGEST_KEEP seconds and worked out anew when its
-- data changed (the event below) or was replaced (another table). A digest a moment behind only offers
-- a little too much or too little; the next summary corrects it. Read only, never changed.
local DIGEST_KEEP = 5
local DIGESTS = {
  d = { event = "PROFS", source = function(g) return g.members end, make = function(g) return P.Digest(g) end },
  s = { event = "STATS", source = function(g) return g.members end, make = function(g) return ns.Stats.Digest(g) end },
  f = { event = "FAMILY", source = function(g) return g.members end, make = function(g) return ns.Family.Digest(g) end },
  c = { event = "PROFS", source = function(g) return g.cooldowns end,
    make = function(g) return ns.Cooldowns.Digest(g.cooldowns, ns.Now()) end },
  g = { event = "GEAR", source = function(g) return g.gear end, make = function(g) return ns.Gear.Digest(g.gear, ns.Now()) end },
  k = { event = "TALENTS", source = function(g) return g.talents end,
    make = function(g) return ns.Talents.Digest(g.talents, ns.Now()) end },
}
local digests = {} -- field -> { map, at, guild, source }

local function Known(guild, field)
  local kind, kept = DIGESTS[field], digests[field]
  local source, now = kind.source(guild), GetTime()
  if kept and kept.guild == guild and kept.source == source and now - kept.at < DIGEST_KEEP then return kept.map end
  local map = kind.make(guild)
  digests[field] = { map = map, at = now, guild = guild, source = source }
  return map
end

local function Forget(event)
  for field, kind in pairs(DIGESTS) do
    if kind.event == event then digests[field] = nil end
  end
end
for _, event in ipairs({ "PROFS", "STATS", "FAMILY", "GEAR", "TALENTS" }) do
  ns.On(event, function() Forget(event) end)
end
-- members who left are pruned with the scan, another guild is other data
ns.On("ROSTER", function() digests = {} end)
ns.On("GUILD", function() digests = {} end)

-- Offers are guild broadcasts. A second summary for the same item can
-- reuse the pending timer, but must check coverage since the newest request.
local pendingOffers = {}
ns.On("GUILD", function() pendingOffers = {} end)
local function Offer(kind, key, wait, send)
  if IsOwnKey(key) then
    if not ns.Settings().share then return end
    local revision, personalSend = shareRevision, send
    send = function()
      if revision == shareRevision and ns.Settings().share then personalSend() end
    end
  end
  local pending = pendingOffers
  local id = kind .. ":" .. key
  if not pending[id] then
    pending[id] = send
    C_Timer.After(wait, function()
      local latest = pending[id]
      pending[id] = nil
      if pending == pendingOffers and latest then latest() end
    end)
  else
    pending[id] = send
  end
end

local function OnSummary(data, sender)
  local guild = ns.GuildData()
  if not guild or ns.Names.Same(sender, ns.PlayerName()) then return end
  local senderKey = ns.Names.Key(sender)
  local since = GetTime() -- an offer is left out only for what someone sent after this (SentSince)
  -- a slice of a big guild's summary covers the members of that slice only: what I know is compared
  -- for them alone (else everyone outside it would look missing at the sender)
  local slice = Proto.ValidSlice(data.r)
  local function Mine(map) return Proto.SliceMap(map, slice) end
  local whole = not slice or slice[1] == 0 -- (bank and join dates: once, with the first slice)
  local theirs = type(data.d) == "table" and data.d or {}
  local mine = Mine(Known(guild, "d"))
  local offers = P.Outdated(mine, theirs)
  for i = 1, math.min(#offers, MAX_OFFERS) do
    local key = offers[i]
    local myTs = mine[key]
    Offer("d", key, 2 + math.random() * 6 + i * 0.3, function()
      local function still() return not SentSince(seen, key, myTs, since) end -- someone else already sent it
      if still() then SendMember(key, still) end
    end)
  end
  -- families the same way (older Guildy versions send no f)
  if type(data.f) == "table" then
    local myFamilies = Mine(Known(guild, "f"))
    local famOffers = P.Outdated(myFamilies, data.f)
    for i = 1, math.min(#famOffers, MAX_OFFERS) do
      local key = famOffers[i]
      local myTs = myFamilies[key]
      Offer("f", key, 4 + math.random() * 6 + i * 0.3, function()
        local function still() return not SentSince(seenFamilies, key, myTs, since) end
        if still() then SendFamily(key, still) end
      end)
    end
  end
  -- join dates: one offer for all of them, when the two know different things (an older Guildy sends
  -- no j and could not use them). Once per state and member: a difference that stays (a member only
  -- one of the two has in the roster yet) is not offered again on every summary.
  if whole and type(data.j) == "table" then
    local digest = ns.Tenure.Digest(guild.joined)
    local state = digest.n .. "/" .. digest.x .. "/" .. digest.s
    if digest.n > 0 and ns.Tenure.Differs(digest, data.j) and joinOffered[senderKey] ~= state then
      local before = joinMessages
      C_Timer.After(5 + math.random() * 8, function()
        if joinMessages > before then return end -- someone else sent theirs meanwhile
        joinOffered[senderKey] = state
        SendJoins()
      end)
    end
  end
  -- the blacklist: the whole list once per pair of fingerprints, when this client knows more (a Guildy
  -- before it sends no x and could not use it)
  if whole and type(data.x) == "table" then
    local myList = ns.Blacklist.Digest(guild.blacklist)
    local pair = myList.n .. "/" .. myList.m .. "/" .. myList.s .. "|" .. tostring(data.x.n) .. "/" .. tostring(data.x.m)
      .. "/" .. tostring(data.x.s)
    if ns.Blacklist.Differs(myList, data.x) and ns.Blacklist.Ahead(myList, data.x) and blacklistOffered[senderKey] ~= pair then
      blacklistOffered[senderKey] = pair
      local before = blacklistMessages
      C_Timer.After(7 + math.random() * 8, function()
        if blacklistMessages > before then return end -- someone else sent theirs meanwhile
        Sync.ShareBlacklist()
      end)
    end
  end
  -- the news the same way (a Guildy before them sends no n and could not use them)
  if whole and type(data.n) == "table" then
    local myNews = ns.News.Digest(ns.GameNews.Fresh())
    local pair = myNews.n .. "/" .. myNews.m .. "/" .. myNews.s .. "/" .. myNews.z .. "|" .. tostring(data.n.n) .. "/"
      .. tostring(data.n.m) .. "/" .. tostring(data.n.s) .. "/" .. tostring(data.n.z)
    if ns.News.Differs(myNews, data.n) and ns.News.Ahead(myNews, data.n) and newsOffered[senderKey] ~= pair then
      newsOffered[senderKey] = pair
      local before = newsMessages
      C_Timer.After(12 + math.random() * 8, function()
        if newsMessages > before then return end -- someone else sent theirs meanwhile
        Sync.ShareNews()
      end)
    end
  end
  -- the guild standard of the Hall of Fame: offered to a summary that names an older one (a Guildy before it
  -- sends no h and could not use it), once per pair of times
  if whole and type(data.h) == "number" then
    local myFame = ns.FameStandard.Digest(guild)
    local pair = myFame .. "|" .. data.h
    if myFame > data.h and fameOffered[senderKey] ~= pair then
      fameOffered[senderKey] = pair
      local before = fameMessages
      C_Timer.After(9 + math.random() * 8, function()
        if fameMessages > before then return end -- someone else sent theirs meanwhile
        Sync.ShareFame()
      end)
    end
  end
  -- the guild's sign-up hint the same way (a Guildy before it sends no a and could not use it)
  if whole and type(data.a) == "number" then
    local myHint = ns.EventHint.Digest(guild)
    local pair = myHint .. "|" .. data.a
    if myHint > data.a and hintOffered[senderKey] ~= pair then
      hintOffered[senderKey] = pair
      local before = hintMessages
      C_Timer.After(10 + math.random() * 8, function()
        if hintMessages > before then return end -- someone else sent theirs meanwhile
        Sync.ShareEventHint()
      end)
    end
  end
  -- the event roles the same way (a Guildy before them sends no e and could not use them)
  if whole and type(data.e) == "table" then
    ns.EventRoles.Prune(guild, ns.GameEvents.Now()) -- (counted as the sender counts them: without events long over)
    local myRoles = ns.EventRoles.Digest(guild)
    local pair = myRoles.n .. "/" .. myRoles.m .. "/" .. myRoles.s .. "|" .. tostring(data.e.n) .. "/" .. tostring(data.e.m)
      .. "/" .. tostring(data.e.s)
    if ns.EventRoles.Ahead(myRoles, data.e) and rolesOffered[senderKey] ~= pair then
      rolesOffered[senderKey] = pair
      local before = rolesMessages
      C_Timer.After(11 + math.random() * 8, function()
        if rolesMessages > before then return end -- someone else sent theirs meanwhile
        Sync.ShareEventRoles()
      end)
    end
  end
  -- cooldowns the same way (a Guildy before them sends no c and could not use them)
  if type(data.c) == "table" then
    local myCooldowns = Mine(Known(guild, "c"))
    local cdOffers = P.Outdated(myCooldowns, data.c)
    for i = 1, math.min(#cdOffers, MAX_OFFERS) do
      local key = cdOffers[i]
      local myTs = myCooldowns[key]
      Offer("c", key, 10 + math.random() * 8 + i * 0.5, function()
        local function still() return not SentSince(seenCooldowns, key, myTs, since) end
        if still() then SendCooldowns(key, still) end
      end)
    end
  end
  -- gear the same way, behind the statistics (a Guildy before it sends no g); talents ride with it, offered
  -- where the summary names older ones (a Guildy before them sends no k)
  -- The gear offer sends the talents too: it is left out only when both are covered by what others sent
  -- meanwhile (a Guildy before talents sends newer gear without k, and the talents would wait for the next SUM).
  local gearOffered, talentsWanted, talentOffers = {}, {}, {}
  local myTalents = type(data.k) == "table" and Mine(Known(guild, "k")) or nil
  if myTalents then
    talentOffers = FirstOffers(P.Outdated(myTalents, data.k), senderKey)
    local ownKey = ns.Names.Key(ns.PlayerName())
    if type(data.k[ownKey]) == "number" and data.k[ownKey] > (myTalents[ownKey] or 0) then RefreshOwnGear() end
    for _, key in ipairs(talentOffers) do talentsWanted[key] = myTalents[key] end
  end
  if type(data.g) == "table" then
    local myGear = Mine(Known(guild, "g"))
    local gearOffers = FirstOffers(P.Outdated(myGear, data.g), senderKey)
    local ownKey = ns.Names.Key(ns.PlayerName())
    if type(data.g[ownKey]) == "number" and data.g[ownKey] > (myGear[ownKey] or 0) then RefreshOwnGear() end
    for i = 1, math.min(#gearOffers, MAX_OFFERS) do
      local key = gearOffers[i]
      local myTs, myTal = myGear[key], talentsWanted[key]
      gearOffered[key] = true
      Offer("g", key, 12 + math.random() * 8 + i * 0.5, function()
        local function still()
          return not (SentSince(seenGear, key, myTs, since) and (not myTal or SentSince(seenTalents, key, myTal, since)))
        end
        if still() then SendGear(key, still) end
      end)
    end
  end
  if myTalents then
    local n = 0
    for _, key in ipairs(talentOffers) do
      if not gearOffered[key] and n < MAX_OFFERS then
        n = n + 1
        local myTs = myTalents[key]
        Offer("k", key, 14 + math.random() * 8 + n * 0.5, function()
          local function still() return not SentSince(seenTalents, key, myTs, since) end
          if still() then SendGear(key, still) end
        end)
      end
    end
  end
  -- the guild bank: one offer for all of it. A Guildy before 1.6.0 sends no b and could not use it;
  -- 1.6.0 itself sent no b while it knew nothing of the bank, which is when it needs the offer most
  -- (found 2026-11-12: a member who installed 1.6.0 never got the bank), so its version counts too.
  local myBank = ns.Bank.Digest(guild.bank)
  local theirDigest = type(data.b) == "table" and data.b
    or (Sync.KnowsBank(Sync.UserVersion(sender)) and {} or nil)
  Debug("summary from %s (Mytikas %s): bank %s; mine %s", sender, tostring(Sync.UserVersion(sender)),
    type(data.b) == "table" and ("at " .. tostring(data.b.at) .. ", " .. tostring(data.b.n) .. " entries") or "not named",
    myBank and (myBank.n .. " entries") or "nothing")
  if not whole then
    Debug("bank: slice %d of %d from %s, the first one names the bank", slice[1] + 1, slice[2], sender)
  elseif theirDigest and ns.Bank.Newer(myBank, theirDigest) then
    local theirBank, before = tonumber(theirDigest.ts) or 0, bankMessages
    local wait = 6 + math.random() * 10
    Debug("bank: I know more than %s, offering it in %d s", sender, wait)
    C_Timer.After(wait, function()
      if bankMessages > before and seenBank >= myBank.at then -- someone else sent it meanwhile
        Debug("bank: not sent, someone else shared it meanwhile")
        return
      end
      Sync.ShareBank(theirBank)
    end)
  else
    Debug("bank: no offer to %s (%s)", sender, not theirDigest and "their Mytikas has no Bank tab"
      or not myBank and "I know nothing of the bank" or "they know as much")
  end
  -- statistics the same way (an older Guildy sends no s: then offer nothing, it can't use them)
  if type(data.s) ~= "table" then return end
  local myStats = Mine(Known(guild, "s"))
  local statOffers = P.Outdated(myStats, data.s)
  for i = 1, math.min(#statOffers, MAX_OFFERS) do
    local key = statOffers[i]
    local myTs = myStats[key]
    Offer("s", key, 8 + math.random() * 8 + i * 0.5, function()
      local function still() return not SentSince(seenStats, key, myTs, since) end
      if still() then SendStats(key, still) end
    end)
  end
end

local function OnStats(data, sender)
  local guild = ns.GuildData()
  if not guild or type(data.m) ~= "string" then return end
  if not ns.Roster.IsMember(data.m) and #ns.Roster.Members() > 0 then return end
  local record = ns.Stats.Validate(data.s, ns.Now())
  if not record then return end
  if ns.Names.Same(sender, data.m) then
    record.src = "self"
  elseif record.src == "self" then
    record.src = "relay"
  end
  local key = ns.Names.Key(data.m)
  Saw(seenStats, key, record.ts)
  if ns.Stats.Merge(ns.Store.Member(guild, data.m), record) then
    if ns.GameGear then ns.GameGear.RefreshBest(key) end -- worked out here, never taken from the guild
    ns.Fire("STATS", key)
  end
end

local function OnFamily(data)
  local guild = ns.GuildData()
  if not guild or type(data.m) ~= "string" then return end
  if not ns.Roster.IsMember(data.m) and #ns.Roster.Members() > 0 then return end
  local rec = ns.Family.Validate(data.f)
  if not rec then return end
  local key = ns.Names.Key(data.m)
  Saw(seenFamilies, key, rec.ts)
  if ns.Family.Merge(guild, data.m, rec) then ns.Fire("FAMILY") end
end

local function OnBank(data, sender)
  local guild = ns.GuildData()
  if not guild then return end
  local reading = ns.Bank.Validate(data, sender, ns.Now())
  if not reading then
    Debug("bank from %s: not usable", sender)
    return
  end
  seenBank, bankMessages = math.max(seenBank, reading.at), bankMessages + 1
  local changed = ns.Bank.Apply(ns.Bank.Get(guild), reading)
  Debug("bank from %s: %s", sender, changed and "taken in" or "nothing new in it")
  if changed then ns.Fire("BANK") end
end

local function OnCooldowns(data)
  local guild = ns.GuildData()
  if not guild or (ns.Anon and ns.Anon.on) or type(data.m) ~= "string" then return end
  if not ns.Roster.IsMember(data.m) and #ns.Roster.Members() > 0 then return end
  local rec = ns.Cooldowns.Validate(data.c, ns.Now())
  if not rec then return end
  local key = ns.Names.Key(data.m)
  Saw(seenCooldowns, key, rec.ts)
  if type(guild.cooldowns) ~= "table" then guild.cooldowns = {} end
  if ns.Cooldowns.Merge(guild.cooldowns, key, rec) then ns.Fire("PROFS") end
end

local function OnGear(data, sender)
  local guild = ns.GuildData()
  if not guild or (ns.Anon and ns.Anon.on) or type(data.m) ~= "string" then return end
  if not ns.Roster.IsMember(data.m) and #ns.Roster.Members() > 0 then return end
  -- the talents beside the gear (optional, validated on their own)
  local tal = data.k ~= nil and ns.Talents.Validate(data.k, ns.Now())
  if tal then
    if ns.Names.Same(sender, data.m) then
      tal.src = "self"
    elseif tal.src == "self" then
      tal.src = "relay"
    end
    local key = ns.Names.Key(data.m)
    Saw(seenTalents, key, tal.ts)
    if type(guild.talents) ~= "table" then guild.talents = {} end
    if ns.Talents.Merge(guild.talents, key, tal) then
      ns.Fire("TALENTS", key)
      if key == ns.Names.Key(ns.PlayerName()) then RefreshOwnGear() end -- a newer record of me: my own goes out anew
    end
  end
  local rec = ns.Gear.Validate(data.g, ns.Now())
  if not rec then return end
  if ns.Names.Same(sender, data.m) then
    rec.src = "self"
  elseif rec.src == "self" then
    rec.src = "relay"
  end
  local key = ns.Names.Key(data.m)
  Saw(seenGear, key, rec.ts)
  if type(guild.gear) ~= "table" then guild.gear = {} end
  -- an inspect another Guildy user relayed is kept for good in the best item per slot; what members send
  -- about themselves only counts as the gear they wear now (Core/Gear.lua, Gear.NoteBest)
  if ns.GameGear and rec.src == "seen" then ns.GameGear.NoteBest(guild, key, rec.items) end
  if ns.Gear.Merge(guild.gear, key, rec) then
    if ns.GameGear then ns.GameGear.RefreshBest(key) end
    ns.Fire("GEAR", key)
    if key == ns.Names.Key(ns.PlayerName()) then RefreshOwnGear() end -- a newer record of me: my own goes out anew
  end
end

local function OnJoined(data)
  local guild = ns.GuildData()
  if not guild or (ns.Anon and ns.Anon.on) then return end
  joinMessages = joinMessages + 1
  local known = #ns.Roster.Members() > 0
  local changed = ns.Tenure.Apply(ns.Tenure.Book(guild), data.j, ns.Tenure.Day(ns.Now()), function(name)
    return known and ns.Roster.IsMember(name)
  end)
  if changed then ns.Roster.JoinsChanged() end
end

-- Books read through a profession link are only taken from a Guildy that reads them right: before
-- 1.6.0 the book of the member read before was stored on the next one (Game/TradeSkill.lua), and such a
-- Guildy would hand the wrong data back to everyone who threw it away (Core/Store.lua). What a member
-- shares of themselves is taken from any version.
Sync.LINKS_SINCE = "1.6.0"
function Sync.ReadsLinksRight(version)
  if version == "dev" then return true end
  local order = type(version) == "string" and Proto.CompareVersions(version, Sync.LINKS_SINCE)
  return order ~= nil and order ~= false and order >= 0
end

-- Whether a Guildy of that version takes the guild bank (the Bank tab came with 1.6.0 as well)
function Sync.KnowsBank(version)
  return Sync.ReadsLinksRight(version)
end

local function OnProfessions(data, sender)
  local guild = ns.GuildData()
  if not guild or type(data.m) ~= "string" or type(data.p) ~= "table" then return end
  local key = ns.Names.Key(data.m)
  if not ns.Roster.IsMember(data.m) and #ns.Roster.Members() > 0 then return end
  local fromSelf = ns.Names.Same(sender, data.m)
  local member = ns.Store.Member(guild, data.m)
  local changed = false
  local linksRight = Sync.ReadsLinksRight(Sync.UserVersion(sender))
  for skillText, raw in pairs(data.p) do
    local skillLine = tonumber(skillText)
    local record = P.ValidateRecord(raw)
    if record and not fromSelf and record.src == "link" and not linksRight then record = nil end
    if skillLine and record then
      if fromSelf then
        record.src = "self"
      elseif record.src ~= "link" then
        record.src = "relay"
      end
      Saw(seen, key, record.ts)
      if P.Merge(member, skillLine, record, { isOwnChar = IsOwnKey(key) }) then changed = true end
      -- the specialization has rules of its own; the own characters' come from the game alone
      if not IsOwnKey(key) then
        local rec = member.profs and member.profs[skillLine]
        if ns.Specs.Merge(rec, ns.Specs.Validate(skillLine, raw.spec)) then changed = true end
        if ns.TradeSkill.InferSpec(rec, skillLine) then changed = true end
      end
    end
  end
  if changed then ns.Fire("PROFS") end
end

-- Guildy users seen this session ---------------------------------------------------------------------

local function MarkUser(name, version)
  local key = ns.Names.Key(name)
  local known = users[key]
  local changed = not known or (version and known.v ~= version)
  users[key] = { name = name, v = version or (known and known.v), at = ns.Now() }
  if changed then ns.Fire("USERS") end
  -- a release newer than this one: remembered (settings.newestVersion), so the window keeps saying so
  -- when that member is offline again
  local settings = ns.Settings()
  local newest = ns.Protocol.NewerVersion(ns.Version(), settings.newestVersion, version)
  if newest ~= settings.newestVersion then
    settings.newestVersion = newest
    ns.Fire("VERSION", newest)
  end
end

-- The newest Guildy release seen in the guild when it is newer than this one, else nil
function Sync.NewerVersion()
  local settings = ns.Settings()
  local newest = ns.Protocol.NewerVersion(ns.Version(), settings.newestVersion, nil)
  if newest ~= settings.newestVersion then settings.newestVersion = newest end -- updated since
  return newest
end

-- Addon version of a member who used Guildy this session: "0.3.0", "dev", or "" for a Guildy too
-- old to send its version; nil when not seen
function Sync.UserVersion(name)
  local user = name and users[ns.Names.Key(name)]
  if not user then return nil end
  return user.v or ""
end

local function SendHello(ask)
  lastHello = GetTime()
  Send("HI", { q = ask or nil })
end

-- "I use Guildy" to the guild now (tests)
function Sync.SendHello()
  SendHello()
end

-- Someone logged in and asks who else uses Guildy: answer once, after a random delay (a crowd of
-- Guildy users mustn't answer at the same moment; one answer covers several askers in a row)
local function OnHello(data)
  if not data.q then return end
  C_Timer.After(1 + math.random() * 4, function()
    if GetTime() - lastHello < 5 then return end
    SendHello(false)
  end)
end

local HANDLERS = { SUM = OnSummary, PROF = OnProfessions, STAT = OnStats, FAM = OnFamily, BANK = OnBank, JOIN = OnJoined, CD = OnCooldowns,
  GEAR = OnGear, HI = OnHello, BL = OnBlacklist, EVR = OnClaim, NEWS = OnNews,
  FAME = OnFame, EROL = OnEventRoles, EVH = OnEventHint }

-- CHAT_MSG_ADDON: prefix, text, channel, sender
function Sync.OnAddonMessage(prefix, text, channel, sender)
  if not ns.HasGuildAccess() then return end
  if ns.AnySecret(prefix, text, channel, sender) then return end
  if prefix ~= Proto.PREFIX or channel ~= "GUILD" or not Proto.IsPart(text) then return end
  if ns.Names.Same(sender, ns.PlayerName()) then return end
  -- (GetTime: when its first part came is compared with GetTime() in SentSince)
  local payload, began = Proto.AddPart(assembler, sender, text, GetTime())
  if not payload then return end
  -- the limit before decoding: unpacking is the expensive part, a sender over the limit costs nothing more
  if not Proto.Allow(limiter, sender, ns.Now()) then return end
  local envelope, err = Proto.Decode(payload)
  if not envelope then
    if err == "newer" and not warnedNewer then
      warnedNewer = true
      ns.Print(ns.L.SYNC_NEWER)
    end
    return
  end
  local name = ns.Names.Normalize(sender)
  -- what the handlers fire while this is set redraws the open tab once a second, not per message (UI/Main.lua)
  Sync.receiving = true
  arriving = began
  ns.SafeCall(MarkUser, name, envelope.v)
  local handler = HANDLERS[envelope.t]
  if envelope.t ~= "SUM" and envelope.t ~= "BANK" then Debug("received %s from %s", tostring(envelope.t), name) end
  if handler then ns.SafeCall(handler, envelope.d, name) end
  arriving = nil
  Sync.receiving = false
end

-- After login: say what we know once the roster is there
function Sync.Start()
  MarkUser(ns.PlayerName(), ns.Version())
  local revision = guildRevision
  C_Timer.After(3 + math.random() * 3, function()
    if revision == guildRevision then ns.SafeCall(SendHello, true) end
  end)
  C_Timer.After(10 + math.random() * 10, function()
    if revision ~= guildRevision or not ns.HasGuildAccess() then return end
    local ok, changed = pcall(UpdateOwnFamily)
    ns.SafeCall(Sync.SendSummary)
    if ns.Settings().share then
      local me = ns.Names.Key(ns.PlayerName())
      SendMember(me)
      SendFamily(me)
      for _, key in ipairs(ok and changed or {}) do
        if key ~= me then SendFamily(key) end
      end
    end
  end)
end

-- The players on this account were sorted anew (options, Core/Family.lua): the family records of the
-- account's characters change and go out at once, replacing the ones the guild has
function Sync.OwnPlayersChanged()
  local changed = UpdateOwnFamily()
  ns.Fire("FAMILY")
  for _, key in ipairs(changed) do SendFamily(key) end
  return changed
end

-- "Not mine" in the options: the character is taken out of the account (Family.Disown). Its merged
-- record is replaced by one with its name alone and sent (with settings.share, like the own records),
-- and the account's records that listed it are sent anew. Returns the keys of the records sent.
function Sync.Disown(key)
  local guild, db = ns.GuildData(), ns.DB()
  if not db or type(db.ownChars) ~= "table" or not db.ownChars[key] then return {} end
  local m = ns.Roster.Find(key)
  local name = m and m.name or key
  local rec = ns.Family.Disown(db.ownChars, guild and guild.families, key, name, ns.Now())
  local changed = UpdateOwnFamily()
  if rec and guild then
    guild.families[key] = rec
    if ns.Settings().share then SendFamily(key, nil, true) end
    changed[#changed + 1] = key
  end
  ns.Fire("FAMILY")
  for _, other in ipairs(changed) do
    if other ~= key then SendFamily(other) end
  end
  table.sort(changed)
  return changed
end
