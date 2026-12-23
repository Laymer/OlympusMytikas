local OM = _G.Mytikas   -- the framework table from Whitepaper.lua
-- Kill on Sight (KoS) - a guild kill list with bounties owed on trust.
--
-- THE RULE THIS ADDON ENFORCES
--   A bounty is LIVE the moment a member asks for it - no waiting for a bank run. Every bounty is 1g.
--   The requester owes that 1g to the guild bank; the addon keeps the log of who owes what and a
--   manager clears it with /kos paidup <name>. On the kill the bank keeps 30% (30s) and the hunter's
--   70% (70s) joins ONE prize pool for the month; the top hunter wins the whole pool. A human still
--   pays the prize - the addon never moves gold.
--
-- WHAT IT DOES
--   * An enemy player who kills you is added to the guild board automatically (name, class, level,
--     layer, moment) and the death is shared with the guild.
--   * The board is shared live with every guildmate running the addon over the guild addon channel.
--   * Anyone who kills a live target gets the claim recorded; the 70% share joins the month's pool.
--   * Right-click a name (or /kos fund <name>) makes the bounty live at once. /kos owed shows both
--     what members owe the bank and what the bank owes; /kos paidup clears a member's debt.
--
-- WHAT THIS CLIENT ALLOWS (verified against Forever 1.60.1, interface 16001)
--   * The combat-log event is RESTRICTED here: registering it throws "Interface action
--     failed because of an addon" at every login (Mytikas\Wanted.lua:6842-6846 has the taint line).
--     It is never registered.
--   * A death is read from the client's own death recap: PLAYER_DEAD, then
--     C_DeathRecap.HasRecapEvents() / GetRecapEvents(), the rows the game's Death Recap shows; the
--     killing blow is the first row with overkill >= 0. The recap can land after PLAYER_DEAD, so it
--     is retried at 0.3/1/2/4/8 s for that death only, and a 2 s watch asks the same question in
--     case this build raises no PLAYER_DEAD at all. /kos recap dumps exactly what the client gave.
--   * Your own killing blow is the native PARTY_KILL event: (attackerGUID, targetGUID).
--   * Only the victim's own client can prove his death, so every member's client shares its own
--     deaths and the board is the union everyone admitted.
--   * SendChatMessage is BLOCKED outside a real key press or click here (ADDON_ACTION_BLOCKED;
--     Mytikas\ChatHall.lua:61-74 quotes the dev's 2026-11-06 log, GitHub #79/#85). So no silent
--     auto-post to guild chat: the line goes out on your click or typed command, and if the client
--     still refuses it the chat box opens with the line ready for one Enter.
--   * Addon messages ARE allowed from timers: C_ChatInfo.SendAddonMessage(PREFIX, msg, "GUILD"),
--     255 bytes a part, sender at arg 4 of CHAT_MSG_ADDON. That carries the board.
--   * The guild bank is readable, but a bounty no longer waits for a deposit: bounties run on trust
--     and the addon only records who owes what. An addon can never MOVE gold - a deposit or a
--     withdrawal needs the bank frame and a real click - so a human still moves the money.
--   * There is no layer API. Like LayerSwap, the layer is read from a nearby creature's GUID
--     (Creature-0-<server>-<map>-...); the numeric <server> part identifies the layer on Forever.
--
-- Identity: a listed player is his GUID ("Player-<server>-<hex>"); the name is only a label. A kill
-- counts only when the killing blow is a real hostile player: the event ends in _DAMAGE, sourceFlags
-- carries 0x400 (hostile) and 0x40 (player), and the GUID is a Player- one. A pet, an NPC, the
-- environment, a battleground or an arena never count (instances ignored by default).
-- Everything the client does not always give - a float timestamp, a missing event or flag mask, a
-- GUID shape this addon cannot parse - is tolerated: not knowing a detail is never proof that no
-- player killed you. Only a detail that is present AND says otherwise refuses the death.

local ns = _G.Mytikas
ns.PREFIX = "KOS"
ns.VERSION = "1.5.4"

-- Kill/death notices are kept here instead of sprayed into chat. /kos chat replays them.
ns.chatLog = {}
ns.CHAT_LOG_MAX = 50

-- The merged Mytikas window owns the on/off switch. Running this addon on its
-- own always leaves it enabled. One function is used by every event, ticker and command.
ns.Enabled = function()
	if not ns.HasGuildAccess() then return false end
	if MytikasLoaded then return MytikasDB == nil or MytikasDB.kosEnabled ~= false end
	return true
end

local PREFIX = ns.PREFIX
local DEATH_WINDOW = 10
local MSG_MAX = 250
local CHUNK = 210
local SEND_INTERVAL = 1.2
local RETRY_WAIT = { 2, 4, 8, 15, 30 }
local HELLO_EVERY = 600
local MAX_ENTRIES = 120
local MAX_TOMBSTONES = 200
local MAX_VICTIMS = 6
local MAX_CLAIMS = 6
local MAX_QUEUE = 300
local MAX_NAME = 40
local MAX_REASON = 70
local DEFAULT_REWARD = 10000        -- copper: 1g, what every bounty asks for
local DEFAULT_CUT = 30              -- percent the bank keeps from a bounty (the other 70% is pooled)
local REFUND_DAYS = 30              -- an unclaimed bounty goes back to its payer after this long
local OFFICER_REMIND = 900          -- seconds between "the bank still owes" reminders in chat
local OFFICER_LIST = 3              -- payments named in one officer-chat line before "+N more"
local SPOT_GRID = 1000              -- a last-known map point is shared in tenths of a percent
local PIN_TTL = 1800                -- map pins retire 30 minutes after the last sighting
local LAYER_TTL = 3600              -- a layer reading is only true for this long; then it is unknown

-- One table holds the map helpers and the map-pin state. Lua 5.1 gives the main chunk only 200
-- local slots; separate locals for every helper pushed this file past that ceiling.
local MapLib = {}
MapLib.pinDirty = true
MapLib.pinPool = {}
MapLib.active = {}
MapLib.pinArt = "Interface\\AddOns\\Mytikas\\Media\\bounty"
MapLib.showFlag = (type(HBD_PINS_WORLDMAP_SHOW_CONTINENT) == "number"
	and HBD_PINS_WORLDMAP_SHOW_CONTINENT) or 2
MapLib.pinCount = 0
MapLib.worldCount = 0

-- One table holds the monthly-board helpers: Lua 5.1 gives the main chunk only 200 local slots.
local Board = { week = 7 * 86400 }
MapLib.miniCount = 0

-- ============================================================================ small helpers

local function Secret(...)
	if type(issecretvalue) ~= "function" then return false end
	for i = 1, select("#", ...) do
		local ok, yes = pcall(issecretvalue, (select(i, ...)))
		if not ok or yes then return true end
	end
	return false
end

local function Ask(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if not ok or Secret(v) then return nil end
	return v
end

local function Num(v, lo, hi)
	if v == nil or Secret(v) then return nil end
	local ok, n = pcall(tonumber, v)
	if not ok or type(n) ~= "number" or n ~= n then return nil end
	if n ~= math.floor(n) or n < lo or n > hi then return nil end
	return n
end

local function Plain(s)
	if type(s) ~= "string" then return nil end
	return (s:gsub("[|%c]", ""))
end

local function Clean(s, max)
	s = Plain(tostring(s or ""))
	if not s then return "" end
	s = s:gsub("[~,;@]", " ")
	s = s:gsub("%s+", " ")
	s = s:match("^%s*(.-)%s*$") or ""
	if max and #s > max then s = s:sub(1, max) end
	return s
end

-- Display form of a guild member's name: first name only (the person
-- who set the bounty, the hunter, the victim). Bounty targets keep
-- their full first-and-last name on screen. Full names stay in
-- saved data and on the wire (whispers and invites need them); only
-- these labels are shortened.
ns.ShortName = function(full)
	if type(full) ~= "string" then return "" end
	return full:match("^%S+") or full
end

local function HasBit(v, b)
	if type(v) ~= "number" then return false end
	return math.floor(v / b) % 2 == 1
end

local function Clock()
	return math.floor(tonumber(Ask(GetServerTime) or Ask(time)) or 0)
end

-- The leaderboard month comes from server time in UTC, so every guildmate agrees where a month
-- ends even when a PC clock is wrong. A guarded fallback keeps an odd client from breaking onboard.
function Board.BoardMonth(at)
	at = math.floor(tonumber(at) or 0)
	if at > 0 then
		if type(os) == "table" and type(os.date) == "function" then
			local ok, value = pcall(os.date, "!%Y-%m", at)
			if ok and type(value) == "string" and value:match("^%d%d%d%d%-%d%d$") then return value end
		end
		-- The game client also offers a plain date() global; use it when os is unavailable.
		if type(date) == "function" then
			local ok, value = pcall(date, "!%Y-%m", at)
			if ok and type(value) == "string" and value:match("^%d%d%d%d%-%d%d$") then return value end
		end
	end
	return "unknown"
end

local function Mono() return (Ask(GetTime) or 0) end

local function Money(copper)
	copper = math.floor(tonumber(copper) or 0)
	if copper <= 0 then return "0g" end
	local g = math.floor(copper / 10000)
	local s = math.floor((copper % 10000) / 100)
	local c = copper % 100
	if g > 0 and s > 0 then return ("%dg %ds"):format(g, s) end
	if g > 0 then return ("%dg"):format(g) end
	if s > 0 then return ("%ds"):format(s) end
	return ("%dc"):format(c)
end

local function Left(seconds)
	seconds = math.max(0, math.floor(tonumber(seconds) or 0))
	local d = math.floor(seconds / 86400)
	local h = math.floor((seconds % 86400) / 3600)
	local m = math.floor((seconds % 3600) / 60)
	if d > 0 then return ("%dd %dh"):format(d, h) end
	if h > 0 then return ("%dh %dm"):format(h, m) end
	return ("%dm"):format(math.max(1, m))
end

local COLORS = {
	WARRIOR = "c79c6e", PALADIN = "f58cba", HUNTER = "abd473", ROGUE = "fff569",
	PRIEST = "ffffff", DEATHKNIGHT = "c41f3b", SHAMAN = "0070de", MAGE = "69ccf0",
	WARLOCK = "9482c9", MONK = "00ff96", DRUID = "ff7d0a", DEMONHUNTER = "a330c9",
	EVOKER = "33937f",
}

local function ClassCode(name)
	if type(name) ~= "string" then return "" end
	local code = name:upper():gsub("[^A-Z]", "")
	if COLORS[code] then return code end
	return ""
end

local function ClassColor(entry)
	local hex = COLORS[entry and entry.class or ""] or "ffffff"
	return "|cff" .. hex
end

local function RawSay(text)
	if type(DEFAULT_CHAT_FRAME) == "table" and DEFAULT_CHAT_FRAME.AddMessage then
		local line = "|cffffffff[KoS]|r " .. text
		if ns.HoldLocal and ns.HoldLocal(line) then return end
		DEFAULT_CHAT_FRAME:AddMessage(line)
	end
end

local function Say(fmt, ...)
	local text = select("#", ...) > 0 and fmt:format(...) or fmt
	RawSay(text)
end

-- A death or bounty notice is history, not a command reply: store it and stay quiet.
local function Notice(fmt, ...)
	local text = select("#", ...) > 0 and fmt:format(...) or fmt
	ns.chatLog[#ns.chatLog + 1] = text
	if #ns.chatLog > ns.CHAT_LOG_MAX then table.remove(ns.chatLog, 1) end
end

local realmCache
local function Realm()
	local r = Ask(GetNormalizedRealmName) or Ask(GetRealmName)
	if type(r) ~= "string" or r == "" then r = realmCache end
	if type(r) ~= "string" or r == "" then
		-- last resort: the realm part of our own unit name (nil on a single-realm client)
		local _, ur = Ask(UnitName, "player")
		if type(ur) == "string" and ur ~= "" then r = ur end
	end
	if type(r) ~= "string" or r == "" then return "?" end
	realmCache = r
	return (r:gsub("[%s%-]", ""))
end

local function GroupOf(realm)
	local rules = type(realm) == "string" and realm:match("^CAMWOW%u%u%d+Realm%d+(%a+)$")
	if rules then return "CAMWOW" .. rules end
	return realm or "?"
end

local function Faction()
	local f = Ask(UnitFactionGroup, "player")
	if f == "Horde" or f == "Alliance" then return f end
	return "?"
end

local function Scope()
	return GroupOf(Realm()) .. "|" .. Faction()
end

local function Guid(guid)
	if Secret(guid) then return nil end
	if type(guid) ~= "string" or #guid > 64 then return nil end
	local server, id = guid:match("^Player%-(%d+)%-(%x+)$")
	-- (no upper bound on the id: this server's ids are not guaranteed to be 16 hex digits, and a
	-- longer one is still the same player.)
	if not server or #id < 8 then return nil end
	return "Player-" .. server .. "-" .. id:upper()
end

local function NameFromGUID(guid)
	local ok, _, _, _, _, _, name, realm = pcall(GetPlayerInfoByGUID, guid)
	if not ok or type(name) ~= "string" or name == "" then return nil end
	if Secret(name, realm) then return nil end
	name = Clean(name, MAX_NAME)
	if type(realm) == "string" and realm ~= "" and realm:find("%a")
		and not realm:match("^CAMWOW") and realm:lower() ~= (Ask(GetRealmName) or ""):lower() then
		name = Clean(name .. " " .. realm, MAX_NAME)
	end
	return name ~= "" and name or nil
end

local function ClassFromGUID(guid)
	local ok, _, english = pcall(GetPlayerInfoByGUID, guid)
	if not ok or type(english) ~= "string" or Secret(english) then return nil end
	local code = ClassCode(english)
	return code ~= "" and code or nil
end

local function SameName(a, b)
	a, b = Plain(a), Plain(b)
	if type(a) ~= "string" or type(b) ~= "string" then return false end
	a, b = a:lower():gsub("%-", " "), b:lower():gsub("%-", " ")
	a, b = a:gsub("%s+", " "), b:gsub("%s+", " ")
	return a == b or a:match("^(%S+)") == b:match("^(%S+)")
end

local function Units()
	local list = { "player", "target", "focus", "mouseover", "party1", "party2", "party3", "party4" }
	for i = 1, 40 do list[#list + 1] = "nameplate" .. i end
	return list
end

local function GuidForName(name)
	for _, unit in ipairs(Units()) do
		if Ask(UnitIsPlayer, unit) then
			local shown = Ask(UnitFullName, unit) or Ask(UnitName, unit)
			if SameName(shown, name) then
				local guid = Guid(Ask(UnitGUID, unit))
				if guid then return guid end
			end
		end
	end
	return nil
end

local function MyName()
	local name = Ask(UnitFullName, "player") or Ask(UnitName, "player")
	if type(name) == "string" and name ~= "" then return Clean(name, MAX_NAME) end
	return "someone"
end

-- Only the guild master and the Valar rank may remove rows or clear what the bank owes. Everybody
-- else can still add a name, fund a bounty, announce it and read the board. These live on Board
-- rather than as more top-level locals (Lua 5.1's main chunk is at its 200-local ceiling).
Board.MANAGER_RANK = "Valar"
Board.DENIED = "only the guild master or " .. Board.MANAGER_RANK ..
	" can remove entries or clear what the bank owes"

-- Forever sends both "First Last" and "First-Last". A local realm suffix
-- can also look like a surname. Check both readings against the entire roster
-- and grant authority only when exactly one row matches.
function Board.SenderKeys(name, realm)
	if Secret(name) or type(name) ~= "string" or not name:find("%S") then return nil end
	name = ns.Names.Lower(name)
	local stem, suffix = name:match("^(.+)%-([^%-]+)$")
	local alias
	if suffix == realm then alias = stem:gsub("%-", " ", 1) end
	if not name:find(" ", 1, true) then name = name:gsub("%-", " ", 1) end
	return name, alias
end

-- Cache the result for a digest burst. Guild and roster events clear the cache.
local rankOfCache, rankOfCacheAt = {}, 0
Board.RankOf = function(name)
	local realm = ns.Names.Lower(Realm())
	local key, alias = Board.SenderKeys(name, realm)
	if not key then return nil end
	if type(GetNumGuildMembers) ~= "function" or type(GetGuildRosterInfo) ~= "function" then return nil end
	local now = Mono()
	if now - rankOfCacheAt > 10 then rankOfCache, rankOfCacheAt = {}, now end
	local cacheKey = realm .. "|" .. name
	local hit = rankOfCache[cacheKey]
	if hit then return hit.r, hit.i end
	local count = Num(Ask(GetNumGuildMembers), 1, 5000)
	if not count then return nil end
	local found = {}
	for i = 1, count do
		local ok, member, rank, index = pcall(GetGuildRosterInfo, i)
		if not ok then return nil end
		local full, alternate = Board.SenderKeys(member, realm)
		if not full then return nil end
		if full == key or full == alias or (alternate and (alternate == key or alternate == alias)) then
			if found.r or Secret(rank, index) or type(rank) ~= "string" or not rank:find("%S")
				or type(index) ~= "number" or not Num(index, 0, 9) then return nil end
			found.r, found.i = rank, index
		end
	end
	rankOfCache[cacheKey] = found
	return found.r, found.i
end

-- A remote message never inherits this character's rank, even on a leader's client.
function Board.CanManageSender(sender)
	if not ns.HasGuildAccess() then return false end
	local rank, index = Board.RankOf(sender)
	return index == 0 or (rank ~= nil and rank:lower() == Board.MANAGER_RANK:lower())
end

function Board.CanManage(...)
	if select("#", ...) > 0 then return Board.CanManageSender(...) end
	return ns.HasLeadershipAccess()
end

-- ============================================================================ saved data

local db
local clock = 0

local DEFAULTS = {
	defaultReward = DEFAULT_REWARD,
	cutPercent = DEFAULT_CUT,
	refundDays = REFUND_DAYS,
	officerMode = "auto",
	ignoreInstances = true,
	share = true,
	notices = true,
	warnNearby = true,
	minimap = true,
	minimapAngle = 210,
}

-- Keep valid entries on both sides of a hole in a legacy list. The length
-- operator alone can stop at the first gap and lose an existing claim.
function Board.RepairList(list, claims)
	if type(list) ~= "table" then return {} end
	local keys, highest, valid = {}, 0, true
	for k, value in pairs(list) do
		local name = value
		if claims then name = type(value) == "table" and value.name end
		if type(k) == "number" and k > 0 and k % 1 == 0
			and type(name) == "string" and name:find("%S") then
			keys[#keys + 1] = k
			highest = math.max(highest, k)
		else
			valid = false
		end
	end
	if valid and #keys == highest then return list end
	table.sort(keys)
	local result = {}
	for i, k in ipairs(keys) do result[i] = list[k] end
	return result
end

local function Init()
	if type(KillOnSightDB) ~= "table" then KillOnSightDB = {} end
	db = KillOnSightDB
	for k, v in pairs(DEFAULTS) do
		if db[k] == nil then db[k] = v end
	end
	-- The old saved toggle is gone. The guild master and Valar are the only board authorities;
	-- keeping a stale flag would only make an old profile look like it still does something.
	db.master = nil
	if not db.monthBounties then
		if tonumber(db.refundDays) == 7 then db.refundDays = REFUND_DAYS end
		db.monthBounties = true
	end
	-- One-time move to the new terms: a 30% bank cut and a 3g ask. Deliberately custom values
	-- (anything other than the old defaults) are left alone. The v147 flag puts back a profile
	-- that briefly saw the discarded 40% cut.
	if not db.v140Migrated then
		if tonumber(db.cutPercent) == 10 then db.cutPercent = 30 end
		if tonumber(db.defaultReward) == 50000 then db.defaultReward = 30000 end
		db.v140Migrated = true
	end
	if not db.v147Migrated then
		if tonumber(db.cutPercent) == 40 then db.cutPercent = 30 end
		db.v147Migrated = true
	end
	if type(db.scopes) ~= "table" then db.scopes = {} end
	if type(db.bank) ~= "table" then db.bank = {} end
	-- 1.2.0: flat 1g bounties, live on request. Old 3g asks move to 1g; a previously pending job
	-- keeps its name on the board but is no longer a half-state, and any live bounty now records a
	-- debt owed by the requester until a manager marks it paid.
	if not db.v120Migrated then
		if tonumber(db.defaultReward) == 30000 then db.defaultReward = 10000 end
		for _, scope in pairs(db.scopes) do
			local entries = type(scope) == "table" and type(scope.entries) == "table" and scope.entries or nil
			if entries then
				for _, e in pairs(entries) do
					if type(e) == "table" then
						e.job = nil
						if not e.paid and not e.refunded then
							e.want = DEFAULT_REWARD
							if (tonumber(e.funded) or 0) > 0 then
								e.funded = DEFAULT_REWARD
								-- the old model took the deposit at the guild bank before the
								-- bounty went live, so a migrated funded ask is already paid up
								e.paidUp = true
							end
						end
					end
				end
			end
		end
		db.v120Migrated = true
	end
	-- One-time move to a flat ask: every bounty is 3g, with no +5g for further kills.
	if not db.v146Migrated then
		db.killBonus = 0 -- left in old profiles only; never read again
		local ask = tonumber(db.defaultReward) or DEFAULT_REWARD
		for _, scope in pairs(db.scopes) do
			local entries = type(scope) == "table" and type(scope.entries) == "table" and scope.entries or nil
			if entries then
				for _, e in pairs(entries) do
					if type(e) == "table" and (tonumber(e.kills) or 0) > 1 and not e.paid and not e.refunded then
						e.want = math.max(ask, tonumber(e.funded) or 0)
					end
				end
			end
		end
		db.v146Migrated = true
	end
	-- An old guildmate can replay a row with a 3g ask long after the one-time migration has run.
	-- Keep the flat 1g rule on EVERY load, so a stale synced row can never put the old price back.
	-- Settled rows keep their historical ask: their story is already told.
	for _, scope in pairs(db.scopes) do
		local entries = type(scope) == "table" and type(scope.entries) == "table" and scope.entries or nil
		if entries then
			for _, e in pairs(entries) do
				if type(e) == "table" then
					-- The migration flags predate the lists, including on settled rows.
					e.stamp = tonumber(e.stamp) or 0
					e.victims = Board.RepairList(e.victims, false)
					e.claims = Board.RepairList(e.claims, true)
					if not e.paid and not e.refunded and not e.refundDue then
						if (tonumber(e.want) or 0) > DEFAULT_REWARD then e.want = DEFAULT_REWARD end
						if (tonumber(e.funded) or 0) > DEFAULT_REWARD then e.funded = DEFAULT_REWARD end
					end
				end
			end
		end
	end
	clock = tonumber(db.clock) or 0
	return db
end

local function DB(reload)
	-- SavedVariables are account-wide. Defer migration until guild identity
	-- is available and never expose the cached board to an unrelated alt.
	if not ns.HasGuildAccess() then
		return setmetatable({scopes = {}, bank = {}}, {__index = DEFAULTS})
	end
	if reload or not db then Init() end
	return db
end

-- Defined here, after DB and MapLib exist, so the shell's button can stop every
-- part of KoS without the addon throwing on a not-yet-declared helper.
ns.SetEnabled = function(on)
	on = on and true or false
	if MytikasLoaded then
		MytikasDB = MytikasDB or {}
		MytikasDB.kosEnabled = on
	else
		DB().kosEnabled = on
	end
	ns.warned = {}
	MapLib.pinDirty = true
	if not on then
		Board.DiscardPending()
		pcall(MapLib.Release, nil)
	elseif Board.PrepareScope then
		Board.PrepareScope()
	end
	if ns.RefreshMarks then pcall(ns.RefreshMarks) end
	return on
end

local function Store()
	local d = ns.HasGuildAccess() and DB() or { scopes = {} }
	local scope = Scope()
	local s = d.scopes[scope]
	if type(s) ~= "table" then
		s = { entries = {}, removed = {}, ver = 1 }
		d.scopes[scope] = s
	end
	if type(s.entries) ~= "table" then s.entries = {} end
	if type(s.removed) ~= "table" then s.removed = {} end
	if type(s.deaths) ~= "table" then s.deaths = {} end
	if type(s.audit) ~= "table" then s.audit = {} end
	if type(s.bank) ~= "table" then
		s.bank = { escrowed = 0, paid = 0, cut = 0, pool = 0, refunded = 0, float = 0, at = 0 }
	end
	if type(s.bank.pool) ~= "number" then s.bank.pool = 0 end
	if type(s.board) ~= "table" then s.board = {} end
	if type(s.board.ledger) ~= "table" then s.board.ledger = {} end
	if type(s.board.history) ~= "table" then s.board.history = {} end
	if type(s.board.award) ~= "table" then s.board.award = {} end
	s.board.month = type(s.board.month) == "string" and s.board.month or ""
	return s
end

local QueueRefreshMarks -- forward: the coalesced rescan lives with the
                        -- nameplate events further down the file
local kosNameMapCache, kosNameMapAt = nil, 0
local function Bump(entry)
	kosNameMapCache = nil
	clock = clock + 1
	entry.stamp = clock
	DB().clock = clock
	-- A funding, removal or sync can change "is this nearby player wanted?" without any
	-- nameplate event firing. Coalesced with the plate-event rescans; pinDirty is set
	-- where a spot actually changes, because a stamp bump moves no map pin.
	QueueRefreshMarks()
end

local function Observe(stamp)
	stamp = tonumber(stamp)
	if stamp and stamp > clock then
		clock = math.floor(stamp)
		DB().clock = clock
	end
end

local function Entry(guid)
	if not guid then return nil end
	local e = Store().entries[guid]
	if type(e) == "table" and e.guid then return e end
	return nil
end

local function AddUnique(list, value, max)
	if type(list) ~= "table" or type(value) ~= "string" or value == "" then return end
	for i = 1, #list do if list[i] == value then return end end
	list[#list + 1] = value
	while #list > (max or 8) do table.remove(list, 1) end
end

local function AddClaim(entry, name, at)
	name = Clean(name, MAX_NAME)
	if name == "" then return false end
	entry.claims = Board.RepairList(entry.claims, true)
	for i = 1, #entry.claims do
		if entry.claims[i].name == name then
			entry.claims[i].at = at
			return false
		end
	end
	entry.claims[#entry.claims + 1] = { name = name, at = at }
	while #entry.claims > MAX_CLAIMS do table.remove(entry.claims, 1) end
	return true
end

-- Age is based on the original event, never on when a sync was received.
-- Expiry is not an officer deletion: the same player can kill again tomorrow.
function Board.Ordinary(e)
	return not (e.kos or e.paid or e.refundDue or e.refunded)
		and (tonumber(e.funded) or 0) == 0 and not (type(e.claims) == "table" and next(e.claims))
end

function Board.Expired(e, now)
	local at = ns.KillTime(e)
	return at > 0 and at <= now - Board.week and Board.Ordinary(e)
end

function Board.MonthTerm(e)
	if (tonumber(e.funded) or 0) > 0 and not (e.paid or e.refundDue or e.refunded)
		and (e.refundDays == nil or (tonumber(e.refundDays) == 7 and tonumber(DB().refundDays) ~= 7)) then
		e.refundDays = REFUND_DAYS
	end
end

function Board.CleanScopes(now)
	local changed = false
	for _, scope in pairs(DB().scopes) do
		local entries = type(scope) == "table" and scope.entries
		if type(entries) == "table" then
			for id, e in pairs(entries) do
				if type(e) == "table" then
					Board.MonthTerm(e)
					if Board.Expired(e, now) then
						entries[id] = nil
						changed = true
					end
				end
			end
		end
	end
	if changed then
		MapLib.pinDirty = true
		if QueueRefreshMarks then QueueRefreshMarks() end
	end
	return changed
end

local function Trim()
	local s = Store()
	-- The capacity limit applies only to ordinary rows. Never make a
	-- permanent deletion marker just to make space for a newer report.
	local ids = {}
	for guid, e in pairs(s.entries) do
		if Board.Ordinary(e) then ids[#ids + 1] = guid end
	end
	if #ids > MAX_ENTRIES then
		table.sort(ids, function(a, b)
			local ta, tb = ns.KillTime(s.entries[a]), ns.KillTime(s.entries[b])
			if ta == tb then return a < b end
			return ta < tb
		end)
		for i = 1, #ids - MAX_ENTRIES do s.entries[ids[i]] = nil end
		MapLib.pinDirty = true
	end
	local removed, seen = {}, 0
	for guid in pairs(s.removed) do seen = seen + 1 removed[#removed + 1] = guid end
	if seen > MAX_TOMBSTONES then
		table.sort(removed)
		for i = 1, seen - MAX_TOMBSTONES do s.removed[removed[i]] = nil end
	end
end

-- ============================================================================ bounty arithmetic

local function CutOf(funded)
	local pct = math.max(0, math.min(50, tonumber(DB().cutPercent) or 0))
	return math.floor((tonumber(funded) or 0) * pct / 100)
end

-- The hunter's 70% is not paid when the kill happens: it joins this month's one prize pool.
-- The name is kept so old profiles and diagnostics still read the same way.
local function PayoutOf(funded)
	funded = math.floor(tonumber(funded) or 0)
	return funded - CutOf(funded)
end

-- When an unclaimed bounty has to go back. A claim stops the clock: the money is owed to the killer
-- from then on, and only a human paying him (or /kos refund) settles it. Once the refund is decided
-- it has no clock left: it waits for a human, not for a date.
local function RefundDue(e, checkExpiry)
	if not e or e.paid or e.refunded or (e.refundDue and not checkExpiry) then return nil end
	if (tonumber(e.funded) or 0) <= 0 then return nil end
	if e.claims and #e.claims > 0 then return nil end
	local days = tonumber(e.refundDays) or tonumber(DB().refundDays) or 0
	if days <= 0 then return nil end
	local at = tonumber(e.fundedAt) or 0
	local now = Clock()
	if at <= 0 or now <= 0 then return nil end
	if at > now + 120 then return nil end -- a clock that disagrees with the server proves nothing
	return at + days * 86400
end

-- live / claimed / paid / refund due / refunded / unfunded. There is no pending half-state any
-- more: a request makes the bounty live at once, and a plain death with no request stays unfunded.
local function StateOf(e)
	if not e then return "unfunded" end
	if e.paid then return "paid" end
	if e.refunded then return "refunded" end
	if e.refundDue then return "refunddue" end
	local funded = tonumber(e.funded) or 0
	if funded <= 0 then return "unfunded" end
	if e.claims and #e.claims > 0 then return "claimed" end
	return "live"
end

local function StateText(e)
	local state = StateOf(e)
	if state == "paid" then return "in prize pool" end
	if state == "refunded" then return "handed back" end
	if state == "refunddue" then return "refund due" end
	if state == "claimed" then return "claimed" end
	if state == "live" then return "bounty" end
	if e and e.kos then return "permanent" end
	return "no bounty"
end

-- ============================================================================ wire format

-- E rows carry the money and the trust state as they are: funded > 0 means a member asked for a live
-- bounty, and field 23 says whether a manager has cleared that member's debt. A plain name (funded =
-- 0) reaches every client as a name only, so nobody can see a payable bounty that was not requested.
local function RowFor(e, quiet, omitClearance)
	local victims, claims = {}, {}
	-- A legacy or hand-edited entry may carry no table here: the row still has to
	-- build, so a field that is not a table reads as empty and the broadcast survives.
	if type(e.victims) == "table" then
		for i = 1, #e.victims do victims[i] = Clean(e.victims[i], 24) end
	end
	if type(e.claims) == "table" then
		for i = 1, #e.claims do
			local c = e.claims[i]
			if type(c) == "table" and type(c.name) == "string" and c.name:find("%S") then
				claims[#claims + 1] = Clean(c.name, 24) .. "@" .. tostring(math.floor(tonumber(c.at) or 0))
			end
		end
	end
	return table.concat({
		"E", e.guid, tostring(math.floor(tonumber(e.stamp) or 0)),
		tostring(math.floor(tonumber(e.want) or 0)),
		tostring(math.floor(tonumber(e.funded) or 0)),
		tostring(math.floor(tonumber(e.kills) or 0)),
		e.paid and "1" or (e.refunded and "2" or (e.refundDue and "3" or "0")), e.class or "", Clean(e.name, MAX_NAME),
		Clean(e.reason, MAX_REASON), Clean(e.by, MAX_NAME),
		table.concat(victims, ","), table.concat(claims, ","), quiet and "1" or "0",
		tostring(math.floor(tonumber(e.cutPct) or (DB().cutPercent or 0))),
		Clean(e.fundedBy, MAX_NAME) or "", tostring(math.floor(tonumber(e.fundedAt) or 0)),
		Clean(e.paidTo, 24) or "", tostring(math.floor(tonumber(e.paidAt) or 0)),
		Clean(e.refundedTo, 24) or "", tostring(math.floor(tonumber(e.refundedAt) or 0)),
		tostring(math.floor(tonumber(e.refundDays) or (DB().refundDays or 0))),
		(e.paidUp and not omitClearance) and "1" or "0",
		-- last known spot: map, tenths of a percent x/y, when, exact or nearby
		e.spot and tostring(math.floor(tonumber(e.spot.map) or 0)) or "0",
		e.spot and tostring(math.floor(tonumber(e.spot.x) or 0)) or "0",
		e.spot and tostring(math.floor(tonumber(e.spot.y) or 0)) or "0",
		e.spot and tostring(math.floor(tonumber(e.spot.at) or 0)) or "0",
		e.spot and e.spot.kind == "nearby" and "n" or (e.spot and "e" or "0"),
		-- 1.1.1: level and LayerSwap's letter for the layer, read at the death
		tostring(math.floor(tonumber(e.klevel) or 0)),
		-- An expired layer is not sent at all: old clients have no TTL and would show it forever.
		ns.LayerFresh(e) and ns.LayerWire(e.klayer) or "",
		-- 1.2.2: when and by whom a member's debt was marked paid up, for the ledger history
		omitClearance and "0" or tostring(math.floor(tonumber(e.clearedAt) or 0)),
		omitClearance and "" or Clean(e.clearedBy, 24),
		-- 1.2.2: a fresh add carries its own birth stamp. A deletion outranks every old copy of
		-- a row, so only this mark can bring a deleted name back.
		tostring(math.floor(tonumber(e.reborn) or 0)),
		-- field 34: when the layer letter was read. After an hour it is no longer shown.
		tostring(math.floor(tonumber(e.klayerAt) or 0)),
		-- field 35: only a kill captured at death gets a layer. Old kills never carry one.
		e.layerNew and "1" or "0",
		-- field 36: the time of the last kill. The board sorts by this, not by when a sync arrived.
		tostring(math.floor(tonumber(e.killAt) or tonumber(e.at) or 0)),
		-- field 37: a permanent KoS name. Added by hand, never by a death, so every client
		-- can tell the guild's standing order from a name that only appeared because somebody died.
		e.kos and "1" or "0",
	}, "~")
end

local function Fields(row)
	local out = {}
	local text = tostring(row or "") .. "~"
	for field in text:gmatch("([^~]*)~") do out[#out + 1] = field end
	return out
end

-- A listed target is normally a GUID. A name typed by hand has no GUID until that player is seen,
-- so it is keyed "n:<lowercase name>". That key has to survive the wire too, or a name added while
-- the player is offline would exist only on the client that typed it.
function Board.TargetID(value)
	if type(value) == "string" and value:sub(1, 2) == "n:" then
		local name = value:sub(3)
		if name ~= "" and name == Clean(name, MAX_NAME):lower() then return value end
	end
	return Guid(value)
end

local function ParseEntry(row)
	local f = Fields(row)
	if f[1] ~= "E" then return nil end
	local guid = Board.TargetID(f[2])
	-- A name row must still be the same name it claims: "n:bob" on a row that says "Alice" is
	-- either corrupt or forged, and would put a bounty on the wrong person.
	if not guid or (guid:sub(1, 2) == "n:" and guid ~= "n:" .. Clean(f[9], MAX_NAME):lower()) then
		return nil
	end
	local stamp = Num(f[3], 0, 4294967295)
	if not stamp then return nil end
	-- A pre-1.1 row has fewer fields than the debt metadata was introduced at. Its original
	-- deposit is already in the bank, so a funded legacy row counts as paid up; its debt state
	-- is an assumption, not a claim, and never overrides a live row's debt (see ApplyEntry).
	local legacy = #f < 24
	local e = {
		guid = guid,
		stamp = stamp,
		-- Field 4 is kept on the wire for older clients, but this build asks a flat 1g: never let a
		-- replayed 3g row set the price, and never let an old 3g deposit show as a 3g live bounty.
		want = DEFAULT_REWARD,
		funded = math.min(Num(f[5], 0, 100000000) or 0, DEFAULT_REWARD),
		kills = Num(f[6], 0, 9999) or 0,
		paid = f[7] == "1",
		refunded = f[7] == "2",
		refundDue = f[7] == "3",
		class = ClassCode(f[8]),
		name = Clean(f[9], MAX_NAME),
		reason = Clean(f[10], MAX_REASON),
		by = Clean(f[11], 24),
		victims = {},
		claims = {},
		quiet = f[14] == "1",
		cutPct = Num(f[15], 0, 50) or 0,
		fundedBy = Clean(f[16], MAX_NAME),
		fundedAt = Num(f[17], 0, 4294967295) or 0,
		paidTo = Clean(f[18], 24),
		paidAt = Num(f[19], 0, 4294967295) or 0,
		refundedTo = Clean(f[20], 24),
		refundedAt = Num(f[21], 0, 4294967295) or 0,
		refundDays = Num(f[22], 0, 365) or 0,
		paidUp = f[23] == "1",
		legacyPaidUp = legacy and (Num(f[5], 0, 100000000) or 0) > 0,
		-- Rows without field 31/32 carry no clearance claim: an older client's plain copy can
		-- never state or wipe an officer's paid-up mark (ApplyEntry keeps the live debt).
		hasCleared = #f >= 33,
		clearedAt = Num(f[31], 0, 4294967295) or 0,
		clearedBy = Clean(f[32], 24) or "",
		reborn = Num(f[33], 0, 4294967295) or 0,
		-- Old rows have no stamp; their add time is the best expiry clue we have.
		klayerAt = Num(f[34], 0, 4294967295) or 0,
		-- An old client sends no field 35, so its saved kills stay layerless here too.
		layerNew = f[35] == "1",
		klevel = Num(f[29], 1, 100) or 0,
		klayer = ns.LayerValue(f[30]),
		killAt = Num(f[36], 0, 4294967295) or 0,
		-- Field 37: on the guild's permanent kill on sight list. Only a person can set this.
		kos = f[37] == "1",
		at = 0,
		auto = false,
	}
	e.paidUp = e.paidUp or e.legacyPaidUp or false
	local smap, sx, sy = Num(f[24], 1, 9999999), Num(f[25], 0, SPOT_GRID), Num(f[26], 0, SPOT_GRID)
	local sat, skind = Num(f[27], 1, 4294967295), f[28]
	if smap and sx and sy and sat and (skind == "e" or skind == "n") then
		e.spot = { map = smap, x = sx, y = sy, at = sat,
			kind = skind == "n" and "nearby" or "exact" }
	end
	e.at = e.killAt
	if e.name == "" then e.name = NameFromGUID(guid) or "Unknown" end
	for victim in (f[12] or ""):gmatch("[^,]+") do
		local v = Clean(victim, 24)
		if v ~= "" then AddUnique(e.victims, v, MAX_VICTIMS) end
	end
	for claim in (f[13] or ""):gmatch("[^,]+") do
		local name, at = claim:match("^(.-)@(%d+)$")
		if name and name ~= "" then
			e.claims[#e.claims + 1] = { name = Clean(name, 24), at = tonumber(at) or 0 }
		end
	end
	return e
end

-- ============================================================================ sending

local queue = {}
-- Live reports, interactive changes and a single background snapshot share
-- one rate limiter. A new hello cannot evict an unfinished chunk set.
Board.liveReports, Board.snapshot = {}, {}
function Board.Pending()
	return #Board.liveReports + #queue + #Board.snapshot
end
local stats = { sent = 0, refused = 0, failed = 0, recv = 0, applied = 0 }
local backoff, backoffAt, warned = 0, 0, false
local chunkID = 0
local pendingAnnounce
local pendingOfficer
-- Declared here, built with the window further down: every board change redraws it, and a call
-- that resolves to a global would fail silently on the client.
local RefreshIfShown

local function SendFn()
	if type(C_ChatInfo) == "table" and type(C_ChatInfo.SendAddonMessage) == "function" then
		return C_ChatInfo.SendAddonMessage
	end
	if type(SendAddonMessage) == "function" then return SendAddonMessage end
	return nil
end

local function CanSend()
	if not ns.HasGuildAccess() then return false end
	if DB().share == false then return false end
	if not SendFn() then return false end
	return Ask(IsInGuild) == true
end

local parts = {}
function Board.DiscardPending()
	for _, out in ipairs({ Board.liveReports, queue, Board.snapshot }) do
		for i = #out, 1, -1 do out[i] = nil end
	end
	backoff, backoffAt = 0, 0
	Board.transferScope = nil
	kosNameMapCache = nil
	parts = {}
end

function Board.CheckScope()
	local scope = Scope()
	if Board.transferScope and Board.transferScope ~= scope then Board.DiscardPending() end
	Board.transferScope = scope
end

local function QueueParts(payload, urgent, target, managerOnly)
	if not CanSend() then return end
	Board.CheckScope()
	local out = target or queue
	-- Keep the permission on every fragment and every retry, outside the wire text.
	local function append(text)
		out[#out + 1] = managerOnly and { text = text } or text
	end
	if payload == "H" or payload == "Q" then
		for i = 1, #out do if out[i] == payload then return end end
	end
	if out == queue and #out >= MAX_QUEUE then return end
	-- One payload is one chunk set: every part must carry the SAME id or the receiver files each part
	-- under its own set and never assembles any of them. A payload that fits one message is sent as
	-- exactly one message - a silent split into plain halves would corrupt the receiver's rows.
	-- The receiver refuses to file a chunk set with more than 40 parts, so a large payload is sent
	-- as several sets and rows are never split across two of them.
	if #payload <= MSG_MAX then
		append(payload)
		if urgent then backoff, backoffAt = 0, 0 end
		return
	end
	local limit = CHUNK * (target == Board.snapshot and 8 or 40)
	local blocks = {}
	local current = nil
	for row in payload:gmatch("[^;]+") do
		if not current then
			current = row
		elseif #current + 1 + #row <= limit then
			current = current .. ";" .. row
		else
			blocks[#blocks + 1] = current
			current = row
		end
		while #current > limit do
			-- One row alone longer than a whole set: split it into consecutive blocks.
			blocks[#blocks + 1] = current:sub(1, limit)
			current = current:sub(limit + 1)
		end
	end
	if current and current ~= "" then blocks[#blocks + 1] = current end
	for _, block in ipairs(blocks) do
		chunkID = (chunkID + 1) % 1000
		local cid = chunkID
		local count = math.ceil(#block / CHUNK)
		for i = 1, #block, CHUNK do
			local index = math.floor((i - 1) / CHUNK) + 1
			append(("C%d:%d:%d:%s"):format(cid, index, count, block:sub(i, i + CHUNK - 1)))
		end
	end
	if urgent then backoff, backoffAt = 0, 0 end
end

function Board.EnsurePrefix()
    local api = C_ChatInfo or {}
    local check = api.IsAddonMessagePrefixRegistered
    if type(check) == "function" then
        ns.prefixRegistered = Ask(check, PREFIX) == true
    end
    if ns.prefixRegistered then return true end
    local register = api.RegisterAddonMessagePrefix or rawget(_G, "RegisterAddonMessagePrefix")
    if type(register) ~= "function" then return false end
    local ok, result = pcall(register, PREFIX)
    ns.prefixRegistered = ok and result ~= false
    if type(check) == "function" then ns.prefixRegistered = Ask(check, PREFIX) == true end
    return ns.prefixRegistered
end

local function Pump()
	local now = Mono()
	if now < backoffAt then return end
	local out = #Board.liveReports > 0 and Board.liveReports or (#queue > 0 and queue or Board.snapshot)
	if not out[1] then return end
	Board.CheckScope()
	if not out[1] then return end
	if not ns.Enabled() or not DB().share then Board.DiscardPending(); return end
	if not CanSend() then return end
	local part = table.remove(out, 1)
	local text = part
	if type(part) == "table" then
		if not Board.CanManage() then return end
		text = part.text
	end
	local ok, res = pcall(SendFn(), PREFIX, text, "GUILD")
	if ok and (res == nil or res == true or res == 0) then
		stats.sent = stats.sent + 1
		backoff = 0
		return
	end
	local retryable = (not ok) or res == 3 or res == 8 or res == 9 or res == 11
	if retryable then
		backoff = math.min(backoff + 1, #RETRY_WAIT)
		backoffAt = now + RETRY_WAIT[backoff]
		table.insert(out, 1, part)
		stats.failed = stats.failed + 1
		if backoff >= #RETRY_WAIT and not warned then
			warned = true
			Say("the server keeps refusing addon messages (result %s) - the board is not sharing.", tostring(res))
		end
	else
		stats.refused = stats.refused + 1
	end
end

-- A member may forward a kill or sighting without asserting a manager's
-- clearance. Manual refunds travel only from managers. Automatic expiry
-- remains verifiable from the original deposit date.
function Board.ForSend(entry, quiet)
	local due = entry.refundDue and RefundDue(entry, true)
	local refund = entry.refunded or (entry.refundDue and not (due and Clock() >= due))
	local clearance = entry.paidUp or (tonumber(entry.clearedAt) or 0) > 0
	if refund or clearance then
		if Board.CanManage() then return RowFor(entry, quiet), true end
		if refund then return nil end
	end
	return RowFor(entry, quiet, clearance), false
end

local function Broadcast(entry, quiet)
	if not CanSend() then return false end
	local row, managerOnly = Board.ForSend(entry, quiet)
	if not row then return false end
	QueueParts(row, false, nil, managerOnly)
	return true
end

local function BroadcastRemoval(guid)
	if not CanSend() then return false end
	QueueParts("R~" .. guid .. "~" .. tostring(clock), false, nil, true)
	return true
end

-- ============================================================================ audit trail
-- Removals and settlement decisions are recorded with actor, action, target and time, so "who
-- cleared that refund" is answerable. L rows go out only from GM/Valar and are accepted only from
-- GM/Valar, so a plain member cannot write or forge shared history.
Board.AUDIT_MAX = 200
Board.AUDIT_DIGEST = 20
Board.AUDIT_LABELS = { R = "removed", F = "refund decided", H = "handed back", P = "prize paid",
	U = "paid up" }

function Board.AuditRow(rec)
	if type(rec) ~= "table" then return nil end
	return ("L~%d~%s~%s~%s~%s"):format(math.floor(tonumber(rec.at) or 0),
		Clean(rec.who, 24), Clean(rec.action, 2), Clean(rec.target, MAX_NAME), Clean(rec.detail, 80))
end

function Board.ParseAudit(row)
	local f = Fields(row)
	if f[1] ~= "L" then return nil end
	local at = Num(f[2], 0, 4294967295)
	local who, action = Clean(f[3], 24), Clean(f[4], 2)
	local target, detail = Clean(f[5], MAX_NAME), Clean(f[6], 80)
	if not at or who == "" or target == "" or not Board.AUDIT_LABELS[action] then return nil end
	return { at = at, who = who, action = action, target = target, detail = detail }
end

function Board.RecordAudit(rec)
	if type(rec) ~= "table" then return false end
	local key = ("%d|%s|%s|%s"):format(rec.at, rec.who, rec.action, rec.target)
	local audit = Store().audit
	for i = 1, #audit do
		local a = audit[i]
		if ("%d|%s|%s|%s"):format(a.at, a.who, a.action, a.target) == key then return false end
	end
	audit[#audit + 1] = rec
	table.sort(audit, function(a, b) return (tonumber(a.at) or 0) > (tonumber(b.at) or 0) end)
	while #audit > Board.AUDIT_MAX do table.remove(audit) end
	return true
end

function Board.ApplyAudit(rec, sender)
	if not Board.CanManageSender(sender) then return false end
	return Board.RecordAudit(rec)
end

function Board.Audit(action, who, target, detail)
	if not Board.AUDIT_LABELS[action] then return nil end
	local rec = { at = Clock(), who = Clean(who or MyName(), 24), action = action,
		target = Clean(target or "", MAX_NAME), detail = Clean(detail, 80) }
	if rec.who == "" or rec.target == "" then return nil end
	Board.RecordAudit(rec)
	if Board.CanManage() and CanSend() then QueueParts(Board.AuditRow(rec), false, nil, true) end
	return rec
end

function Board.LogPrint()
	local audit = Store().audit or {}
	if #audit == 0 then
		Say("no log entries yet - removals, refunds and prize hand-overs are recorded here.")
		return
	end
	Say("|cffffffffaudit log|r - newest first (shared with GM and " .. Board.MANAGER_RANK .. " only):")
	for i = 1, math.min(#audit, 15) do
		local r = audit[i]
		local ok, when = pcall(function() return os.date("!%Y-%m-%d %H:%M", tonumber(r.at) or 0) end)
		if not ok and type(date) == "function" then
			-- the game client also offers a plain date() global when os is unavailable
			ok, when = pcall(date, "!%Y-%m-%d %H:%M", tonumber(r.at) or 0)
		end
		when = ok and tostring(when) or tostring(math.floor(tonumber(r.at) or 0))
		Say("%s  %s %s %s%s", tostring(when), r.who, Board.AUDIT_LABELS[r.action] or r.action,
			r.target, r.detail ~= "" and (" - " .. r.detail) or "")
	end
	if #audit > 15 then Say("+%d more entries", #audit - 15) end
end

-- ============================================================================ who killed whom

-- The guild's death feed: every hostile player kill of a guild member, shared the same way the
-- board is. It is a record, never a decision - a D row cannot create a board entry, so one member's
-- history can never resurrect a killer another member deleted. Clicking a name in the window is
-- what puts him back on the board; that click is also where the bounty flow starts.
local MAX_DEATHS = 100
local DIGEST_DEATHS = 50

local function DeathKey(d)
	return ("%d|%s|%s"):format(math.floor(tonumber(d.at) or 0), d.kguid or "", d.vname or "")
end

-- D~at~kguid~kclass~kname~vname~vguid~map~x~y~at~kind~klevel~klayer: the death, the spot where it
-- happened and what could be read of the killer. A shared death must carry its own location and
-- killer details: a guildmate may never receive the board row (the killer was deleted, or an older
-- row won), and the feed must still say where that member died. Every field is re-checked on the way
-- in by ParseDeath, so no field is trusted from the wire. Old rows with fewer fields still parse.
local function DeathRow(d)
	local s = d and d.spot
	local map = s and Num(s.map, 1, 9999999) or 0
	local x = s and Num(s.x, 0, SPOT_GRID) or 0
	local y = s and Num(s.y, 0, SPOT_GRID) or 0
	local sat = s and Num(s.at, 1, 4294967295) or 0
	local kind = s and ((s.kind == "nearby" and "n") or (s.kind == "exact" and "e") or "0") or "0"
	if map == 0 or (x == 0 and y == 0) or sat == 0 or kind == "0" then
		map, x, y, sat, kind = 0, 0, 0, 0, "0"
	end
	return ("D~%d~%s~%s~%s~%s~%s~%d~%d~%d~%d~%s~%d~%s~%d~%s"):format(
		math.floor(tonumber(d.at) or 0), d.kguid or "",
		Clean(d.kclass or "", 16), Clean(d.kname or "", MAX_NAME),
		Clean(d.vname or "", MAX_NAME), d.vguid or "",
		map, x, y, sat, kind,
		math.floor(tonumber(d.klevel) or 0),
		ns.LayerFresh(d) and ns.LayerWire(d.klayer) or "",
		ns.LayerFresh(d) and math.floor(tonumber(d.klayerAt) or (tonumber(d.at) or 0)) or 0,
		d.layerNew and "1" or "0")
end

local function ParseDeath(row)
	local f = Fields(row)
	if f[1] ~= "D" then return nil end
	local at = Num(f[2], 0, 4294967295)
	local kguid = Guid(f[3])
	local kname = Clean(f[5], MAX_NAME)
	if not at or not kguid or kname == "" then return nil end
	local spot
	local smap, sx, sy = Num(f[8], 1, 9999999), Num(f[9], 0, SPOT_GRID), Num(f[10], 0, SPOT_GRID)
	local sat, skind = Num(f[11], 1, 4294967295), f[12]
	if smap and sx and sy and sat and not (sx == 0 and sy == 0)
		and (skind == "e" or skind == "n") then
		spot = { map = smap, x = sx, y = sy, at = sat,
			kind = skind == "n" and "nearby" or "exact" }
	end
	return {
		at = at, kguid = kguid, kclass = ClassCode(Clean(f[4], 16)),
		kname = kname, vname = Clean(f[6], MAX_NAME), vguid = Guid(f[7]) or "",
		spot = spot,
		klevel = Num(f[13], 1, 100) or 0,
		klayer = ns.LayerValue(f[14]),
		-- Old rows fall back to the death time, so they retire an hour after the death.
		klayerAt = Num(f[15], 0, 4294967295) or 0,
		layerNew = f[16] == "1",
	}
end

local function Deaths()
	local s = Store()
	if type(s.deaths) ~= "table" then s.deaths = {} end
	return s.deaths
end

-- One row, newest first, deduped by when + who + victim. Returns the row it stored, or nil when
-- this client already knew that death (a shared row that comes back around must not double).
local function StoreDeath(d)
	if type(d) ~= "table" or not d.kguid or not d.at then return nil end
	local key = DeathKey(d)
	local list = Deaths()
	for i = 1, #list do
		if DeathKey(list[i]) == key then return nil end
	end
	list[#list + 1] = d
	-- The list is kept newest-first; a bounded walk to the insertion
	-- point replaces a full sort of up to MAX_DEATHS rows per synced
	-- death during a digest burst.
	local i = #list
	while i > 1 and (tonumber(list[i - 1].at) or 0) < (tonumber(d.at) or 0) do
		list[i], list[i - 1] = list[i - 1], list[i]
		i = i - 1
	end
	while #list > MAX_DEATHS do table.remove(list) end
	return d
end

-- Recorded on the victim's own client, because that is the only place a death is visible, then
-- shared like a board row. The time is server seconds, so "2h ago" reads the same everywhere.
-- The spot from CaptureSpot travels with it; only its five wire fields are kept (no unit token).
local function RecordDeath(kguid, kname, kclass, vname, vguid, spot, klevel, klayer)
	local s = spot and {
		map = Num(spot.map, 1, 9999999), x = Num(spot.x, 0, SPOT_GRID),
		y = Num(spot.y, 0, SPOT_GRID), at = Num(spot.at, 1, 4294967295),
		kind = spot.kind == "nearby" and "nearby" or (spot.kind == "exact" and "exact" or nil),
	}
	if s and (not s.map or not s.x or not s.y or not s.at or not s.kind
		or (s.x == 0 and s.y == 0)) then s = nil end
	local d = {
		at = Clock(),
		kguid = Guid(kguid),
		kclass = ClassCode(kclass or ""),
		kname = Clean(kname or "", MAX_NAME),
		vname = Clean(vname or "", MAX_NAME),
		vguid = Guid(vguid) or "",
		spot = s,
		klevel = Num(klevel, 1, 100) or 0,
		klayer = ns.LayerValue(klayer),
		klayerAt = ns.LayerPart(klayer) and Clock() or 0,
		-- Every death captured by this build is a new kill, even when no layer could be read yet.
		layerNew = true,
	}
	if not d.kguid or d.kname == "" or d.at <= 0 then return nil end
	ns.RememberKillerInfo(d.kguid, d.klevel, d.klayer, d.klayerAt, d.layerNew)
	if not StoreDeath(d) then return nil end
	if CanSend() then QueueParts(DeathRow(d), false, Board.liveReports) end
	RefreshIfShown()
	return d
end

local function ApplyDeath(d)
	if not d or d.at <= Clock() - Board.week then return false end
	if not StoreDeath(d) then return false end
	RefreshIfShown()
	return true
end

-- A login without a readable realm writes to ?|Faction. Include that history
-- only when one named realm group can own it. Keep the actual stores separate.
-- E (board) and D (death) can arrive independently. Recover a display
-- row only from an unambiguous single kill with matching victim and spot.
-- Never persist, relay or credit this inference. A real D takes priority.
function Board.ReportFromEntry(e, cutoff, now)
    if type(e) ~= "table" or (e.src ~= "death" and e.src ~= "shared")
        or e.kos or e.kills ~= 1 or not Guid(e.guid) or type(e.name) ~= "string"
        or e.name == "" or type(e.victims) ~= "table" or #e.victims ~= 1 then return end
    local who, at = e.victims[1], tonumber(e.killAt)
    if type(who) ~= "string" or who == "" or who == "someone" or e.by ~= who
        or e.reason ~= "killed " .. who or not at or at <= cutoff or at > now
        or type(e.spot) ~= "table" or tonumber(e.spot.at) ~= at then return end
    return { at=at, kguid=e.guid, kname=e.name, kclass=e.class or "", vname=who,
        vguid="", spot=e.spot, klevel=e.klevel, klayer=e.klayer, klayerAt=e.klayerAt,
        layerNew=e.layerNew, fromBoard=true }
end

local function SortedDeaths(mineOnly, reportsOnly)
    local active, faction = Scope(), Faction()
    local unknown = "?|" .. faction
    local scopes, other = DB().scopes
    if faction ~= "?" then
        for id in pairs(scopes) do
            if id ~= unknown and id:match("|([^|]+)$") == faction then
                if other then other = nil; break end
                other = id
            end
        end
    end
    -- Keep the existing bounded local history for Stats. Only recent reports
    -- belong on the board or in outbound history.
    local cutoff = Clock() - Board.week
    local out, seen, me = {}, {}, MyName()
    local function collect(rows)
        for _, d in ipairs(rows or {}) do
            local key = DeathKey(d)
            if (tonumber(d.at) or 0) > cutoff and not seen[key] and (not mineOnly or SameName(d.vname, me)) then
                out[#out+1], seen[key] = d, true
            end
        end
    end
    local current = Store()
    collect(current.deaths)
    if other and (active == unknown or active == other) then
        local alt = scopes[active == unknown and other or unknown]
        if alt then collect(alt.deaths) end
    end
    if not reportsOnly and ns.HasGuildAccess() then
        local now = Clock()
        local newest = 0
        for _, d in ipairs(out) do newest = math.max(newest, tonumber(d.at) or 0) end
        for _, e in pairs(current.entries) do
            if (tonumber(e.killAt) or 0) > newest then
                local d = Board.ReportFromEntry(e, cutoff, now)
                if d and not current.removed[d.kguid] and not current.removed["n:" .. d.kname:lower()] then
                    local confirmed = false
                    for _, otherRow in ipairs(out) do
                        if otherRow.kguid == d.kguid and math.abs(otherRow.at - d.at) <= 2 then
                            confirmed = true
                            break
                        end
                    end
                    if not confirmed then collect({d}) end
                end
            end
        end
    end
    table.sort(out, function(a,b)
        if a.at == b.at then return DeathKey(a) < DeathKey(b) end
        return a.at > b.at
    end)
    while #out > MAX_DEATHS do out[#out] = nil end
    return out
end

local function Ago(at)
	local d = Clock() - (tonumber(at) or 0)
	if d < 5 then return "just now" end
	if d < 60 then return ("%ds ago"):format(d) end
	if d < 3600 then return ("%dm ago"):format(math.floor(d / 60)) end
	if d < 86400 then return ("%dh ago"):format(math.floor(d / 3600)) end
	return ("%dd ago"):format(math.floor(d / 86400))
end

-- ============================================================================ monthly hunter board
--
-- Only a kill of a LIVE funded bounty counts, and only for the hunter who landed it. A name on the
-- board, a pending job, a part-paid row or an ordinary PvP kill earns nothing. The credit is made
-- in ClaimKill (our own PARTY_KILL), carried to the guild as a B row, and kept in a small ledger so
-- a later refund, deletion or /kos reset cannot erase the month. The 70% share of every credited
-- bounty goes into ONE pool for that month; the hunter with the most kills wins the whole pool.
-- The addon never moves gold, so a human hands it over and records it with a B~P~ row.

function Board.BoardRow(rec)
	if rec.kind == "P" then
		-- The month rides along: a prize is often handed over after the rollover has cleared the
		-- current ledger. Older rows without it still parse and use the timestamp's month.
		return ("B~P~%s~%s~%s~%d"):format(Clean(rec.who or "", MAX_NAME),
			Clean(rec.by or "", MAX_NAME), Clean(rec.month or "", 7),
			math.floor(tonumber(rec.at) or 0))
	end
	return ("B~C~%s~%s~%s~%d~%d"):format(Clean(rec.who or "", MAX_NAME),
		Clean(rec.target or "", 64), Clean(rec.tname or "", MAX_NAME),
		math.floor(tonumber(rec.amount) or 0), math.floor(tonumber(rec.at) or 0))
end

function Board.ParseBoardRow(row)
	local f = Fields(row)
	if f[1] ~= "B" then return nil end
	local at = Num(f[#f], 0, 4294967295)
	if not at then return nil end
	if f[2] == "P" then
		local who = Clean(f[3], MAX_NAME)
		if who == "" then return nil end
		local month = #f >= 6 and Clean(f[5], 7) or nil
		if month ~= "" and month and not month:match("^%d%d%d%d%-%d%d$") then month = nil end
		return { kind = "P", who = who, by = Clean(f[4], MAX_NAME), month = month, at = at }
	end
	if f[2] ~= "C" then return nil end
	local who = Clean(f[3], MAX_NAME)
	local target = Guid(f[4])
	local amount = Num(f[6], 1, 100000000)
	if who == "" or not target or not amount then return nil end
	return { kind = "C", who = who, target = target, tname = Clean(f[5], MAX_NAME),
		amount = amount, at = at }
end

function Board.ApplyBoardCredit(rec)
	if type(rec) ~= "table" then return false end
	local who = Clean(rec.who or "", MAX_NAME)
	local target = Guid(rec.target)
	local amount = math.floor(tonumber(rec.amount) or 0)
	local at = math.floor(tonumber(rec.at) or 0)
	if who == "" or not target or amount <= 0 or at <= 0 then return false end
	local month = Board.BoardMonth(at)
	local b = Store().board
	-- a row for a month already closed cannot change a settled result
	if b.month:match("^%d%d%d%d%-%d%d$") and month < b.month then return false end
	local key = month .. "|" .. who:lower() .. "|" .. target
	local seenTarget = false
	for i = 1, #b.ledger do
		local old = b.ledger[i]
		if old.key == key then return false end
		if Board.RowMonth(old) == month and old.target == target then seenTarget = true end
	end
	b.ledger[#b.ledger + 1] = { key = key, month = month, who = who, target = target,
		tname = Clean(rec.tname or "", MAX_NAME), amount = amount, at = at }
	-- One bounty contributes once, even if two hunters somehow claim the same funded target.
	-- The bank's cut stays with the guild; the hunter's share joins this month's single pool.
	if not seenTarget then
		local s = Store()
		s.bank.cut = (tonumber(s.bank.cut) or 0) + CutOf(amount)
		s.bank.pool = (tonumber(s.bank.pool) or 0) + PayoutOf(amount)
		s.bank.at = Clock()
	end
	RefreshIfShown()
	return true
end

-- A locally earned credit: record it and tell the guild so everybody ranks the same month the same
-- way. The ledger key makes a repeated or replayed row harmless.
function Board.BoardCredit(rec)
	if not Board.ApplyBoardCredit(rec) then return false end
	if CanSend() then QueueParts(Board.BoardRow(rec), false, nil, rec.kind == "P") end
	return true
end

-- The month's single prize pool: the 70% share of every DIFFERENT funded bounty killed that
-- month, not one share per claim. Derived from the shared ledger, so every guildmate agrees and a
-- replayed row cannot add the same bounty twice.
-- A row saved before the month was known (or written by an old client) still carries its time, so
-- the month can always be recovered from `at`; rows that cannot be dated keep what they were saved
-- with. Without this an "unknown" row is dropped at rollover and never counts towards the pool.
function Board.RowMonth(rec)
	local saved = type(rec) == "table" and rec.month or nil
	if type(saved) == "string" and saved:match("^%d%d%d%d%-%d%d$") then return saved end
	local at = math.floor(tonumber(type(rec) == "table" and rec.at) or 0)
	if at > 0 then
		local derived = Board.BoardMonth(at)
		if derived ~= "unknown" then return derived end
	end
	if type(saved) == "string" and saved ~= "" then return saved end
	return "unknown"
end

function Board.FundForMonth(month)
	local total, seen = 0, {}
	local b = Store().board
	for i = 1, #b.ledger do
		local rec = b.ledger[i]
		if Board.RowMonth(rec) == month and not seen[rec.target] then
			seen[rec.target] = true
			total = total + PayoutOf(rec.amount)
		end
	end
	return total
end

function Board.BoardScores(month)
	local b = Store().board
	month = month or b.month
	local out = {}
	for i = 1, #b.ledger do
		local rec = b.ledger[i]
		if Board.RowMonth(rec) == month then
			local row = out[rec.who]
			if not row then
				row = { who = rec.who, name = rec.tname or rec.who,
					count = 0, amount = 0, reachAt = 0, firstAt = rec.at }
				out[rec.who] = row
			end
			row.count = row.count + 1
			row.amount = row.amount + rec.amount
			if rec.at > row.reachAt then row.reachAt = rec.at end
			if rec.at < row.firstAt then row.firstAt = rec.at end
		end
	end
	return out
end

-- Most unique victims first; then whoever reached that score earliest; then the name, so a tie
-- cannot depend on which member's client happened to report first.
function Board.BoardCompare(a, b)
	if a.count ~= b.count then return a.count > b.count end
	if a.reachAt ~= b.reachAt then return a.reachAt < b.reachAt end
	return a.who < b.who
end

function Board.BoardRanks(month)
	local list = {}
	for _, r in pairs(Board.BoardScores(month)) do list[#list + 1] = r end
	table.sort(list, Board.BoardCompare)
	return list
end

function Board.BoardWinner(month)
	return Board.BoardRanks(month)[1]
end

function Board.BoardRollover(now)
	local b = Store().board
	local month = Board.BoardMonth(now)
	if b.month == month then return false end
	-- The open month may have been saved before it was known; recover it from the newest dated row.
	local previous = b.month
	if type(previous) ~= "string" or not previous:match("^%d%d%d%d%-%d%d$") then
		previous = nil
		for i = #b.ledger, 1, -1 do
			local m = Board.RowMonth(b.ledger[i])
			if type(m) == "string" and m:match("^%d%d%d%d%-%d%d$") then previous = m break end
		end
	end
	if previous and previous ~= month then
		local winner = Board.BoardWinner(previous)
		if winner then
			local h = { month = previous, who = winner.who, count = winner.count,
				amount = winner.amount, prize = Board.FundForMonth(previous),
				paid = false, by = "", at = math.floor(tonumber(now) or 0) }
			local a = b.award
			if a.month == previous and SameName(a.who, winner.who) then
				h.paid, h.by = true, a.by
			end
			b.history[#b.history + 1] = h
			while #b.history > 12 do table.remove(b.history, 1) end
		end
	end
	b.month = month
	local keep = {}
	for i = 1, #b.ledger do
		if Board.RowMonth(b.ledger[i]) == month then keep[#keep + 1] = b.ledger[i] end
	end
	b.ledger = keep
	RefreshIfShown()
	return true
end

-- The last finished month whose winner has not had the pool recorded as handed over yet. The addon
-- never moves the gold, so this debt stays on the officers' list until /kos boardpaid is used.
function Board.PastPrize()
	local h = Store().board.history
	for i = #h, 1, -1 do
		if h[i] and (tonumber(h[i].prize) or 0) > 0 and not h[i].paid then return h[i] end
	end
	return nil
end

function Board.ApplyBoardPaid(rec, sender)
	if not Board.CanManageSender(sender) then return false, Board.DENIED end
	return Board.RecordBoardPaid(rec)
end

function Board.RecordBoardPaid(rec)
	if type(rec) ~= "table" then return false end
	local who = Clean(rec.who or "", MAX_NAME)
	local at = math.floor(tonumber(rec.at) or 0)
	if who == "" or at <= 0 then return false end
	local b = Store().board
	local month = rec.month or Board.BoardMonth(at)
	if type(month) ~= "string" or not month:match("^%d%d%d%d%-%d%d$") then return false end
	local amount, found = 0, nil
	if month == b.month then amount = Board.FundForMonth(month) end
	if amount <= 0 then
		-- A month-end payment is usually recorded AFTER the rollover has archived the result.
		-- Older rows without a month land here too: find that winner's unpaid archived prize.
		for i = #b.history, 1, -1 do
			local h = b.history[i]
			if h and (tonumber(h.prize) or 0) > 0 and not h.paid and SameName(h.who, who)
				and (not rec.month or rec.month == h.month) then
				amount, found, month = h.prize, h, h.month
				break
			end
		end
	end
	if amount <= 0 then return false end
	local a = b.award
	if a.month and a.month > month then return false end
	if a.month == month and SameName(a.who, who) then return false end
	if found then
		found.paid, found.by, found.at = true, Clean(rec.by or "", MAX_NAME), at
	end
	b.award = { month = month, who = who, by = Clean(rec.by or "", MAX_NAME),
		at = at, amount = amount }
	local s = Store()
	s.bank.paid = (tonumber(s.bank.paid) or 0) + amount
	s.bank.at = Clock()
	RefreshIfShown()
	return true
end

-- A human handed the winner that month's prize at the bank. Records it; never moves gold.
function Board.BoardPaid(who, by)
	if not Board.CanManage() then return false, Board.DENIED end
	Board.BoardRollover(Clock())
	local b = Store().board
	local target, amount, month = Board.BoardWinner(b.month), 0, b.month
	if target then amount = Board.FundForMonth(month) end
	if not target or amount <= 0 then
		-- Month-end is the normal time to hand it over, and by then the new month has started.
		local h = Board.PastPrize()
		if h then
			target, amount, month = { who = h.who, count = h.count }, h.prize, h.month
		end
	end
	if not target or amount <= 0 then
		return false, "nobody has a kill on the board with gold in the bank yet"
	end
	who = Clean(who or "", MAX_NAME)
	if who ~= "" and not SameName(who, target.who) then
		return false, ("the winner is %s, not %s"):format(target.who, who)
	end
	local a = b.award
	if a.month == month and SameName(a.who, target.who) then
		return false, "that month's prize is already recorded as paid"
	end
	local rec = { kind = "P", who = target.who, by = Clean(by or MyName(), MAX_NAME),
		month = month, at = Clock() }
	if not Board.RecordBoardPaid(rec) then return false, "that prize was already recorded as paid" end
	Board.Audit("P", rec.by, target.who, Money(amount) .. " for " .. month)
	if CanSend() then QueueParts(Board.BoardRow(rec), false, nil, rec.kind == "P") end
	Say("%s handed %s the %s prize pool for %d kill%s.",
		rec.by, target.who, Money(amount), target.count,
		target.count == 1 and "" or "s")
	RefreshIfShown()
	return true
end

function Board.BoardPrint()
	Board.BoardRollover(Clock())
	local b = Store().board
	local ranks = Board.BoardRanks(b.month)
	Say("|cffffffffmonthly hunter board - %s|r - who killed the most bounties this month", b.month)
	if #ranks == 0 then
		Say("no bounties killed this month yet. The hunter with the most kills wins the pool.")
	else
		for i = 1, math.min(#ranks, 10) do
			local r = ranks[i]
			Say("  %d. %s - %d kill%s - %s in the pool", i, r.who, r.count,
				r.count == 1 and "" or "s", Money(r.amount))
		end
		local winner = ranks[1]
		Say("top hunter: %s - %d kill%s - wins the whole %s prize pool.",
			winner.who, winner.count, winner.count == 1 and "" or "s",
			Money(Board.FundForMonth(b.month)))
	end
	if #b.history > 0 then
		local h = b.history[#b.history]
		Say("last month (%s): %s with %d kill%s - %s pool%s", h.month, h.who, h.count,
			h.count == 1 and "" or "s", Money(tonumber(h.prize) or 0),
			h.paid and (" handed to " .. (h.by ~= "" and h.by or "an officer")) or "")
	end
end

-- ============================================================================ last known spot
-- WoW has no API for "where is player X right now". A unit only has a readable position while this
-- client can actually see him: as the target, the mouseover or one of the nameplate tokens. The
-- recap lands after the death, so we look at those units at once and keep the point we find. If he
-- is already gone, the honest record is where the observer died, labelled "nearby" - never a made
-- up exact point. The point rides on the guild row with the bounty.

function MapLib.Grid(v)
	if Secret(v) then return nil end
	v = tonumber(v)
	if not v or v ~= v or v < 0 or v > 1 then return nil end
	local n = math.floor(v * SPOT_GRID + 0.5)
	return n >= 0 and n <= SPOT_GRID and n or nil
end

function MapLib.XY(pos)
	if type(pos) ~= "table" or type(pos.GetXY) ~= "function" then return nil end
	local ok, x, y = pcall(pos.GetXY, pos)
	if not ok then return nil end
	local gx, gy = MapLib.Grid(x), MapLib.Grid(y)
	if not gx or not gy or (gx == 0 and gy == 0) then return nil end
	return gx, gy
end

-- Mytikas's PlayerSightings.lua is the reference for this client: read a visible unit through C_Map
-- first; if that fails, HereBeDragons can turn the unit's world position into the observer's current
-- zone/micro map. Only an open zone is accepted and out-of-bounds conversion is refused, so a
-- different instance or an unreadable unit fails closed instead of becoming an invented point.
function MapLib.OpenMap(map)
	map = Num(map, 1, 9999999)
	if not map or type(C_Map) ~= "table" or type(C_Map.GetMapInfo) ~= "function" then return false end
	local ok, info = pcall(C_Map.GetMapInfo, map)
	if not ok or type(info) ~= "table" or Secret(info.mapType) then return false end
	local T = type(Enum) == "table" and type(Enum.UIMapType) == "table" and Enum.UIMapType or {}
	return info.mapType == (T.Zone or 3) or info.mapType == (T.Micro or 5)
end

function MapLib.ValidPoint(x, y)
	if Secret(x, y) then return false end
	x, y = tonumber(x), tonumber(y)
	if type(x) ~= "number" or type(y) ~= "number" or x ~= x or y ~= y then return false end
	if x <= -math.huge or x >= math.huge or y <= -math.huge or y >= math.huge then return false end
	return x >= 0 and x <= 1 and y >= 0 and y <= 1 and not (x == 0 and y == 0)
end

function MapLib.WorldMapSpot(unit)
	if LibStub == nil or type(C_Map) ~= "table" or type(C_Map.GetBestMapForUnit) ~= "function" then return nil end
	local map = Ask(C_Map.GetBestMapForUnit, "player")
	if not MapLib.OpenMap(map) then return nil end
	local okLib, hbd = pcall(function() return LibStub("HereBeDragons-2.0", true) end)
	if not okLib or type(hbd) ~= "table" or type(hbd.GetUnitWorldPosition) ~= "function"
		or type(hbd.GetZoneCoordinatesFromWorldInstance) ~= "function" then return nil end
	local okWorld, wx, wy, instance = pcall(hbd.GetUnitWorldPosition, hbd, unit)
	if not okWorld or Secret(wx, wy, instance) or type(wx) ~= "number" or type(wy) ~= "number"
		or type(instance) ~= "number" then return nil end
	local okMap, x, y = pcall(hbd.GetZoneCoordinatesFromWorldInstance, hbd, wx, wy, instance, map, false)
	if not okMap or not MapLib.ValidPoint(x, y) then return nil end
	local gx, gy = MapLib.Grid(x), MapLib.Grid(y)
	if gx and gy and not (gx == 0 and gy == 0) then return map, gx, gy end
	return nil
end

function MapLib.MapSpot(unit)
	if type(C_Map) == "table" and type(C_Map.GetBestMapForUnit) == "function"
		and type(C_Map.GetPlayerMapPosition) == "function" then
		local map = Ask(C_Map.GetBestMapForUnit, unit)
		if MapLib.OpenMap(map) then
			local pos = Ask(C_Map.GetPlayerMapPosition, map, unit)
			local gx, gy = MapLib.XY(pos)
			if gx then return map, gx, gy end
		end
	end
	return MapLib.WorldMapSpot(unit)
end

function MapLib.ZoneName(map)
	if not map or type(C_Map) ~= "table" or type(C_Map.GetMapInfo) ~= "function" then return nil end
	local ok, info = pcall(C_Map.GetMapInfo, map)
	if not ok or type(info) ~= "table" then return nil end
	local name = Plain(info.name)
	return (name ~= "" and name) or nil
end

-- guid/name say who we are looking for; allowNearby is only true at the death itself. A later
-- right-click can improve an exact spot if the killer happens to be on screen, but it must never
-- substitute the reader's current position for a dead member's old death.
local function CaptureSpot(guid, name, allowNearby)
	local tokens = { "target", "mouseover" }
	for i = 1, 40 do tokens[#tokens + 1] = "nameplate" .. i end
	for i = 1, #tokens do
		local unit = tokens[i]
		if Ask(UnitExists, unit) == true and Ask(UnitIsPlayer, unit) ~= false
			and Ask(UnitIsVisible, unit) ~= false then
			local uguid = Guid(Ask(UnitGUID, unit))
			local uname = Plain(Ask(UnitName, unit) or Ask(UnitFullName, unit))
			local match = (uguid and guid and uguid == guid)
				or (not uguid and name ~= "" and uname and SameName(uname, name))
			if match then
				local map, gx, gy = MapLib.MapSpot(unit)
				if map then
					return { map = map, x = gx, y = gy, at = Clock(), kind = "exact", unit = unit }
				end
			end
		end
	end
	if allowNearby then
		local map, gx, gy = MapLib.MapSpot("player")
		if map then
			return { map = map, x = gx, y = gy, at = Clock(), kind = "nearby" }
		end
	end
	return nil
end

-- A later sighting wins; at the same second an actually seen point beats a "nearby" hint. That
-- matters because the death and the right-click can land inside one server second.
local function SpotBetter(a, b)
	if not a then return false end
	if not b then return true end
	if a.kind == "exact" and b.kind ~= "exact" then return true end
	if a.kind ~= "exact" and b.kind == "exact" then return false end
	return (tonumber(a.at) or 0) >= (tonumber(b.at) or 0)
end

-- The bare place and time, with no lead-in. Used wherever the line already says "last known
-- location", so the same place is not named twice in one sentence.
ns.SpotPlace = function(e)
	local s = e and e.spot
	if not s or not s.map then return nil end
	local zone = MapLib.ZoneName(s.map)
	local at = ("%.1f, %.1f"):format((tonumber(s.x) or 0) / 10, (tonumber(s.y) or 0) / 10)
	local where = zone and (zone .. " " .. at) or ("map " .. tostring(s.map) .. " " .. at)
	return where .. " (" .. Ago(s.at) .. ")", s.kind == "nearby"
end

local function SpotLine(e)
	local place, near = ns.SpotPlace(e)
	if not place then return nil end
	if near then return "last seen near where I died: " .. place end
	return "last seen at " .. place
end

-- One "last known location" only. A nearby point keeps the word "near" but not a second lead-in.
ns.KnownSpot = function(e, missing)
	local place, near = ns.SpotPlace(e)
	if not place then return "last known location unavailable" .. (missing or "") end
	return "last known location: " .. (near and "near " or "") .. place
end

-- LayerSwap keeps a letter for every layer it has stood on: LayerSwapDB.layers[full id].letter,
-- and every "layer" log row carries that same letter in b. What matters to a player is the letter
-- (Q, P, ...), not the raw server part of the creature GUID. The numeric key is only used to find
-- the letter; Layer.key() in LayerSwap.lua is the same "^(%d+)-" rule used here.
ns.LayerLetter = function(value)
	if value == nil or Secret(value) then return nil end
	local s = tostring(value)
	if s == "" then return nil end
	if s:match("^%w+$") and not s:match("^%d+$") then return s:upper() end
	local key = s:match("^(%d+)%-") or s:match("^(%d+)$")
	if not key then return nil end
	local db = rawget(_G, "LayerSwapDB")
	local layers = type(db) == "table" and db.layers or nil
	if type(layers) ~= "table" then return nil end
	local best, bestLast
	for id, l in pairs(layers) do
		if type(l) == "table" and type(l.letter) == "string" and l.letter ~= "" and not Secret(l.letter) then
			local idtext = tostring(id)
			if idtext == key or idtext:match("^(%d+)%-") == key then
				local last = tonumber(l.last) or 0
				if not bestLast or last > bestLast then best, bestLast = l.letter:upper(), last end
			end
		end
	end
	return best
end

-- One canonical layer for display, wire and storage. A letter is kept as-is; a number from an old
-- row is used only when LayerSwap can name it. An unmapped number is UNKNOWN, not a raw number and
-- not this player's current layer - using our own layer here put every unread killer on one layer.
ns.LayerPart = function(value)
	if value == nil or Secret(value) then return nil end
	if type(value) == "number" and value <= 0 then return nil end
	local s = tostring(value)
	if s == "" or s == "0" then return nil end
	-- LayerSwap runs out of letters: layers 27, 28 ... are stored as numeric labels. They are real
	-- layer names, not raw server numbers, so keep them when the table says that label is in use.
	local db = rawget(_G, "LayerSwapDB")
	local layers = type(db) == "table" and db.layers or nil
	if s:match("^%d+$") and type(layers) == "table" then
		for _, l in pairs(layers) do
			if type(l) == "table" and tostring(l.letter) == s then return s end
		end
	end
	if s:match("^%w+$") and not s:match("^%d+$") then return s:upper() end
	local n = Num(s, 1, 9999999)
	if not n then return nil end
	return ns.LayerLetter(n)
end

-- Empty string on the wire means "unknown"; everywhere else an unknown layer is the number 0 so
-- saved profiles keep the old shape and the merge code never compares a string with a number.
ns.LayerWire = function(value)
	return ns.LayerPart(value) or ""
end

ns.LayerValue = function(value)
	return ns.LayerPart(value) or 0
end

-- LayerSwap reads our own layer from nearby creature GUIDs and keeps the last reading in its log.
-- A hostile player who killed us stands on the same layer, so that reading is also the killer's
-- layer. It is used only when no creature in view gave a direct vote; nil still means unknown.
ns.MyLayer = function()
	local db = rawget(_G, "LayerSwapDB")
	local log = type(db) == "table" and db.log or nil
	if type(log) ~= "table" then return nil end
	for i = #log, 1, -1 do
		local row = log[i]
		if type(row) == "table" and row.kind == "layer" then
			if type(row.b) == "string" and row.b ~= "" and not Secret(row.b) then
				return ns.LayerPart(row.b)
			end
			if type(row.a) == "string" then
				local letter = ns.LayerLetter(row.a:match("^(%d+)%-") or row.a)
				if letter then return letter end
			end
		end
	end
	return nil
end

-- Canonical letter for a wire/storage value. An old client's raw number with no LayerSwap entry
-- stays unknown - it must never be shown as another player's current layer.
ns.LayerDisplay = function(value)
	return ns.LayerPart(value)
end

-- A layer is a live, changing thing: a reading older than an hour is not a layer at all, it is a
-- stale clue. No chat line, board row, tooltip or fallback may use it after LAYER_TTL. Old rows
-- without their own stamp fall back to the death/add time, so they expire too.
ns.LayerFresh = function(src)
	if not src or src.layerNew ~= true then return nil end
	local layer = ns.LayerPart(src.klayer)
	if not layer then return nil end
	local at = tonumber(src.klayerAt) or 0
	if at <= 0 then at = tonumber(src.at) or 0 end
	if at <= 0 or Clock() - at >= LAYER_TTL then return nil end
	return layer
end

-- Every unit that can still name a player on this client. Mytikas reads the game's GUID token first,
-- then target/focus/mouseover, party and the nameplates; a death screen hides most of them, so the
-- wider list matters more than it looks.
ns.InfoUnits = function()
	local list = Units()
	for i = 1, 40 do list[#list + 1] = "raid" .. i end
	return list
end

-- A successful API call can still return a restricted container or row.
-- Check each before access; protect the read itself on older clients too.
local function ReadableTable(t)
	if type(t) ~= "table" or Secret(t) then return false end
	if type(issecrettable) == "function" and Ask(issecrettable, t) ~= false then return false end
	if type(canaccesstable) == "function" and Ask(canaccesstable, t) ~= true then return false end
	if type(canaccessvalue) == "function" and Ask(canaccessvalue, t) ~= true then return false end
	return true
end

local function AppendPlateUnits(list, allowUnit)
	if type(C_NamePlate) ~= "table" then return end
	local plates = Ask(C_NamePlate.GetNamePlates)
	if not ReadableTable(plates) then return end
	for _, plate in ipairs(plates) do
		if ReadableTable(plate) then
			local unit = plate.namePlateUnitToken
			if not Secret(unit) then
				if not unit and allowUnit then unit = plate.unit end
				if type(unit) == "string" and not Secret(unit) and unit ~= "" then list[#list + 1] = unit end
			end
		end
	end
end
ns.AppendPlateUnits = function(list, allowUnit)
	pcall(AppendPlateUnits, list, allowUnit)
end

-- UnitLevel is the first source. Some Forever tooltips give a plain level even where UnitLevel is
-- hidden behind a secret value, so read the tooltip lines too. Both paths fail closed.
local function TooltipLevel(unit)
	local data = Ask(C_TooltipInfo.GetUnit, unit)
	if not ReadableTable(data) then return nil end
	local lines = data.lines
	if not ReadableTable(lines) then return nil end
	for _, line in ipairs(lines) do
		local text = ReadableTable(line) and line.leftText
		if type(text) == "string" and not Secret(text) then
			local n = text:match("Level%s+(%d+)") or text:match("^(%d+)")
			local got = Num(n, 1, 100)
			if got then return got end
		end
	end
	return nil
end

ns.ReadLevel = function(unit)
	local lv = Num(Ask(UnitLevel, unit), 1, 100)
	if lv then return lv end
	if type(C_TooltipInfo) ~= "table" or type(C_TooltipInfo.GetUnit) ~= "function" then return nil end
	return Ask(TooltipLevel, unit)
end

-- Full-name key for the guild roster. Deliberately stricter than SameName(): a shared first name
-- must never turn another player's level into this killer's level.
ns.NameKey = function(value)
	local plain = Plain(value)
	if not plain then return nil end
	-- A death recap can carry Name-Realm while the roster carries Name; drop only that suffix,
	-- never a surname, and keep the whole remaining name so a shared first name cannot match.
	plain = plain:lower():gsub("%-.*$", ""):gsub("%s+", " ")
	return plain ~= "" and plain or nil
end

-- Read-only guild roster lookup. It never writes a note and never moves gold; it only turns a name
-- the client already knows into the level the server publishes for that same name.
ns.GuildLevel = function(name)
	local want = ns.NameKey(name)
	if not want or type(GetNumGuildMembers) ~= "function" or type(GetGuildRosterInfo) ~= "function" then return nil end
	local ok, total = pcall(GetNumGuildMembers)
	if not ok or type(total) ~= "number" then return nil end
	for i = 1, math.min(total, 500) do
		-- pcall adds its own ok value; GetGuildRosterInfo returns name, rank, rankIndex, level, ...
		local good, member, _, _, level = pcall(GetGuildRosterInfo, i)
		if not good then break end
		if not Secret(member, level) and ns.NameKey(member) == want then
			local lv = Num(level, 1, 100)
			if lv then return lv end
		end
	end
	return nil
end

-- Mytikas already records the level of the player who killed us: its evidence rows carry hl (the
-- Horde player's level as this client saw it), killerGuid and killerName. Reading that saved, read-
-- only record is the strongest fallback when the death screen hides the killer's unit. A floor
-- level (hf, the game's "??") is deliberately skipped, and the newest matching row wins.
ns.MytikasLevel = function(guid, name)
	local db = rawget(_G, "MytikasDB")
	local realms = type(db) == "table" and db.realms or nil
	if type(realms) ~= "table" then return nil end
	local want = name and ns.NameKey(name) or nil
	local best, bestAt
	for _, store in pairs(realms) do
		local wanted = type(store) == "table" and store.wanted or nil
		local evidence = type(wanted) == "table" and wanted.evidence or nil
		if type(evidence) == "table" then
			for _, e in pairs(evidence) do
				if type(e) == "table" and not Secret(e.void) and e.void ~= true
					and not Secret(e.hf) and e.hf ~= true then
					local lv = Num(e.hl, 1, 100)
					if lv then
						local match = false
						if guid and not Secret(e.killerGuid) and type(e.killerGuid) == "string"
							and e.killerGuid == guid then
							match = true
						elseif want and not Secret(e.killerName) and type(e.killerName) == "string"
							and ns.NameKey(e.killerName) == want then
							match = true
						end
						if match then
							local at = Ask(tonumber, e.at) or 0
							if not bestAt or at >= bestAt then best, bestAt = lv, at end
						end
					end
				end
			end
		end
	end
	return best
end

-- A short sighting cache. On this client the killer's plate is usually gone by the time PLAYER_DEAD
-- runs, so a level read earlier from a nameplate (or target/focus/mouseover) is kept for two minutes.
-- Mytikas keeps the same kind of cache for the same reason. A level is only stored with a GUID the
-- client actually gave us; a name match never creates an entry.
ns.seenLevels = {}
ns.RememberLevel = function(unit)
	local guid = Ask(UnitGUID, unit)
	if type(guid) ~= "string" or guid:sub(1, 7) ~= "Player-" then return nil end
	-- One probe per unit per 5s: the nameplate sweep runs twice a second
	-- over dozens of units, and a hidden level costs a tooltip read.
	ns.levelProbed = ns.levelProbed or {}
	local nowM = Mono()
	-- Probe cooldowns use uptime; sighting evidence uses server time.
	-- Sweep once per interval, including failed reads, not once per plate.
	if not ns.nextLevelSweep or nowM >= ns.nextLevelSweep then
		ns.nextLevelSweep = nowM + 15
		local cutoff = Clock() - 120
		for g, row in pairs(ns.seenLevels) do
			if (tonumber(row.at) or 0) < cutoff then ns.seenLevels[g] = nil end
		end
		for g, at in pairs(ns.levelProbed) do
			if nowM - at >= 5 then ns.levelProbed[g] = nil end
		end
	end
	local lastTry = ns.levelProbed[guid]
	if lastTry and nowM - lastTry < 5 then
		local row = ns.seenLevels[guid]
		return row and row.level or nil
	end
	ns.levelProbed[guid] = nowM
	local lv = ns.ReadLevel(unit)
	if not lv then return nil end
	ns.seenLevels[guid] = { level = lv, at = Clock() }
	return lv
end

-- Session-only proof of what THIS client read for a killer. Guild sync is allowed to move money,
-- spots, claims and removals, but no older client's row can replace a level or layer we proved.
-- It dies at logout and is never sent as an extra field. Delete authority comes only from the
-- guild master or Valar rank; there is no per-player master switch.
ns.localProof = {}
ns.RememberKillerInfo = function(guid, level, layer, layerAt, layerNew)
	if type(guid) ~= "string" or guid == "" then return end
	local lv = Num(level, 1, 100)
	local ly = ns.LayerPart(layer)
	if not lv and not ly then return end
	local p = ns.localProof[guid]
	if not p then p = {} ns.localProof[guid] = p end
	if lv then p.klevel = lv end
	if ly then
		p.klayer = ns.LayerValue(ly)
		p.klayerAt = tonumber(layerAt) or Clock()
		p.layerNew = layerNew == true
	end
end

-- Level and layer of the killer, read while the death is still on screen and shared on both the
-- board row and the death row. The layer is LayerSwap's letter (P, Q, ...), never the raw server
-- number; nil means "the client gave us nothing readable", never a guess.
-- A raw layer fallback ("N41442" - a server number nobody ever named) is meaningless to a player:
-- the display layer helpers drop it entirely instead of printing the code.
ns.PlayerLayer = function(layer)
	if type(layer) ~= "string" then return nil end
	if layer:match("^[Nn]%d+$") then return nil end
	return layer
end

ns.KillerLine = function(src)
	if not src then return nil end
	local level = Num(src.klevel, 1, 100)
	local layer = ns.PlayerLayer(ns.LayerFresh(src))
	if not level and not layer then return nil end
	if level and layer then return ("level %d, layer %s"):format(level, layer) end
	if level then return ("level %d"):format(level) end
	return ("layer %s"):format(layer)
end

-- Short form for the board row: the long KillerLine would not fit the state column.
ns.KillerTag = function(src)
	local level = Num(src and src.klevel, 1, 100)
	local layer = ns.PlayerLayer(ns.LayerFresh(src))
	if not level and not layer then return nil end
	if level and layer then return ("lvl%d layer %s"):format(level, layer) end
	if level then return ("lvl%d"):format(level) end
	return ("layer %s"):format(layer)
end

-- --------------------------------------------------------------------- ask for an invite to the layer
-- LayerSwap's method, guild-only: a hidden addon whisper to the person
-- who set the bounty, whose own addon invites us straight back - exactly
-- how LayerSwap's host answers an "inv layer" ask. Accepting that invite
-- puts us on their layer. WoW's own request-to-join-group call is tried
-- first when the setter resolves to a visible unit; a visible whisper is
-- the fallback when neither route can go out. No LayerSwap addon, layer
-- letter or zone reading is needed on our side.
-- Everything here lives on ns or inside the functions: this file is at Lua
-- 5.1's 200-local cap.
-- Our layer channel: LayerSwap runs its asks through a dedicated chat
-- channel ("layer"); ours is "MytikasLayer2" - a FRESH passwordless
-- channel. The original MytikasLayer ended up with a password on the
-- server while old clients remembered it without one, and the game's own
-- auto-rejoin popped a password dialog at login no matter what the addon
-- did. A new name starts clean: no stored entries anywhere, no password
-- anywhere, no dialog possible. It is hidden from the chat tabs and the
-- roster check is what keeps strangers from using it.
ns.LAYER_CHANNEL = "MytikasLayer2"
ns.LAYER_CHANNEL_NAME = "mytikaslayer2"
-- the OLD channel, left at login to erase the stale remembered entries
ns.OLD_LAYER_CHANNEL = "MytikasLayer"
ns.LayerChannelId = function()
	if type(GetChannelName) ~= "function" then return nil end
	local ok, id = pcall(GetChannelName, ns.LAYER_CHANNEL)
	if ok and type(id) == "number" and id > 0 then return id end
	return nil
end
-- The addon listens to the channel's events itself, so its traffic never
-- needs to show in a chat tab: remove it from every frame's display and
-- the channel stays out of the players' way completely.
ns.HideLayerChannel = function()
	if type(NUM_CHAT_WINDOWS) ~= "number" then return end
	local remove = ChatFrame_RemoveChannel
	if type(remove) ~= "function" then return end
	for i = 1, NUM_CHAT_WINDOWS do
		local frame = rawget(_G, "ChatFrame" .. i)
		if type(frame) == "table" then pcall(remove, frame, ns.LAYER_CHANNEL) end
	end
end
-- Current slot of our channel and of General, as numbers (0 = General not
-- seen yet, nil = our channel not joined).
ns.LayerSlots = function()
	local genId, mine = 0, nil
	if type(GetChannelName) == "function" then
		local okG, gen = pcall(GetChannelName, "General")
		genId = okG and type(gen) == "number" and gen or 0
		local okM, m = pcall(GetChannelName, ns.LAYER_CHANNEL)
		mine = okM and type(m) == "number" and m > 0 and m or nil
	end
	return genId, mine
end
-- Release every temporary slot-holder the join machine parked.
ns.ReleaseLayerHolds = function()
	local leave = LeaveChannelByName
	if type(leave) ~= "function" then return end
	for i = 1, 20 do
		pcall(leave, "MytikasHold" .. i)
	end
end
ns.LayerChannelId = function()
	if type(GetChannelName) ~= "function" then return nil end
	local ok, id = pcall(GetChannelName, ns.LAYER_CHANNEL)
	if ok and type(id) == "number" and id > 0 then return id end
	return nil
end
-- Current slot of our channel and of General, as numbers (0 = General not
-- seen yet, nil = our channel not joined).
ns.LayerSlots = function()
	local genId, mine = 0, nil
	if type(GetChannelName) == "function" then
		local okG, gen = pcall(GetChannelName, "General")
		genId = okG and type(gen) == "number" and gen or 0
		local okM, m = pcall(GetChannelName, ns.LAYER_CHANNEL)
		mine = okM and type(m) == "number" and m > 0 and m or nil
	end
	return genId, mine
end
-- Release every temporary slot-holder the join machine parked.
ns.ReleaseLayerHolds = function()
	local leave = LeaveChannelByName
	if type(leave) ~= "function" then return end
	for i = 1, 20 do
		pcall(leave, "MytikasHold" .. i)
	end
end
-- The join machine. The client always hands a rejoining channel the
-- LOWEST free slot, so a plain leave-and-rejoin lands right back where
-- it was (slot 1). LayerSwap's trick, copied: leave the channel, park
-- temporary placeholder channels in the low slots until the first free
-- slot is BEHIND General, rejoin there, then release the placeholders.
-- One action per beat, driven by C_Timer, so the client settles between
-- steps. Runs at login on its own, so clients stuck at slot 1 by an
-- older release repair themselves without the player doing anything.
ns.LayerJoinBeat = function()
	local st = ns.LayerJoinState
	if not st then return end
	local genId, mine = ns.LayerSlots()
	local beat = function(mode, k)
		st.mode, st.k = mode, k
		if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			C_Timer.After(0.35, function() if ns.LayerJoinState == st then pcall(ns.LayerJoinBeat) end end)
		end
	end
	-- Success: joined behind General. Release the holds, hide the channel.
	if mine and genId > 0 and mine > genId then
		ns.LayerJoinState = nil
		ns.ReleaseLayerHolds()
		if ns.HideLayerChannel then pcall(ns.HideLayerChannel) end
		return
	end
	-- General not seen yet: the client has not joined its defaults. Wait
	-- (a few beats) instead of stealing slot 1.
	if genId == 0 then
		if st.k < 8 then beat(st.mode or "start", st.k + 1)
		else
			ns.LayerJoinState = nil
			ns.ReleaseLayerHolds()
		end
		return
	end
	if st.mode == nil or st.mode == "start" then
		if mine then
			-- joined at a bad slot: leave it first
			pcall(LeaveChannelByName, ns.LAYER_CHANNEL)
		end
		beat("hold", 1)
		return
	end
	if st.mode == "hold" then
		-- A full channel list or rejected join may never return a slot.
		-- Count attempts as well as holds; never fall back to stealing slot 1.
		if st.k > 12 or (st.attempts or 0) >= 12 then
			if mine then pcall(LeaveChannelByName, ns.LAYER_CHANNEL) end
			ns.LayerJoinState = nil
			ns.ReleaseLayerHolds()
			return
		end
		if mine then
			-- Our channel is joined but still at/below General: leave it
			-- and park another placeholder in the low slots.
			pcall(LeaveChannelByName, ns.LAYER_CHANNEL)
			pcall(JoinTemporaryChannel or JoinChannelByName, "MytikasHold" .. tostring(st.k + 1))
			beat("rejoin", st.k + 1)
			return
		end
		-- Not joined: park a placeholder in the lowest free slot, then
		-- try our channel on the next beat.
		pcall(JoinTemporaryChannel or JoinChannelByName, "MytikasHold" .. tostring(st.k))
		beat("rejoin", st.k)
		return
	end
	if st.mode == "rejoin" then
		st.attempts = (st.attempts or 0) + 1
		if not mine then
			pcall(JoinPermanentChannel or JoinChannelByName, ns.LAYER_CHANNEL)
		end
		-- Joined: the next beat's success check takes it (or another leave
		-- if it somehow landed below General again).
		beat("hold", st.k)
		return
	end
	beat("start", st.k)
end
ns.JoinLayerChannel = function()
	local genId, mine = ns.LayerSlots()
	-- Already joined behind General: just keep it out of the chat tabs.
	if mine and genId > 0 and mine > genId then
		if ns.HideLayerChannel then pcall(ns.HideLayerChannel) end
		return true
	end
	-- Otherwise run the join machine: it waits for the defaults, leaves a
	-- badly-placed channel, holds the low slots with placeholders, rejoins
	-- behind General and releases the holds - all on its own.
	if ns.LayerJoinState then return false end
	ns.LayerJoinState = { mode = "start", k = 0 }
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(0.35, function() pcall(ns.LayerJoinBeat) end)
		return true
	end
	-- No timers on this client: plain join as a fallback.
	local join = JoinPermanentChannel or JoinChannelByName
	if type(join) == "function" then pcall(join, ns.LAYER_CHANNEL) end
	return ns.LayerChannelId() ~= nil
end

ns.SwapToLayer = function(entry)
	local e = entry
	if not e then
		Say("select a killer on the board first, then press Ask layer invite.")
		return false
	end
	local who = e.fundedBy ~= "" and e.fundedBy or nil
	if not who and type(e.victims) == "table" and #e.victims > 0 then who = e.victims[#e.victims] end
	if not who or who == "" then who = e.by end
	who = Clean(who, MAX_NAME)
	if who == "" then
		Say("this bounty has nobody recorded as setting it - ask in guild chat for an invite to that layer.")
		return false
	end
	-- a stored first-name-only setter (older rows) still has to be
	-- addressed by the full name or the client cannot resolve them
	if not who:find(" ") and type(GetNumGuildMembers) == "function" and type(GetGuildRosterInfo) == "function" then
		local total = Ask(GetNumGuildMembers) or 0
		for i = 1, total do
			local rn = Ask(GetGuildRosterInfo, i)
			if type(rn) == "string" and rn:find(" ") and SameName(rn, who) then
				who = Clean(rn, MAX_NAME)
				break
			end
		end
	end
	if SameName(who, MyName()) then
		Say("you set this bounty yourself - whisper the victim for an invite to their layer instead.")
		return false
	end
	local killer = (type(e.name) == "string" and e.name ~= "") and e.name or "that killer"
	-- the request has to be answered by the setter himself - his layer
	-- is where the kill happened - so an offline setter is a dead end
	do
		local total = Ask(GetNumGuildMembers) or 0
		for i = 1, total do
			local okR, rn, _, _, _, _, _, _, _, rOnline = pcall(GetGuildRosterInfo, i)
			if okR and type(rn) == "string" and SameName(rn, who) then
				if rOnline ~= true then
					Say("%s is offline - you can only join their layer while they are online.", ns.ShortName(who))
					return false
				end
				break
			end
		end
	end
	-- The bounty setter's layer is where the kill happened, so the
	-- request is addressed to him alone: a hidden note and a visible
	-- line in the MytikasLayer channel, both naming him. Only his
	-- client answers it by inviting - joining his group puts you on
	-- his layer, with the killer.
	local sentNote = false
	if CanSend() then
		local send = SendFn()
		if send then
			local ok, res = pcall(send, PREFIX, "I~" .. who .. "~" .. killer, "WHISPER", who)
			sentNote = ok and res == 0
		end
	end
	local sentChannel = false
	local chatSend = type(C_ChatInfo) == "table" and C_ChatInfo.SendChatMessage or SendChatMessage
	if type(chatSend) == "function" then
		if not ns.LayerChannelId() and ns.JoinLayerChannel then pcall(ns.JoinLayerChannel) end
		local chId = ns.LayerChannelId()
		if chId then
			local okC = pcall(chatSend, "Mytikas layer invite for " .. killer .. " - " .. who .. ", please invite me", "CHANNEL", nil, chId)
			sentChannel = okC
		end
	end
	if sentNote then
		Say("asked %s for an invite onto their layer.", who)
		ns.pendingLayerAsk = { who = who, at = Mono() }
		if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			C_Timer.After(10, function()
				local p = ns.pendingLayerAsk
				if p and p.who == who then
					ns.pendingLayerAsk = nil
					Say("no answer from %s's addon - they may be on an older version, or their Kill on Sight is off.", ns.ShortName(who))
				end
			end)
		end
		if sentChannel then
			Say("the ask is also in the MytikasLayer channel for %s to answer.", ns.ShortName(who))
		end
	elseif sentChannel then
		Say("the ask is in the MytikasLayer channel for %s to answer.", ns.ShortName(who))
	else
		Say("the ask did not go out - no addon channel and no MytikasLayer channel here.")
		return false
	end
	return true
end

-- LayerSwap's contract: a hidden addon whisper to the person, checked on
-- the way out. 0 = sent; 3 = throttled, so try again shortly (LayerSwap
-- does the same in Who.send); anything else is reported with its code.
ns.SendLayerAsk = function(who, killer, attempt)
	local send = SendFn()
	if not send then
		Say("this client cannot send addon messages - no invite was asked for.")
		return false
	end
	local ok, res = pcall(send, PREFIX, "I~" .. who .. "~" .. killer, "WHISPER", who)
	if ok and res == 0 then
		Say("asked %s for an invite onto their layer.", who)
		ns.pendingLayerAsk = { who = who, at = Mono() }
		if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			C_Timer.After(10, function()
				local p = ns.pendingLayerAsk
				if p and p.who == who then
					ns.pendingLayerAsk = nil
					Say("no answer from %s's addon - they may be on an older version, or their Kill on Sight is off.", ns.ShortName(who))
				end
			end)
		end
		return true
	end
	if ok and res == 3 and attempt < 3 and type(C_Timer) == "table" then
		C_Timer.After(1.5, function() ns.SendLayerAsk(who, killer, attempt + 1) end)
		return false
	end
	Say("the request to %s did not go out (%s).", who, ok and tostring(res) or "error")
	return false
end

-- An instant invite request from a guildmate who wants onto our layer for
-- a bounty: if we can invite (not grouped, or group leader), invite them
-- straight back - accepting puts them on our layer. Addressed by full
-- name, so only the setter it names acts on it.
ns.HandleInviteAsk = function(text, sender)
	local f = Fields(text)
	if not f or f[1] ~= "I" then return end
	-- Kill on Sight off on this client: tell the asker instead of
	-- dropping the request silently (LayerSwap answers every ask)
	if type(ns.Enabled) == "function" and not ns.Enabled() then
		local nsend = SendFn()
		if nsend then pcall(nsend, PREFIX, "N~" .. Clean(sender, MAX_NAME) .. "~" .. MyName() .. "~kos off", "WHISPER", sender) end
		return
	end
	-- addressed by exact full name (not the first-name shorthand), so
	-- only the named setter acts even if a guildmate shares a first name
	local function norm(s)
		if type(s) ~= "string" then return "" end
		s = s:lower():gsub("%-", " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
		local toks = {}
		for t in s:gmatch("%S+") do toks[#toks + 1] = t end
		if #toks > 2 then table.remove(toks) end
		return table.concat(toks, " ")
	end
	local addressed = norm(f[2])
	local mine = norm(MyName())
	-- the exact full name, or the same first name: the payload was built
	-- through the roster on the asker's side, so a shared first name among
	-- guildmates still resolves to one player, and a client whose
	-- UnitFullName returns one word would otherwise never match
	local hit = addressed ~= "" and (addressed == mine
		or addressed:match("^(%S+)") == mine:match("^(%S+)"))
	if not hit then return end
	if Ask(IsInGuild) ~= true then return end
	local who = Clean(sender, MAX_NAME)
	if who == "" or SameName(who, MyName()) then return end
	-- a first-name-only sender still has to be invited by the full name
	if not who:find(" ") and type(GetNumGuildMembers) == "function" and type(GetGuildRosterInfo) == "function" then
		local total = Ask(GetNumGuildMembers) or 0
		for i = 1, total do
			local rn = Ask(GetGuildRosterInfo, i)
			if type(rn) == "string" and rn:find(" ") and SameName(rn, who) then
				who = Clean(rn, MAX_NAME)
				break
			end
		end
	end
	if not who:find(" ") then
		Say("could not invite %s - their full name is not in the guild roster.", who)
		return
	end
	ns.lastInviteAsk = ns.lastInviteAsk or {}
	local now = Mono()
	if ns.lastInviteAsk[who] and now - ns.lastInviteAsk[who] < 30 then return end
	ns.lastInviteAsk[who] = now
	local killer = (type(f[3]) == "string" and f[3] ~= "") and f[3] or "that killer"
	local grouped = Ask(UnitInParty, "player") == true or Ask(UnitInRaid, "player") == true
	local leader = Ask(UnitIsGroupLeader, "player") == true or Ask(UnitIsPartyLeader, "player") == true
	if grouped and not leader then
		Say("%s asked for a bounty layer invite, but you are not the group leader - invite them yourself.", who)
		local nsend = SendFn()
		if nsend then pcall(nsend, PREFIX, "N~" .. who .. "~" .. MyName() .. "~" .. killer, "WHISPER", who) end
		return
	end
	local invite = (type(C_PartyInfo) == "table" and C_PartyInfo.InviteUnit) or InviteUnit
	if type(invite) == "function" and pcall(invite, who) then
		Say("invited %s for the %s bounty layer hop.", who, killer)
		-- hidden ack so the asker knows the request landed (LayerSwap's
		-- replyHeard): no answer within 10s reads as "their addon is old"
		local asend = SendFn()
		if asend then pcall(asend, PREFIX, "A~ok", "WHISPER", sender) end
	else
		Say("could not invite %s - invite them yourself.", who)
	end
end

-- The setter's own answer: the channel ask names him, so only his
-- client acts on it - inviting the asker into his group puts the asker
-- on his layer, where the killer is.
ns.HandleChannelAsk = function(sender, killer, addressee)
	if type(ns.Enabled) == "function" and not ns.Enabled() then return end
	if Ask(IsInGuild) ~= true then return end
	local function norm(s)
		if type(s) ~= "string" then return "" end
		s = s:lower():gsub("%-", " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
		local toks = {}
		for t in s:gmatch("%S+") do toks[#toks + 1] = t end
		if #toks > 2 then table.remove(toks) end
		return table.concat(toks, " ")
	end
	local mine = norm(MyName())
	local addressed = norm(addressee)
	if addressed == "" or not (addressed == mine or addressed:match("^(%S+)") == mine:match("^(%S+)")) then return end
	local who = Clean(sender, MAX_NAME)
	if who == "" or SameName(who, MyName()) then return end
	-- guild-only: the asker must be on our roster; upgrade a
	-- first-name-only sender to the roster's full name for the invite
	local known, full = false, nil
	if type(GetNumGuildMembers) == "function" and type(GetGuildRosterInfo) == "function" then
		local total = Ask(GetNumGuildMembers) or 0
		for i = 1, total do
			local rn = Ask(GetGuildRosterInfo, i)
			if type(rn) == "string" and SameName(rn, who) then
				known = true
				if rn:find(" ") then full = Clean(rn, MAX_NAME) end
				break
			end
		end
	end
	if not known then return end
	if full then who = full end
	if not who:find(" ") then return end
	ns.lastInviteAsk = ns.lastInviteAsk or {}
	local now = Mono()
	if ns.lastInviteAsk["ch:" .. who] and now - ns.lastInviteAsk["ch:" .. who] < 30 then return end
	ns.lastInviteAsk["ch:" .. who] = now
	local grouped = Ask(UnitInParty, "player") == true or Ask(UnitInRaid, "player") == true
	local leader = Ask(UnitIsGroupLeader, "player") == true or Ask(UnitIsPartyLeader, "player") == true
	if grouped and not leader then return end
	local invite = (type(C_PartyInfo) == "table" and C_PartyInfo.InviteUnit) or InviteUnit
	if type(invite) == "function" and pcall(invite, who) then
		Say("invited %s over for the %s bounty layer.", ns.ShortName(who), killer ~= "" and killer or "bounty")
	end
end

-- Read the killer's level from the unit that killed us, and the layer from the creatures standing
-- around us. There is no layer API on this client: LayerSwap reads Creature-0-<server>-<map>-... GUIDs
-- and compares the <server> number, and one creature is enough while nothing else is known. A
-- player's own pet carries the layer where it was summoned, so player-controlled creatures are
-- skipped. Every read is guarded; a secret or absent answer is simply left unknown.
-- atDeath: the one moment when our own LayerSwap layer is valid for the killer. He killed us on
-- the layer we are standing on, so if no nearby creature gave a letter we may use ours. The same
-- fallback is never allowed for a later sighting or a synced row: that is what merged everyone.
ns.KillerInfo = function(guid, name, atDeath)
	local level, layer
	local seen, votes = {}, {}
	local function read(unit)
		local raw = Ask(UnitGUID, unit)
		if Secret(raw) or type(raw) ~= "string" or #raw > 64 then return end
		if raw:sub(1, 7) == "Player-" then ns.RememberLevel(unit) end
		if guid and raw == guid and Ask(UnitExists, unit) ~= false then
			local lv = ns.ReadLevel(unit)
			if lv then level = lv end
		end
		-- Creature-0-<server>-<map>-<zoneUID>-<npc>-<spawn>, exactly the fields LayerSwap checks.
		-- Lua patterns have no alternation, so try the two accepted GUID kinds separately.
		local zero, server, zone
		if raw:sub(1, 9) == "Creature-" then
			zero, server, zone = raw:match("^Creature%-(%d+)%-(%d+)%-(%d+)%-")
		elseif raw:sub(1, 8) == "Vehicle-" then
			zero, server, zone = raw:match("^Vehicle%-(%d+)%-(%d+)%-(%d+)%-")
		end
		if not zero or zero ~= "0" or not server or not zone then return end
		if Ask(UnitPlayerControlled, unit) == true then return end
		if seen[raw] then return end
		seen[raw] = true
		local n = Num(server, 1, 9999999)
		if not n then return end
		local part = ns.LayerLetter(n)
		if not part then
			-- no LayerSwap letter table on this client: the raw server
			-- number still identifies the layer consistently (the same
			-- number is the same layer for every client), so vote with
			-- it instead of recording nothing
			part = "n" .. n
		end
		votes[part] = (votes[part] or 0) + 1
		layer = part
	end
	-- The game can still hand out a token for the killer's GUID on the death screen; Mytikas puts
	-- that token first for exactly this reason, then falls back to every visible unit.
	if guid and type(UnitTokenFromGUID) == "function" then
		local ok, token = pcall(UnitTokenFromGUID, guid)
		if ok and type(token) == "string" and not Secret(token) then read(token) end
	end
	local units = ns.InfoUnits()
	ns.AppendPlateUnits(units, true)
	for _, unit in ipairs(units) do read(unit) end
	-- Prefer a layer more than one creature agrees on if several letters turned up. Never fall back
	-- to our own LayerSwap layer: that marked every killer with an unread layer as the same layer.
	local best, bestN = nil, 0
	for n, count in pairs(votes) do
		if count > bestN or (count == bestN and n < (best or n)) then best, bestN = n, count end
	end
	if not level and guid then
		local row = ns.seenLevels[guid]
		if row and Clock() - (tonumber(row.at) or 0) <= 120 then level = row.level end
	end
	-- Last resorts: the guild roster by full name, then Mytikas's own saved evidence for this exact
	-- killer. Both are real client readings, never a guess from a title or a shared first name.
	if not level and name then level = ns.GuildLevel(name) end
	if not level then level = ns.MytikasLevel(guid, name) end
	if level and guid and not ns.seenLevels[guid] then
		ns.seenLevels[guid] = { level = level, at = Clock() }
	end
	local resultLayer = best or layer
	if not resultLayer and atDeath then resultLayer = ns.MyLayer() end
	-- A read made outside the death window only proves a level; it must not put a layer on an
	-- old kill. The death's own AddKill call stores the layer with layerNew set instead.
	ns.RememberKillerInfo(guid, level, resultLayer, resultLayer and Clock() or nil, false)
	return level, resultLayer
end

-- Death rows and this client's own proof can still hold a level the board row lost (an older
-- guildmate can sync a letter without the number). Read those before saying "unknown" in chat.
-- Both sources must name this exact GUID, and their layer must still be inside LAYER_TTL.
ns.ExtraKillerInfo = function(e)
	if not e then return nil, nil, 0 end
	local level, layer, layerAt
	local proof = type(ns.localProof) == "table" and ns.localProof[e.guid] or nil
	if proof then
		level = Num(proof.klevel, 1, 100)
		if ns.LayerFresh(proof) then
			layer = ns.LayerPart(proof.klayer)
			layerAt = tonumber(proof.klayerAt) or 0
		end
	end
	local s = Store()
	if type(s.deaths) == "table" then
		for _, d in ipairs(s.deaths) do
			if d.kguid == e.guid then
				if not level then level = Num(d.klevel, 1, 100) end
				if not layer and ns.LayerFresh(d) then
					layer = ns.LayerPart(d.klayer)
					layerAt = tonumber(d.klayerAt) or tonumber(d.at) or 0
				end
				if level and layer then break end
			end
		end
	end
	return level, layer, layerAt or 0
end

-- A row rescued from an older profile (or from a death where nothing was readable) can still be
-- filled in later, but only from a unit we can actually see now. Never invent a number or a layer.
ns.FillKillerInfo = function(e)
	if not e then return false end
	local level, layer = ns.KillerInfo(e.guid, e.name)
	local layerAt = layer and Clock() or 0
	local extraLevel, extraLayer, extraAt = ns.ExtraKillerInfo(e)
	level = level or extraLevel
	if not layer then layer, layerAt = extraLayer, extraAt end
	local changed = false
	if level and not Num(e.klevel, 1, 100) then e.klevel = level changed = true end
	-- Only a kill captured at death may ever gain a layer. A saved kill seen later keeps its level
	-- but stays layerless, however clearly the unit is standing in front of us now.
	if layer and e.layerNew == true then
		e.klayer = ns.LayerValue(layer)
		e.klayerAt = layerAt > 0 and layerAt or Clock()
		changed = true
	end
	if changed then
		ns.RememberKillerInfo(e.guid, e.klevel, e.klayer, e.klayerAt, e.layerNew)
		Bump(e)
		Broadcast(e, false)
	end
	return changed
end

-- Existing profiles were saved with klevel/klayer at 0 (or with a raw numeric layer). On login,
-- repair every row from evidence this client already has, without sending addon traffic: a fresh
-- death still uses FillKillerInfo and broadcasts normally. Nothing here invents a value.
ns.BackfillSavedInfo = function()
	local s = Store()
	local fixed = 0
	for _, e in pairs(s.entries) do
		if type(e) == "table" then
			local changed = false
			local mapped = ns.LayerPart(e.klayer)
			if mapped and mapped ~= tostring(e.klayer) then
				e.klayer = mapped
				e.klayerAt = tonumber(e.klayerAt) or tonumber(e.at) or 0
				changed = true
			end
			if not Num(e.klevel, 1, 100) or not ns.LayerFresh(e) then
				local level, layer = ns.KillerInfo(e.guid, e.name)
				local layerAt = layer and Clock() or 0
				local extraLevel, extraLayer, extraAt = ns.ExtraKillerInfo(e)
				level = level or extraLevel
				if not layer then layer, layerAt = extraLayer, extraAt end
				if level and not Num(e.klevel, 1, 100) then e.klevel = level changed = true end
				if layer and e.layerNew == true then
					e.klayer = ns.LayerValue(layer)
					e.klayerAt = layerAt > 0 and layerAt or Clock()
					changed = true
				end
			end
			if changed then
				fixed = fixed + 1
				ns.RememberKillerInfo(e.guid, e.klevel, e.klayer, e.klayerAt, e.layerNew)
				Bump(e)
			end
		end
	end
	return fixed
end

-- Map pins: HereBeDragons-Pins draws these for us from the same 0..1 coordinates used by the board.
-- They are visible only to people running this addon (there is no addon API for a shared world
-- marker), and a "nearby" point is drawn in rust and says so in the tooltip - never as an exact pin.
function MapLib.GamepadUI()
	local current = C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle
	local gamepad = Enum and Enum.InputDeviceInterfaceType and Enum.InputDeviceInterfaceType.Gamepad
	if not current or gamepad == nil then return false end
	local ok, style = pcall(current)
	return ok and style == gamepad
end

function MapLib.Pins()
	if LibStub == nil then return nil end
	local ok, pins = pcall(function() return LibStub("HereBeDragons-Pins-2.0", true) end)
	if not ok or type(pins) ~= "table" then return nil end
	if type(pins.AddWorldMapIconMap) ~= "function" or type(pins.AddMinimapIconMap) ~= "function"
		or type(pins.RemoveAllWorldMapIcons) ~= "function"
		or type(pins.RemoveAllMinimapIcons) ~= "function" then return nil end
	return pins
end

function MapLib.PinAge(spot)
	local at = tonumber(spot and spot.at)
	if not at then return PIN_TTL + 1 end
	return Clock() - at
end

function MapLib.PinExpired(spot)
	return MapLib.PinAge(spot) >= PIN_TTL
end

-- Only active pins can become due. Checking them (instead of every stored spot) means a row that
-- loaded from an old saved game does not make the 1 s ticker refresh forever.
function MapLib.HasExpired()
	for i = 1, #MapLib.active do
		if MapLib.active[i].spot and MapLib.PinExpired(MapLib.active[i].spot) then return true end
	end
	return false
end

function MapLib.MakePin()
	local pair = {}
	local function one(kind, size)
		local p = CreateFrame("Frame", nil, UIParent)
		p:SetSize(size, size)
		p:EnableMouse(true)
		p.pinKind = kind
		local icon = p:CreateTexture(nil, "OVERLAY")
		icon:SetAllPoints(p)
		icon:SetTexture(MapLib.pinArt)
		p.icon = icon
		p:SetScript("OnEnter", function(self)
			local e = self.entry
			if not e then return end
			if not GameTooltip then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(Plain(e.name or "unknown") .. " - last known location", 1, 1, 1)
			GameTooltip:AddLine(SpotLine(e) or "last known location unavailable", 1, 1, 1, true)
			if e.spot and e.spot.kind == "nearby" then
				GameTooltip:AddLine("nearby, not an exact killer pin", 0.95, 0.55, 0.3)
			end
			GameTooltip:Show()
		end)
		p:SetScript("OnLeave", function()
			if GameTooltip then GameTooltip:Hide() end
		end)
		return p
	end
	pair.world = one("world", 24)
	pair.mini = one("minimap", 18)
	return pair
end

function MapLib.Release(pins)
	pins = pins or MapLib.Pins()
	if pins then
		pcall(pins.RemoveAllWorldMapIcons, pins, MapLib)
		pcall(pins.RemoveAllMinimapIcons, pins, MapLib)
	end
	for i = #MapLib.active, 1, -1 do
		local a = MapLib.active[i]
		a.world:Hide()
		a.mini:Hide()
		a.world.entry, a.mini.entry, a.entry, a.spot = nil, nil, nil, nil
		MapLib.pinPool[#MapLib.pinPool + 1] = a
		MapLib.active[i] = nil
	end
	MapLib.pinCount, MapLib.worldCount, MapLib.miniCount = 0, 0, 0
end

function MapLib.Refresh()
	MapLib.pinDirty = false
	if not ns.Enabled() then
		MapLib.Release(nil)
		return 0
	end
	local pins = MapLib.Pins()
	if not pins then
		MapLib.Release(nil)
		return 0
	end
	-- Identity check: during a digest burst pinDirty fires every second, and
	-- a teardown + re-add of a bit-identical pin set is pure churn. Rebuild
	-- only when the wanted set (guid/map/x/y/kind/gamepad) actually changed
	-- or a pin has aged out.
	local wanted, countNow = {}, 0
	local gamepadNow = MapLib.GamepadUI()
	local s = Store()
	for _, e in pairs(s.entries) do
		local spot = e and e.spot
		if spot and spot.map and spot.x and spot.y and not MapLib.PinExpired(spot) then
			local map = tonumber(spot.map)
			local x, y = tonumber(spot.x) / SPOT_GRID, tonumber(spot.y) / SPOT_GRID
			if map and MapLib.ValidPoint(x, y) then
				countNow = countNow + 1
				wanted[#wanted + 1] = (e.guid or e.name or "?") .. "|" .. map
					.. "|" .. math.floor(x * 10000) .. "|" .. math.floor(y * 10000)
					.. "|" .. (spot.kind or "") .. "|" .. (gamepadNow and "g" or "w")
			end
		end
	end
	table.sort(wanted)
	local sig = table.concat(wanted, ";")
	local expired = false
	if countNow > 0 then
		local okE, anyExpired = pcall(function()
			for _, a in ipairs(MapLib.active or {}) do
				if a.spot and MapLib.PinExpired(a.spot) then return true end
			end
			return false
		end)
		expired = (okE and anyExpired == true)
	end
	if sig == MapLib.pinSig and not expired and #(MapLib.active or {}) == countNow then
		return MapLib.pinCount
	end
	MapLib.pinSig = sig
	MapLib.Release(pins)
	local gamepad = gamepadNow
	for _, e in pairs(s.entries) do
		local spot = e and e.spot
		if spot and spot.map and spot.x and spot.y and not MapLib.PinExpired(spot) then
			local map = tonumber(spot.map)
			local x, y = tonumber(spot.x) / SPOT_GRID, tonumber(spot.y) / SPOT_GRID
			if map and MapLib.ValidPoint(x, y) then
				local a = table.remove(MapLib.pinPool) or MapLib.MakePin()
				local near = (spot.kind == "nearby")
				a.entry, a.spot = e, spot
				a.world.entry, a.mini.entry = e, e
				a.world:SetSize(24, 24)
				a.mini:SetSize(18, 18)
				if near then
					a.world.icon:SetVertexColor(0.72, 0.74, 0.78, 1)
					a.mini.icon:SetVertexColor(0.72, 0.74, 0.78, 1)
				else
					a.world.icon:SetVertexColor(1, 1, 1, 1)
					a.mini.icon:SetVertexColor(1, 1, 1, 1)
				end
				a.world:Show()
				a.mini:Show()
				local wok, wadded = false, false
				if not gamepad then
					wok, wadded = pcall(pins.AddWorldMapIconMap, pins, MapLib, a.world, map,
						x, y, MapLib.showFlag)
					wok, wadded = (wok and wadded ~= false), nil
				end
				-- A sighting is a fixed point. Hide it beyond minimap range instead
				-- of dragging the mountain around the rim as the player moves.
				local mok, madded = pcall(pins.AddMinimapIconMap, pins, MapLib, a.mini, map,
					x, y, false, false)
				mok = (mok and madded ~= false)
				if not wok then a.world:Hide() end
				if not mok then a.mini:Hide() end
				if wok or mok then
					MapLib.active[#MapLib.active + 1] = a
					MapLib.pinCount = MapLib.pinCount + 1
					if wok then MapLib.worldCount = MapLib.worldCount + 1 end
					if mok then MapLib.miniCount = MapLib.miniCount + 1 end
				else
					a.world.entry, a.mini.entry, a.entry, a.spot = nil, nil, nil, nil
					MapLib.pinPool[#MapLib.pinPool + 1] = a
				end
			end
		end
	end
	return MapLib.pinCount
end

-- What the client will actually let this addon read. It is printed by /kos where and whenever a
-- death has no spot, so "nothing showed up" is never a silent mystery.
local function MapProbeLine()
	local parts = {}
	for _, unit in ipairs({ "player", "target", "mouseover" }) do
		local map = Ask(C_Map and C_Map.GetBestMapForUnit, unit)
		local pos = map and Ask(C_Map and C_Map.GetPlayerMapPosition, map, unit)
		local gx, gy = MapLib.XY(pos)
		parts[#parts + 1] = ("%s: map %s %s"):format(unit, tostring(map or "none"),
			gx and (("%.1f, %.1f"):format(gx / 10, gy / 10)) or "no point")
	end
	return table.concat(parts, " | ")
end

local function SpotStatus(e)
	return ns.KnownSpot(e, " - the client gave no readable map point (" .. MapProbeLine() .. ")")
end

local function DeathColor(d)
	local hex = COLORS[d and d.kclass or ""] or "ffffff"
	return "|cff" .. hex
end

local function SendDigest(urgent)
	if not CanSend() then return false end
	-- Send recent reports first, independently of the slower board transfer.
	-- A late joiner can still catch up while another snapshot is in flight.
	local deaths = SortedDeaths(false, true)
	local recent = math.min(#deaths, 5)
	if #Board.snapshot > 0 then
		if (not Board.lastCatchup or Mono() - Board.lastCatchup >= 25) then
			Board.lastCatchup = Mono()
			for i = 1, recent do QueueParts(DeathRow(deaths[i]), false, Board.liveReports) end
		end
		return true
	end
	local s = Store()
	local rows, decisions, now = {}, {}, Clock()
	for i = 1, recent do QueueParts(DeathRow(deaths[i]), urgent, Board.snapshot) end
	for i = recent + 1, math.min(#deaths, DIGEST_DEATHS) do rows[#rows + 1] = DeathRow(deaths[i]) end
	for _, e in pairs(s.entries) do
		if not Board.Expired(e, now) then
			local row, managerOnly = Board.ForSend(e, true)
			local dest = managerOnly and decisions or rows
			if row then dest[#dest + 1] = row end
		end
	end
	-- the monthly credits and the payment travel too, so a member who installs mid-month sees the
	-- same ranking, the same prize pool and the same settlement
	local board = s.board or {}
	for i = 1, math.min(#(board.ledger or {}), DIGEST_DEATHS) do
		local rec = board.ledger[i]
		rows[#rows + 1] = Board.BoardRow({ kind = "C", who = rec.who, target = rec.target,
			tname = rec.tname, amount = rec.amount, at = rec.at })
	end
	if #rows > 0 then QueueParts(table.concat(rows, ";"), urgent, Board.snapshot) end
	-- Keep decisions separate so losing rank never interrupts ordinary reports.
	if Board.CanManage() then
		for guid, stamp in pairs(s.removed) do
			decisions[#decisions + 1] = "R~" .. guid .. "~" .. tostring(stamp)
		end
		if board.award and board.award.who and board.award.who ~= "" then
			decisions[#decisions + 1] = Board.BoardRow({ kind = "P", who = board.award.who,
				by = board.award.by, month = board.award.month, at = board.award.at })
		end
		local audit = s.audit or {}
		for i = 1, math.min(#audit, Board.AUDIT_DIGEST) do
			decisions[#decisions + 1] = Board.AuditRow(audit[i])
		end
		if #decisions > 0 then QueueParts(table.concat(decisions, ";"), urgent, Board.snapshot, true) end
	end
	return #Board.snapshot > 0 or recent > 0
end

function Board.AskForUpdates(manual)
    if not ns.Enabled() or not CanSend() then return false, "Sharing off or guild unavailable" end
    local now = Mono()
    if not Board.EnsurePrefix() then return false, "KoS channel unavailable" end
    if Board.lastRequest and now - Board.lastRequest < (manual and 10 or HELLO_EVERY) then
        return false, "Already requested"
    end
    Board.lastRequest = now
    -- A request must not wait behind hundreds of old entries or a broken digest.
    for i = #queue,1,-1 do
        if queue[i] == "H" or queue[i] == "Q" then table.remove(queue,i) end
    end
    Board.CheckScope()
    table.insert(queue,1,manual and "Q" or "H")
    if manual then backoff, backoffAt = 0, 0 end
    return true, "Waiting for guild"
end

-- ============================================================================ the guild bank

local function BankMoney()
	local v = Ask(GetGuildBankMoney)
	if type(v) ~= "number" or v < 0 then return nil end
	return math.floor(v)
end

local function BankWithdraw()
	local v = Ask(GetGuildBankWithdrawMoney)
	if type(v) ~= "number" or v < 0 then return nil end
	return math.floor(v)
end

-- A bounty is LIVE the moment a member asks for it. Nobody waits for a bank run and the addon never
-- reads a balance to decide whether a bounty exists. The requester owes the 1g to the guild bank;
-- that debt is recorded on the entry and cleared by a manager with /kos paidup <name>.
local function Fund(entry)
	if not entry then return false, "no entry" end
	local e = entry
	-- The Permanent KoS list is a standing kill order: no ask, no reward, no gold at all. Only a row
	-- that was already funded before it was added to the list still carries money.
	if e.kos and (tonumber(e.funded) or 0) <= 0 then
		return false, "on the permanent kill on sight list - no bounty and no gold, he is just KILL"
	end
	if e.paid or e.refunded or e.refundDue then
		return false, "that bounty is settled - start a new one from the name"
	end
	-- Flat 1g, regardless of any old 3g value still sitting in a saved or synced row.
	local amount = DEFAULT_REWARD
	if (tonumber(e.funded) or 0) >= amount then
		return false, ("%s already has a live bounty"):format(e.name)
	end
	e.want = amount
	e.funded = amount
	e.fundedBy = MyName()
	e.fundedAt = Clock()
	e.refundDays = tonumber(DB().refundDays) or REFUND_DAYS
	e.cutPct = tonumber(DB().cutPercent) or 0
	e.paidUp = false
	Bump(e)
	Broadcast(e, false)
	RefreshIfShown()
	return true, amount, amount
end

-- Ask for a bounty from a name or a right-click. It is live at once and shared on the next message,
-- so every guildmate sees the same funded row without anybody opening the bank.
local function StartJob(entry, speak)
	if not entry then return false, "no entry" end
	local e = entry
	local ok, amount, why = Fund(e)
	if not ok and not why then why = amount end  -- Fund's refusal is its second return
	-- If he is on screen now, improve the death spot. Never use the reader's own position here.
	local fresh = CaptureSpot(e.guid, e.name, false)
	if SpotBetter(fresh, e.spot) then
		e.spot = fresh
		MapLib.pinDirty = true
		Bump(e)
		Broadcast(e, false)
	end
	RefreshIfShown()
	if speak ~= false and DB().notices ~= false then
		local where = SpotLine(e)
		local suffix = where and (" " .. where) or ""
		if ok then
			Say("%s%s|r: |cfffffffflive %s bounty|r - %s owes the bank that gold until a manager marks it paid (/kos paidup). On the kill, %s joins the prize pool and the bank keeps %s.%s",
				ClassColor(e), e.name, Money(amount), e.fundedBy ~= "" and e.fundedBy or MyName(),
				Money(PayoutOf(amount)), Money(CutOf(amount)), suffix)
		else
			Say("%s%s|r: %s%s", ClassColor(e), e.name, tostring(why), suffix)
		end
	end
	return ok, e, why
end

-- ============================================================================ applying rows

local function Notify(entry, fresh)
	if DB().notices == false then return end
	local who = ClassColor(entry) .. (entry.name ~= "" and entry.name or "?") .. "|r"
	local why = entry.kills > 1 and ("%d guild members"):format(entry.kills) or "a guild member"
	local state = StateOf(entry)
	local suffix = " " .. ns.KnownSpot(entry, " - the client gave no readable map point.")
	local info = ns.KillerLine(entry)
	local detail = info and (" killer: " .. info .. ".") or ""
	if state == "unfunded" then
		Notice("%s killed %s - on the board, nobody has asked for a bounty yet. |cffffffff/kos fund %s|r makes a %s bounty live at once.%s%s",
			who, why, entry.name, Money(DEFAULT_REWARD), suffix, detail)
		return
	end
	if fresh then
		Notice("%s killed %s - %s bounty, %s joins this month's prize pool.%s%s",
			who, why, Money(entry.funded), Money(PayoutOf(entry.funded)), suffix, detail)
	else
		Notice("%s is on the board - %s bounty, %s.%s%s", who, Money(entry.funded), StateText(entry), suffix, detail)
	end
end

local function MergeRows(mine, theirs)
	local merged = mine
	merged.kills = math.max(mine.kills or 0, theirs.kills or 0)
	if (tonumber(theirs.killAt) or 0) > (tonumber(mine.killAt) or 0) then
		merged.killAt, merged.at = theirs.killAt, theirs.killAt
	end
	merged.want = DEFAULT_REWARD
	merged.funded = math.min(math.max(mine.funded or 0, theirs.funded or 0), DEFAULT_REWARD)
	merged.paid = mine.paid or theirs.paid
	merged.refunded = mine.refunded or theirs.refunded
	merged.refundDue = mine.refundDue or theirs.refundDue
	-- once a manager has cleared a member's debt, no older row can put it back
	merged.paidUp = mine.paidUp or theirs.paidUp
	if (theirs.clearedAt or 0) > (mine.clearedAt or 0) then
		merged.clearedAt, merged.clearedBy = theirs.clearedAt, theirs.clearedBy
	end
	if (theirs.reborn or 0) > (mine.reborn or 0) then merged.reborn = theirs.reborn end
	if (theirs.klevel or 0) > (mine.klevel or 0) then merged.klevel = theirs.klevel end
	-- A layer is only a letter while it is inside its hour. Never copy an expired one, and never
	-- let an old client's row put a stale letter back over a newer reading we already have.
	local mineLayer, theirsLayer = ns.LayerFresh(mine), ns.LayerFresh(theirs)
	local mineLayerAt = tonumber(mine.klayerAt) or tonumber(mine.at) or 0
	local theirsLayerAt = tonumber(theirs.klayerAt) or tonumber(theirs.at) or 0
	if theirsLayer and (not mineLayer or theirsLayerAt > mineLayerAt) then
		merged.klayer = ns.LayerValue(theirsLayer)
		merged.klayerAt = theirsLayerAt
		merged.layerNew = true
	end
	-- keep the freshest sighting, so a later live sighting wins over an old "near where I died"
	if SpotBetter(theirs.spot, mine.spot) then
		merged.spot = theirs.spot
		MapLib.pinDirty = true
	end
	-- The guild's permanent KOS mark is sticky: once a client knows the name is on that list, an
	-- older copy of the row cannot take it off again.
	merged.kos = mine.kos or theirs.kos
	if (theirs.name or "") ~= "" then merged.name = theirs.name end
	if (theirs.class or "") ~= "" and (mine.class or "") == "" then merged.class = theirs.class end
	if (theirs.fundedBy or "") ~= "" then merged.fundedBy = theirs.fundedBy end
	if (theirs.paidTo or "") ~= "" then merged.paidTo = theirs.paidTo end
	if (theirs.refundedTo or "") ~= "" then merged.refundedTo = theirs.refundedTo end
	if not merged.fundedAt or merged.fundedAt == 0 then merged.fundedAt = theirs.fundedAt end
	for i = 1, #theirs.victims do AddUnique(merged.victims, theirs.victims[i], MAX_VICTIMS) end
	for i = 1, #theirs.claims do
		local c = theirs.claims[i]
		local known = false
		for j = 1, #merged.claims do if merged.claims[j].name == c.name then known = true end end
		if not known then merged.claims[#merged.claims + 1] = c end
	end
	return merged
end

-- A level or layer this client proved is never lost to a guild row. Money, spots, claims and
-- removals still sync normally; only these two fields are pinned for the rest of the session.
local function KeepLocalProof(e)
	local p = type(ns.localProof) == "table" and ns.localProof[e.guid] or nil
	if not p then return end
	if Num(p.klevel, 1, 100) then e.klevel = p.klevel end
	local proofLayer = ns.LayerFresh(p)
	if proofLayer then
		e.klayer = ns.LayerValue(proofLayer)
		e.klayerAt = tonumber(p.klayerAt) or 0
		e.layerNew = true
	end
end

local function ApplyEntry(remote, sender)
	if not ns.HasGuildAccess() or Board.Expired(remote, Clock()) then return false end
	Board.MonthTerm(remote)
	local s = Store()
	-- A manager's delete is final. An ordinary copy of the row never brings a deleted name back,
	-- however new its stamp looks on another clock. Only a fresh add (reborn > the delete) can.
	local tomb = tonumber(s.removed[remote.guid]) or 0
	if tomb > 0 and (tonumber(remote.reborn) or 0) <= tomb then return false end
	local mine = s.entries[remote.guid]
	if not Board.CanManageSender(sender) then
		-- Never accept a completed refund, an early refund or a modern
		-- clearance from a regular member, even when field 31 is zero.
		if remote.refunded then return false end
		if remote.refundDue then
			local due = RefundDue(mine or remote, true)
			if not due or Clock() < due then return false end
		end
		remote.paidUp = remote.legacyPaidUp or false
		remote.clearedAt, remote.clearedBy = nil, nil
		if mine and (mine.refunded or mine.refundDue)
			and (tonumber(remote.reborn) or 0) <= (tonumber(mine.reborn) or 0) then return false end
	end
	if mine and mine.kos then remote.kos = true end
	-- A legacy row's "paid up" is an assumption from the old flat deposit, not a decision, so a
	-- live row's debt state always wins. A row without a real clearance time (an old client's
	-- plain copy, or one replayed by hand) can never wipe an officer's paid-up mark either.
	if mine and remote.legacyPaidUp then remote.paidUp = mine.paidUp and true or false end
	if mine and mine.paidUp and (tonumber(remote.clearedAt) or 0) <= 0 then
		remote.paidUp, remote.clearedAt, remote.clearedBy = true, mine.clearedAt, mine.clearedBy
	end
	local fresh = mine == nil
	if mine then
		local current = tonumber(mine.stamp) or 0
		if remote.stamp < current then return false end
		if remote.stamp == current then
			-- Snapshot the fields a merge can change, so an echo of a row this client already
			-- has is recognised as no change: no new stamp, no re-broadcast.
			local before = {
				kills = mine.kills, funded = mine.funded, paid = mine.paid,
				refunded = mine.refunded, refundDue = mine.refundDue, paidUp = mine.paidUp,
				clearedAt = mine.clearedAt, clearedBy = mine.clearedBy, reborn = mine.reborn,
				klevel = mine.klevel, klayer = mine.klayer, killAt = mine.killAt, at = mine.at,
				name = mine.name, reason = mine.reason, spot = mine.spot, want = mine.want,
			}
			local merged = MergeRows(mine, remote)
			KeepLocalProof(merged)
			local changed = false
			for k, v in pairs(before) do
				if merged[k] ~= v then changed = true break end
			end
			s.entries[remote.guid] = merged
		kosNameMapCache = nil
			if changed then
				Bump(merged)
				Broadcast(merged, true)
			end
			RefreshIfShown()
			return false
		end
	end
	Observe(remote.stamp)
	-- The shared kill time decides the board order. A sync arriving late must not move a name to
	-- the top; only an actual new kill does that. An old client has no killAt field at all - keep
	-- the at time it sent instead of stamping Clock(), which made an old row look freshly killed.
	local kt = tonumber(remote.killAt) or 0
	if kt > 0 then remote.at = kt else remote.at = tonumber(remote.at) or Clock() end
	remote.auto = false
	remote.src = "shared"
	KeepLocalProof(remote)
	s.entries[remote.guid] = remote
	kosNameMapCache = nil
	-- A real player's row replaces the name-only stand-in for the same name, exactly as AddKill
	-- does on the sender's client. Retire the stand-in here too, and mark it deleted, so a
	-- delayed old copy of that stand-in cannot bring the loose name back.
	if remote.guid and remote.guid:sub(1, 2) ~= "n:" and type(remote.name) == "string" and remote.name ~= "" then
		local looseKey = "n:" .. Clean(remote.name, MAX_NAME):lower()
		local loose = s.entries[looseKey]
		if loose and loose.guid == looseKey then
			if loose.kos then remote.kos = true end
			if loose.spot then MapLib.pinDirty = true end
			s.entries[looseKey] = nil
			local stamp = tonumber(remote.stamp) or Clock()
			if stamp > (tonumber(s.removed[looseKey]) or -1) then s.removed[looseKey] = stamp end
		end
	end
	-- A replacement row can also remove the previous sighting.
	if remote.spot or (mine and mine.spot) then MapLib.pinDirty = true end
	-- A row arriving already funded must put its skull up on this client straight away.
	QueueRefreshMarks()
	if tomb > 0 then s.removed[remote.guid] = nil end
	stats.applied = stats.applied + 1
	if not remote.quiet then Notify(remote, fresh) end
	RefreshIfShown()
	return true
end

local function ApplyRemoval(row, sender)
	if not Board.CanManageSender(sender) then return false end
	local f = Fields(row)
	local guid = Board.TargetID(f[2])
	local stamp = Num(f[3], 0, 4294967295)
	if not guid or not stamp then return false end
	local s = Store()
	Observe(stamp)
	local mine = s.entries[guid]
	-- A delete from a manager wins over every older copy of the row. Only a genuine fresh add on
	-- this client (reborn newer than the delete) outranks it, so an old R row cannot erase it.
	if mine and (tonumber(mine.reborn) or 0) > stamp then return false end
	s.entries[guid] = nil
	kosNameMapCache = nil
	if stamp > (tonumber(s.removed[guid]) or -1) then s.removed[guid] = stamp end
	MapLib.pinDirty = true
	QueueRefreshMarks()
	RefreshIfShown()
	return true
end

-- The gquit spit claim table lives at file scope: both the "S" claim
-- receiver (in the sync dispatch) and SpitOnLeave share it.
local spitClaims = {}
local function Handle(payload, sender)
	stats.recv = stats.recv + 1
	if type(payload) ~= "string" or payload == "" then return end
	if type(sender) == "string" then
        local from = sender:lower()
        local me = MyName():lower()
        if from == me or from == me .. "-" .. Realm():lower() then return end
    end
	for row in payload:gmatch("[^;]+") do
		local kind = row:sub(1, 1)
		if kind == "E" then
			local entry = ParseEntry(row)
			if entry then
				ApplyEntry(entry, sender)
			end
		elseif kind == "R" then
			ApplyRemoval(row, sender)
		elseif kind == "D" then
			local d = ParseDeath(row)
			if d then
                stats.deathRows = (stats.deathRows or 0) + 1
                if ApplyDeath(d) then stats.newDeaths = (stats.newDeaths or 0) + 1 end
            end
		elseif kind == "B" then
			local rec = Board.ParseBoardRow(row)
			if rec then
				if rec.kind == "P" then Board.ApplyBoardPaid(rec, sender)
				else Board.ApplyBoardCredit(rec) end
			end
		elseif kind == "L" then
			-- Audit rows are manager-only: no entry at all on a plain member's client.
			if Board.CanManage() then
				local rec = Board.ParseAudit(row)
				if rec then Board.ApplyAudit(rec, sender) end
			end
		elseif kind == "S" then
			-- a gquit-spit claim: another leadership client is spitting for
			-- this leaver, so ours backs off
			local who = Clean(row:match("^S~([^~]+)") or "", MAX_NAME)
			if who ~= "" then spitClaims[who:lower()] = Mono() end
		elseif kind == "I" then
			if ns.HandleInviteAsk then pcall(ns.HandleInviteAsk, row, sender) end
		elseif kind == "N" then
			local nf = Fields(row)
			if nf and nf[2] and SameName(nf[2], MyName()) then
				Say("%s is not their group leader, so no invite arrived - whisper them and ask their leader to invite you.", ns.ShortName(nf[3] or ""))
			end
		elseif kind == "Q" or kind == "H" then
			if not ns.lastDigest or Mono() - ns.lastDigest > 25 then
				ns.lastDigest = Mono()
				SendDigest(false)
			end
		end
	end
	-- The prune is a full pairs() over entries and tombstones: once per
	-- digest, not once per applied row.
	Trim()
end

local function OnAddonMessage(prefix, text, dist, sender)
	if Secret(prefix, text, dist, sender) then return end
	if prefix ~= PREFIX or type(sender) ~= "string" or not sender:find("%S") then return end
	if type(text) ~= "string" or text == "" then return end
	if dist == "WHISPER" and text:sub(1, 2) == "I~" then
		if ns.HandleInviteAsk then pcall(ns.HandleInviteAsk, text, sender) end
		return
	end
	if dist == "WHISPER" and text:sub(1, 2) == "N~" then
		local nf = Fields(text)
		if nf and nf[2] and SameName(nf[2], MyName()) then
			if nf[4] == "kos off" then
				Say("%s has Kill on Sight turned off, so their addon cannot invite you - ask them to turn it on.", ns.ShortName(nf[3] or "they"))
			else
				Say("%s is not their group leader, so no invite came - ask their leader to invite you.", ns.ShortName(nf[3] or "they"))
			end
		end
		return
	end
	if dist == "WHISPER" and text:sub(1, 2) == "A~" then
		local p = ns.pendingLayerAsk
		if p and SameName(sender, p.who) then
			Say("%s's addon answered and invited you - accept the invite.", ns.ShortName(p.who))
			ns.pendingLayerAsk = nil
		end
		return
	end
	if dist ~= "GUILD" then return end
	if Ask(IsInGuild) ~= true then return end
	text = Plain(text)
	if not text or text == "" then return end
	Board.CheckScope()
	local id, index, count = text:match("^C(%d+):(%d+):(%d+):")
	if id then
		id, index, count = tonumber(id), tonumber(index), tonumber(count)
		if not id or not index or not count or count < 1 or count > 40 or index < 1 or index > count then return end
		local body = text:match("^C%d+:%d+:%d+:(.*)$") or ""
		-- Two guildmates can pick the same chunk number at the same moment; the id alone would
		-- join one player's first half to the other player's second half and corrupt both rows.
		local key = tostring(sender or "") .. "|" .. id
		local slot = parts[key]
		if not slot or slot.count ~= count or Mono() - slot.at > 30 then
			slot = { count = count, got = {}, seen = 0, at = Mono() }
			parts[key] = slot
		end
		if not slot.got[index] then
			slot.got[index] = body
			slot.seen = slot.seen + 1
			-- A set stays alive while its parts keep arriving; only silence expires it.
			slot.at = Mono()
		end
		if slot.seen == count then
			local whole = {}
			for i = 1, count do whole[i] = slot.got[i] or "" end
			parts[key] = nil
			Handle(table.concat(whole), sender)
		end
		return
	end
	Handle(text, sender)
end

-- ============================================================================ the board

local function AddKill(guid, name, class, src, reason, spot, klevel, klayer)
	guid = Guid(guid)
	if not guid then return nil, "no guid" end
	local s = Store()
	local me = MyName()
	name = Clean(name or "", MAX_NAME)
	if name == "" then name = NameFromGUID(guid) or "Unknown" end
	class = ClassCode(class or "")
	if class == "" then class = ClassFromGUID(guid) or "" end

	local looseKey = "n:" .. name:lower()
	local loose = s.entries[looseKey]
	-- A delete is final: only a person bringing the name back brings it back. A fresh
	-- death capture must never resurrect a name somebody removed; an explicit click on
	-- the death feed (a history restore) or a hand-typed add may.
	local tomb = s.removed[guid] or s.removed[looseKey] or nil
	if tomb and src ~= "manual" and src ~= "history" then return nil, "deleted" end
	if loose then
		if loose.spot then MapLib.pinDirty = true end
		s.entries[looseKey] = nil
		if not s.entries[guid] then s.entries[guid] = loose end
		if s.entries[guid] == loose then
			loose.guid = guid
			BroadcastRemoval(looseKey)
		end
	end

	local e = s.entries[guid]
	local now = Clock()
	if not e then
		e = {
			guid = guid, name = name, class = class, kills = 0,
			want = 0, funded = 0, auto = true, at = now, killAt = now, by = me, src = src or "death",
			reason = "", victims = {}, claims = {}, paid = false,
			klevel = 0, klayer = 0, klayerAt = 0, layerNew = false, paidUp = false,
		}
		s.entries[guid] = e
	elseif e.refundDue then
		-- that refund is still owed back to its payer, so this kill waits for a fresh request
		e.paidTo, e.paidAt = nil, nil
		e.claims = {}
		e.paidUp = false
	elseif e.paid or e.refunded then
		-- a settled bounty does not pay twice: his next kill needs a fresh request
		e.paid = false
		e.refunded = nil
		e.refundDue = nil
		e.funded = 0
		e.paidUp = false
		e.fundedBy, e.fundedAt, e.paidTo, e.paidAt = nil, nil, nil, nil
		e.refundedTo, e.refundedAt = nil, nil
		e.clearedAt, e.clearedBy = nil, nil
		e.claims = {}
	end
	e.kills = (tonumber(e.kills) or 0) + 1
	e.at, e.killAt = now, now
	if spot then
		e.spot = spot
		MapLib.pinDirty = true
	end
	if name ~= "" then e.name = name end
	if class ~= "" then e.class = class end
	if Num(klevel, 1, 100) then e.klevel = klevel end
	-- Only the death that puts him on the board is a new kill. A row restored from shared history
	-- carries the old letter too, but it must never be shown again. Marking the kill new even when
	-- no layer was readable lets the delayed sighting fill one in inside that first hour.
	if src == "death" then
		e.layerNew = true
		if ns.LayerPart(klayer) then
			e.klayer = ns.LayerValue(klayer)
			e.klayerAt = now
		end
	end
	ns.RememberKillerInfo(guid, e.klevel, e.klayer, e.klayerAt, e.layerNew)
	e.want = math.max(tonumber(DB().defaultReward) or 0, tonumber(e.funded) or 0)
	e.cutPct = tonumber(e.cutPct) or tonumber(DB().cutPercent) or 0
	e.reason = Clean(reason or (src == "manual" and ("added by " .. me) or ("killed " .. me)), MAX_REASON)
	AddUnique(e.victims, me, MAX_VICTIMS)
	Bump(e)
	-- A name added again is a new life for this guid. The birth stamp travels on the row so every
	-- client can clear its delete marker; an old copy without it stays deleted.
	e.reborn = e.stamp
	if s.removed[guid] then s.removed[guid] = nil end
	Trim()
	Notify(e, e.kills == 1)
	Broadcast(e, false)
	RefreshIfShown()
	return e
end

local PoolKill

local function ClaimKill(guid, who)
	local e = Entry(guid)
	if not e or e.paid then return false, "paid" end
	local due = RefundDue(e)
	if e.refunded or e.refundDue or (due and Clock() >= due) then return false, "expired" end
	who = Clean(who or MyName(), MAX_NAME)
	if (tonumber(e.funded) or 0) <= 0 then
		Notice("%s killed %s, but no bounty is funded - nothing joins the prize pool.", who, e.name)
		return false, "unfunded"
	end
	AddClaim(e, who, Clock())
	Bump(e)
	Broadcast(e, false)
	RefreshIfShown()
	-- The monthly board counts only this exact kind of kill: a live, fully funded, unsettled bounty
	-- that somebody else paid for. A name, a pending job, a part-paid row or self-funding earns none.
	-- Its 70% share is booked into the month's single prize pool, not paid to this hunter now.
	local funded, want = tonumber(e.funded) or 0, tonumber(e.want) or 0
	if want > 0 and funded >= want and not e.refundDue and not e.refunded
		and not SameName(e.fundedBy, who) then
		local amount = math.min(funded, want)
		if Board.BoardCredit({ kind = "C", who = who, target = e.guid, tname = e.name,
			amount = amount, at = Clock() }) then
			PoolKill(e.guid, who)
		end
	end
	return true
end

-- A credited kill is settled: its 70% is now part of this month's single prize pool. "paid" here
-- means the bounty is closed (the bank keeps its 30%, the hunter's share is pooled), NOT that a
-- hunter was handed gold. The pool is paid once, to the board leader, with /kos boardpaid.
PoolKill = function(guid, by)
	local e = Entry(guid)
	if not e then return false, "no entry" end
	if (tonumber(e.funded) or 0) <= 0 then return false, "no money was ever funded" end
	if e.paid then return false, "already in the prize pool" end
	e.paid = true
	e.paidTo = Clean(by or (e.claims and e.claims[1] and e.claims[1].name) or "?", MAX_NAME)
	e.paidAt = Clock()
	e.paidBy = Clean(by or MyName(), MAX_NAME)
	e.refunded, e.refundDue = nil, nil
	e.refundedTo, e.refundedAt = nil, nil
	Bump(e)
	Broadcast(e, false)
	RefreshIfShown()
	Say("|cffffffff%s|r killed %s - %s goes into this month's prize pool; the bank keeps %s.",
		e.paidTo, ClassColor(e) .. e.name, Money(PayoutOf(e.funded)), Money(CutOf(e.funded)))
	return true
end

-- The refund is decided here, not done here. The gold is still in the bank and only a human can take
-- it out, so the board keeps it (funded stays) and it goes on the officers' list until somebody says
-- they actually handed it over.
local function Expire(guid, why)
	local e = Entry(guid)
	if why == "expired" then
		local due = RefundDue(e)
		if not due or Clock() < due then return false end
	elseif not Board.CanManage() then return false, Board.DENIED end
	if not e then return false, "no entry" end
	if e.paid then return false, "already paid" end
	if e.refunded then return false, "already handed back" end
	if e.refundDue then return false, "already waiting to be handed back" end
	local funded = tonumber(e.funded) or 0
	if funded <= 0 then return false, "nothing was funded" end
	if e.claims and #e.claims > 0 then
		return false, "somebody has claimed him - his 70% is in this month's prize pool"
	end
	e.refundDue = true
	e.refundedTo = Clean(e.fundedBy ~= "" and e.fundedBy or MyName(), MAX_NAME)
	e.refundedAt = Clock()
	e.want = math.max(tonumber(e.want) or 0, funded)
	Board.Audit("F", why == "expired" and "addon" or MyName(), e.name, Money(funded))
	Bump(e)
	Broadcast(e, false)
	RefreshIfShown()
	if why == "expired" then
		Say("|cffffffff%s|r expired unclaimed after %d days - %s goes back to %s.",
			e.name, tonumber(e.refundDays) or tonumber(DB().refundDays) or 0, Money(funded), e.refundedTo)
	else
		Say("|cffffffff%s|r is being refunded - %s goes back to %s.", e.name, Money(funded), e.refundedTo)
	end
	Say("the addon cannot take gold out of the bank: this stays on the officers' list until somebody hands it over. /kos officers")
	return true
end

local function Refund(guid)
	if not Board.CanManage() then return false, Board.DENIED end
	return Expire(guid, "manual")
end

-- Somebody took the gold out of the bank and gave it back: this is the only way a refund finishes.
local function ConfirmRefund(guid, by)
	if not Board.CanManage() then return false, Board.DENIED end
	local e = Entry(guid)
	if not e then return false, "no entry" end
	if not e.refundDue then return false, "no refund is waiting on him" end
	local amount = tonumber(e.funded) or 0
	e.refundDue = nil
	e.refunded = true
	e.refundedTo = Clean(e.refundedTo ~= "" and e.refundedTo or e.fundedBy or "?", MAX_NAME)
	e.refundedAt = Clock()
	e.refundedBy = Clean(by or MyName(), MAX_NAME)
	e.funded = 0
	e.want = 0
	e.claims = {}
	local s = Store()
	s.bank.refunded = (tonumber(s.bank.refunded) or 0) + amount
	s.bank.at = Clock()
	Board.Audit("H", by or MyName(), e.name, Money(amount))
	Bump(e)
	Broadcast(e, false)
	RefreshIfShown()
	Say("%s handed %s back to %s - off the officers' list.", e.refundedBy, Money(amount), e.refundedTo)
	return true, amount
end

-- The only per-bounty hand-over left is a refund. The hunter's 70% is never paid here: it waits in
-- this month's prize pool and goes to the board leader with /kos boardpaid.
local function HandOver(guid, by)
	local e = Entry(guid)
	if not e then return false, "no entry" end
	if e.refundDue then return (ConfirmRefund(guid, by)) end
	if e.paid then return false, "his 70% is already in this month's prize pool" end
	return false, "nothing to hand over on him - the board leader is paid at month end"
end

-- Anyone's client may sweep; the first broadcast wins because every row carries its revision.
local function Sweep()
	local now = Clock()
	if now <= 0 then return end
	Board.BoardRollover(now)
	Board.CleanScopes(now)
	RefreshIfShown()
	local s = Store()
	for _, e in pairs(s.entries) do
		local due = RefundDue(e)
		if due and now >= due then Expire(e.guid, "expired") end
	end
end

-- ============================================================================ who owes what

-- A live bounty is on trust: the member who asked for it owes 1g to the bank until a manager marks
-- him paid up. This list is derived from the shared entries, so every client agrees on it and no
-- extra wire message is needed - field 23 of an E row carries the cleared flag.
local function Ious()
	local out = {}
	for _, e in pairs(Store().entries) do
		local amount = tonumber(e.funded) or 0
		if amount > 0 and not e.paidUp and not e.refunded and not e.refundDue then
			out[#out + 1] = {
				kind = "iou", name = e.fundedBy ~= "" and e.fundedBy or "the requester",
				amount = amount, target = e.name, entry = e,
			}
		end
	end
	table.sort(out, function(a, b)
		if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
		return (a.target or "") < (b.target or "")
	end)
	return out
end

-- GM or Valar clears one member's whole unpaid list. It is a bookkeeping flag on the shared rows;
-- the addon never takes or gives a copper.
local function PaidUp(name, by)
	if not Board.CanManage() then return false, Board.DENIED end
	name = Clean(name or "", MAX_NAME)
	if name == "" then return false, "usage: /kos paidup <name>" end
	local n = 0
	for _, e in pairs(Store().entries) do
		if (tonumber(e.funded) or 0) > 0 and not e.paidUp
			and not e.refunded and not e.refundDue and SameName(e.fundedBy, name) then
			e.paidUp = true
			-- Kept on the shared row so the ledger can show the date and the person who cleared it
			-- on every client, not just the one that pressed the button.
			e.clearedAt, e.clearedBy = Clock(), Clean(by or MyName(), 24)
			Board.Audit("U", by or MyName(), e.name, "debt cleared for " .. name)
			Bump(e)
			Broadcast(e, false)
			n = n + 1
		end
	end
	RefreshIfShown()
	if n == 0 then return false, ("no unpaid bounty is owed by %s"):format(name) end
	Say("%s is marked paid up - %d bounty debt%s cleared.", name, n, n == 1 and "" or "s")
	return true, n
end

-- Declared here so the ledger's frozen-order helpers below capture this ui table, not a global.
local rowHeight, ui = 18, {}

-- The debts ledger. Every bounty paid on trust stays here after it is cleared, so the window shows
-- both what is owed now and what was paid up before. It is derived from the shared rows, so a
-- guildmate's /kos paidup reaches everybody; fields 31/32 carry the cleared date and cleanser.
ns.DebtLedger = function()
	local out = {}
	for _, e in pairs(Store().entries) do
		local amount = tonumber(e.funded) or 0
		local who = Clean(e.fundedBy, MAX_NAME)
		if who == "" and (e.refundDue or e.refunded) then who = Clean(ns.RefundName(e), MAX_NAME) end
		if amount > 0 and who ~= "" then
			local status, when, by, rank
			if e.refunded then
				status, when, by, rank = "refunded", e.refundedAt, ns.RefundName(e), 3
			elseif e.refundDue then
				status, when, by, rank = "refund due", e.fundedAt, "", 1
			elseif e.paidUp then
				status, when, by, rank = "paid up", e.clearedAt, e.clearedBy, 2
			else
				status, when, by, rank = "owes bank", e.fundedAt, "", 0
			end
			out[#out + 1] = {
				guid = e.guid, who = who, amount = amount,
				target = Clean(e.name, MAX_NAME) or "?", status = status,
				when = tonumber(when) or 0, by = by or "", rank = rank,
			}
		end
	end
	table.sort(out, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		if a.when ~= b.when then return a.when > b.when end
		return (a.who or "") < (b.who or "")
	end)
	return out
end

-- Same rule as the enemy board: the visible order is frozen while the tab is open. A sync that
-- clears a debt must not reshuffle the names already on screen.
ns.FreezeLedgerOrder = function()
	ui.ledgerOrder, ui.ledgerFresh = {}, true
	for i, row in ipairs(ns.DebtLedger()) do ui.ledgerOrder[i] = row.guid end
end

local function LedgerRows()
	 local all = ns.DebtLedger()
	 if type(ui.ledgerOrder) ~= "table" then ns.FreezeLedgerOrder() end
	 local byGuid, list, seen = {}, {}, {}
	 for i = 1, #all do byGuid[all[i].guid] = all[i] end
	 for i = 1, #ui.ledgerOrder do
		 local row = byGuid[ui.ledgerOrder[i]]
		 if row then list[#list + 1] = row seen[row.guid] = true end
	 end
	 for i = 1, #all do
		 if not seen[all[i].guid] then
			 list[#list + 1] = all[i]
			 ui.ledgerOrder[#ui.ledgerOrder + 1] = all[i].guid
		 end
	 end
	 return list
end

-- Every payment the bank still has to make, derived from the board itself so it travels with it:
--   monthly this month's single prize pool (all the 70% shares), owed to the board leader;
--           after a rollover, last month's pool stays here until a human records the hand-over.
--   refund  an unclaimed deposit goes back to whoever paid it in
-- Hunters are NOT paid per kill any more. The addon never moves gold, so these stay on the
-- officers' list until a human records the hand-over.
local function Debts()
	local out = {}
	local board = Store().board
	if board.month ~= "" then
		local winner = Board.BoardWinner(board.month)
		local fund = Board.FundForMonth(board.month)
		local a = board.award
		if winner and fund > 0
			and not (a.month == board.month and SameName(a.who, winner.who)) then
			out[#out + 1] = {
				kind = "monthly", name = winner.who, amount = fund, to = winner.who,
				hunter = winner,
			}
		end
	end
	local past = Board.PastPrize()
	if past then
		out[#out + 1] = {
			kind = "monthly", name = past.who, amount = past.prize, to = past.who,
			history = past,
		}
	end
	for _, e in pairs(Store().entries) do
		local funded = tonumber(e.funded) or 0
		if e.refundDue and not e.refunded and not e.paid then
			out[#out + 1] = {
				kind = "refund", name = e.name, amount = funded, entry = e,
				to = ns.RefundName(e),
			}
		end
	end
	local rank = { monthly = 0, refund = 1 }
	table.sort(out, function(a, b)
		if (a.kind or "") ~= (b.kind or "") then return (rank[a.kind] or 9) < (rank[b.kind] or 9) end
		if (a.amount or 0) ~= (b.amount or 0) then return (a.amount or 0) > (b.amount or 0) end
		return (a.name or "") < (b.name or "")
	end)
	return out
end

local function OwedTotal(list)
	local total = 0
	for i = 1, #list do total = total + (tonumber(list[i].amount) or 0) end
	return total
end

-- The line that goes to the officers. Short enough for one chat message: members who still owe
-- the bank for a live bounty first, then the payments the bank has not handed over yet.
local function OwedLine(limit, preBank)
	local bank, ious = preBank or Debts(), Ious()
	if #bank == 0 and #ious == 0 then return nil end
	limit = limit or OFFICER_LIST
	local bits = {}
	if #ious > 0 then
		local names, total = {}, 0
		for i = 1, #ious do
			total = total + (tonumber(ious[i].amount) or 0)
			AddUnique(names, ious[i].name, 4)
		end
		if #names < #ious then names[#names + 1] = ("+%d more"):format(#ious - #names) end
		bits[#bits + 1] = ("members owe bank %s (%s)"):format(Money(total), table.concat(names, ", "))
	end
	if #bank > 0 then
		local paid = {}
		for i = 1, math.min(#bank, limit) do
			local d = bank[i]
			paid[#paid + 1] = ("%s %s %s"):format(
				Money(d.amount), d.kind == "refund" and "back to"
					or (d.kind == "monthly" and "prize pool to" or "to"), d.to)
		end
		if #bank > limit then paid[#paid + 1] = ("+%d more"):format(#bank - limit) end
		bits[#bits + 1] = ("bank owes %s: %s"):format(Money(OwedTotal(bank)), table.concat(paid, ", "))
	end
	return ("[KoS] %s - /kos owed"):format(table.concat(bits, "; "))
end

-- Officer chat only exists for the guild master and the first rank under him; "auto" uses what the
-- game says about this character's rank rather than guessing.
local function OfficerChannel()
	local mode = DB().officerMode or "auto"
	if mode == "guild" then return "GUILD" end
	if mode == "officer" then return "OFFICER" end
	-- Ask() only returns one value, and the rank is the third: read it directly so the guild master
	-- is not mistaken for a plain member.
	local rank
	if type(GetGuildInfo) == "function" then
		local ok, _, _, got = pcall(GetGuildInfo, "player")
		if ok and not Secret(got) then rank = got end
	end
	if type(rank) == "number" and rank <= 1 then return "OFFICER" end
	return "GUILD"
end

-- Chat needs a real key press or click on this client, so this is only ever called from a click or a
-- typed command. If the client refuses, the line lands in the chat box for one Enter.
local function PostOwed(channel)
	local list, ious = Debts(), Ious()
	if #list == 0 and #ious == 0 then Say("nothing is owed right now - the bank is square.") return false, "nothing" end
	local text = OwedLine()
	if #text > MSG_MAX then text = text:sub(1, MSG_MAX - 3) .. "..." end
	local ch = channel or OfficerChannel()
	local where = ch == "OFFICER" and "officer chat" or "guild chat"
	local ok = pcall(function() SendChatMessage(text, ch) end)
	if not ok then
		if pcall(function() ChatFrame_OpenChat(text) end) then
			Say("this client refused the %s line (it needs a key press) - it is in your chat box, press Enter.", where)
			return false, "opened"
		end
		Say("this client refused the %s line and the chat box could not be opened.", where)
		return false, "refused"
	end
	pendingOfficer = { text = text, at = Mono() }
	Say("said in %s: %s", where, text)
	return true
end

-- The reminder that keeps reminding. It cannot be posted for you (see above), so it says it here
-- every OFFICER_REMIND seconds for as long as one payment is open.
local function Remind()
	if DB().notices == false then return end
	local list, ious = Debts(), Ious()
	if #list == 0 and #ious == 0 then return end
	if #ious > 0 then
		local total = 0
		for i = 1, #ious do total = total + (tonumber(ious[i].amount) or 0) end
		Say("|cffffffffmembers still owe the bank %s|r (%d live bounty debt%s - /kos paidup <name>).",
			Money(total), #ious, #ious == 1 and "" or "s")
	end
	if #list > 0 then
		Say("|cffffffffthe guild bank still owes %s|r (%d payment%s not handed over yet).",
			Money(OwedTotal(list)), #list, #list == 1 and "" or "s")
		for i = 1, math.min(#list, 4) do
			local d = list[i]
			Say("  %s: %s %s", d.name, Money(d.amount),
				d.kind == "refund" and ("back to " .. d.to)
				or (d.kind == "monthly" and ("prize pool to " .. d.to)) or ("to " .. d.to))
		end
		if #list > 4 then Say("  and %d more - /kos owed", #list - 4) end
	end
	Say("  click |cffffffffOfficers|r in the window or type |cffffffff/kos officers|r to say it in %s.",
		OfficerChannel() == "OFFICER" and "officer chat" or "guild chat")
end

local function Remove(guid, force)
	if not Board.CanManage() then return false, Board.DENIED end
	local s = Store()
	local e = s.entries[guid]
	if not e then return false, "no entry" end
	if not force then
		if e.refundDue then
			return false, "the bank still has to hand that deposit back - /kos handed " .. (e.name or "")
		end
	end
	s.entries[guid] = nil
	Bump(e)
	-- A delete by the guild master or Valar is final. Use server time and the row's own birth stamp
	-- as the floor so an old client with a higher local counter cannot bring a stale copy back.
	-- This is the manager's own action, not a saved mode or a standing sync ticker.
	local born = tonumber(e.reborn) or 0
	local base = math.max(clock + 1, Clock(), born + 1, 1)
	if base > 4294967290 then base = clock + 1 end
	clock = base
	DB().clock = clock
	s.removed[guid] = base
	Board.Audit("R", MyName(), e.name, StateText(e) .. ", funded " .. Money(e.funded))
	MapLib.pinDirty = true
	BroadcastRemoval(guid)
	RefreshIfShown()
	return true
end

-- ============================================================================ deaths

local deathSerial, lastDeathKey, lastWhy = 0, nil, "no death seen yet"
local lastCaptureAt = nil
local lastRecap, lastDeathAt = nil, nil
local lastNoticeKey = nil

-- How many rows a recap table holds: normally an array, but the count is taken from the integer
-- keys the client actually left rather than trusting #, so an unsequenced table is still read.
local function CountRecapRows(events)
	local n = 0
	if not ReadableTable(events) then return 0 end
	for k, row in pairs(events) do
		-- Reject incomplete evidence rather than credit a different attacker.
		if Secret(k, row) or (type(row) == "table" and not ReadableTable(row)) then return 0 end
		if type(k) == "number" and k == math.floor(k) and k > n then n = k end
	end
	return n
end

local function RecapRows(events)
	return Ask(CountRecapRows, events) or 0
end

-- A number the row gives (a float included), or nil (nil, secret and unreadable all mean "the
-- client did not say", never "no").
local function RowNumber(v)
	if v == nil or Secret(v) then return nil end
	local ok, n = pcall(tonumber, v)
	if not ok or type(n) ~= "number" or n ~= n then return nil end
	return n
end

-- The killing blow, read the way the client's own Death Recap reads it (Blizzard_DeathRecap.lua:
-- the rows newest first, the first with overkill 0 or more is the one that killed). Deliberately
-- tolerant, because this client does not always fill every field: a float timestamp is floored, a
-- sourceGUID of a shape this addon cannot parse still leaves the killer's name, and a missing event
-- or flag mask is not a refusal. { row, index, stamp, at, guid, flags, event, name } or nil, why.
local function ReadRecapRow(row, i)
	local over = RowNumber(row.overkill)
	local stamp = RowNumber(row.timestamp)
	if stamp and (stamp < 0 or stamp > 4294967295) then stamp = nil end
	local flags = RowNumber(row.sourceFlags)
	return {
		row = row, index = i, over = over,
		stamp = stamp, at = stamp and math.floor(stamp) or nil,
		guid = Guid(row.sourceGUID),
		flags = flags and math.floor(flags) or nil,
		event = Plain(row.event),
		name = Clean(row.sourceName or "", MAX_NAME),
	}
end

local function KillingBlowRecap(events)
	local first, sawOver = nil, false
	for i = 1, RecapRows(events) do
		local row = events[i]
		if type(row) == "table" then
			local kb = ReadRecapRow(row, i)
			if not first then first = kb end
			if kb.over ~= nil and kb.over == math.floor(kb.over) then
				sawOver = true
				if kb.over >= 0 and kb.over <= 2147483647 then return kb end
			end
		end
	end
	-- (If not one row gave an overkill at all, this build leaves the field out entirely. The game's
	-- own window still treats the first row as the one that killed (causedDeath = i == 1), so that
	-- row is used rather than throwing the death away.)
	if not sawOver and first then return first end
	return nil, "no killing blow in the recap"
end

-- Whether the killing blow is a hostile player's damage. Only what the row actually says is used:
-- a row with no event is not refused for that, and a row with no flag mask is not refused either.
local function KillerIsHostile(kb)
	local event = kb.event
	if type(event) == "string" and event ~= "" and not event:match("_DAMAGE$") then
		return false, ("the killing blow was not damage (%s)"):format(event)
	end
	if kb.flags ~= nil and not (HasBit(kb.flags, 0x400) and HasBit(kb.flags, 0x40)) then
		return false, "the killer is not a hostile player"
	end
	return true
end

-- Whether a recap is this player's own death (a death counts only from the victim's own client). A
-- row that names its victim, in a shape this addon can parse, must name this player. A row that
-- names nobody - which is what the client's own last-death recap does - never vetoes, and a
-- destGUID this addon cannot parse is "unknown", not "somebody else".
local function VictimIsMe(events, myGuid)
	for i = 1, RecapRows(events) do
		local row = events[i]
		local dest = type(row) == "table" and row.destGUID or nil
		if not Secret(dest) and type(dest) == "string" and dest ~= "" then
			local d = Guid(dest)
			if d and myGuid and d ~= myGuid then return false end
		end
	end
	return true
end

-- Whether the player is in an instance, as the client answers it: true / false, or nil when the
-- client does not answer (nil is not "inside" - a death must not be thrown away because a single
-- API returned nothing).
local function InstanceState()
	local ok, inside = pcall(function() return IsInInstance and IsInInstance() end)
	if not ok or Secret(inside) then return nil end
	if inside == true or inside == 1 then return true end
	return false
end

local function CaptureDeath(serial)
	if serial ~= nil and serial ~= deathSerial then return false end
	local recap = C_DeathRecap
	if type(recap) ~= "table" or type(recap.HasRecapEvents) ~= "function"
		or type(recap.GetRecapEvents) ~= "function" then
		lastWhy = "this client has no death recap (C_DeathRecap)"
		return false
	end
	local okHas, has = pcall(recap.HasRecapEvents)
	if not okHas or Secret(has) or has ~= true then
		lastWhy = "the death recap is not ready"
		return false
	end
	local okRead, events = pcall(recap.GetRecapEvents)
	if not okRead or type(events) ~= "table" or RecapRows(events) == 0 then
		lastWhy = "the death recap is empty or unreadable"
		return false
	end
	lastRecap, lastDeathAt = events, Clock()
	if Ask(UnitIsDeadOrGhost, "player") == false then
		lastWhy = "the player is not dead"
		return false
	end
	local kb, why = KillingBlowRecap(events)
	if not kb then lastWhy = why or "no killing blow in the recap" return false end
	-- (From here the row says a player was involved, so a refusal is worth keeping: it is the
	-- only visible sign that a death happened and nothing came of it. It goes to the hidden
	-- notice buffer, not chat. Once per death, because the watch keeps asking while dead.)
	local playerLike = kb.flags ~= nil and HasBit(kb.flags, 0x40)
	local noticeKey = tostring(kb.stamp or ("d" .. tostring(serial or deathSerial)))
	local function Refuse(reason)
		lastWhy = reason
		if playerLike and DB().notices ~= false and noticeKey ~= lastNoticeKey then
			lastNoticeKey = noticeKey
			Notice("died to %s, but nothing was recorded: %s.", kb.name ~= "" and kb.name or "a player", reason)
		end
		return false
	end
	local now = Clock()
	if kb.stamp and (kb.stamp < now - DEATH_WINDOW or kb.stamp > now + 1) then
		return Refuse("that recap is from an earlier death")
	end
	local myGuid = Guid(Ask(UnitGUID, "player"))
	if not VictimIsMe(events, myGuid) then
		return Refuse("that recap is not yours")
	end
	if DB().ignoreInstances ~= false and InstanceState() == true then
		return Refuse("died in an instance (battlegrounds and arenas are ignored)")
	end
	local hostile, badWhy = KillerIsHostile(kb)
	if not hostile then return Refuse(badWhy or "the killer is not a hostile player") end
	-- (Identity is the GUID. The recap's own is used when it parses; otherwise the name it gives is
	-- looked up among the units this client can see. The board never invents one.)
	local guid = kb.guid or GuidForName(kb.name)
	if not guid then
		return Refuse(("the killer's GUID is unreadable (%s)")
			:format(kb.name ~= "" and kb.name or "no name given"))
	end
	local key = guid .. "@" .. (kb.stamp and tostring(kb.stamp) or ("d" .. tostring(serial or deathSerial)))
	if key == lastDeathKey then return true end
	local name = kb.name
	if name == "" or not name:find(" ") then
		local known = NameFromGUID(guid)
		if known then name = known end
	end
	if name == "" then name = "Unknown" end
	-- Look for him while the client can still see him. This has to happen before the board row is
	-- built because the spot is part of the row we share with the guild.
	local spot = CaptureSpot(guid, name, true)
	-- Read level and layer now, before the client drops the killer's plate after the death.
	local level, layer = ns.KillerInfo(guid, name, true)
	-- The history must still be recorded if an unrelated board update fails.
    local added, e = pcall(AddKill, guid, name, ClassFromGUID(guid) or "", "death", nil, spot, level, layer)
    if not added then e = nil end
	-- The guild's death feed: who killed whom, so every member sees the same history and can click
	-- the killer's name to ask for a bounty (the click is where the money rule begins, not here).
    local recorded = RecordDeath(guid, name, (e and e.class) or ClassFromGUID(guid) or "", MyName(), myGuid, spot, level, layer)
    if not recorded and not e then return Refuse("the feed could not save the death") end
    lastDeathKey, lastCaptureAt = key, Mono()
	-- The death screen often hides the killer's plate. Try again while he may still be on screen;
	-- only a real reading is kept - an unread layer stays unknown, never this player's layer.
	if e and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		for _, delay in ipairs({ 1, 4 }) do
			C_Timer.After(delay, function()
				if Entry(e.guid) == e then pcall(ns.FillKillerInfo, e) end
			end)
		end
	end
	lastWhy = e and ("counted: " .. e.name .. (ns.KillerLine(e) and (" (" .. ns.KillerLine(e) .. ")") or ""))
		or "death recorded in feed only"
	if DB().notices ~= false then
		if e then
			local where = SpotLine(e)
			local info = ns.KillerLine(e)
			Notice("%s killed you - added to the kill on sight list (a bounty asks for %s, live as soon as you request it).%s Where you were killed: %s",
				e.name, Money(tonumber(e.want) or 0),
				info and (" Killer: " .. info .. ".") or "",
				where or "no readable map point - /kos where shows what the client exposed")
		elseif playerLike then
            Notice("died to %s: %s.", name, tostring(lastWhy))
		end
	end
    return true
end

local function OnPlayerDead()
	lastCaptureAt = nil
	deathSerial = deathSerial + 1
	local serial = deathSerial
	if CaptureDeath(serial) then return end
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		for _, delay in ipairs({ 0.3, 1, 2, 4, 8 }) do
			C_Timer.After(delay, function()
				if serial == deathSerial then pcall(CaptureDeath, serial) end
			end)
		end
	end
end

-- Polling-only clients need a fresh serial after resurrection, even
-- if the next death has the same killer and no timestamp.
local function WatchDeath()
    local dead = Ask(UnitIsDeadOrGhost, "player")
    if dead == false and lastCaptureAt then
        lastCaptureAt = nil
        deathSerial = deathSerial + 1
    elseif dead == true and not lastCaptureAt then
        pcall(CaptureDeath)
    end
end

local function OnPartyKill(attackerGUID, targetGUID)
	if Secret(attackerGUID, targetGUID) then return end
	local victim = Guid(targetGUID)
	local attacker = Guid(attackerGUID)
	local mine = Guid(Ask(UnitGUID, "player"))
	if not victim or not attacker or not mine or attacker ~= mine then return end
	if DB().ignoreInstances ~= false and InstanceState() == true then return end
	if Entry(victim) then ClaimKill(victim, MyName()) end
end

-- ============================================================================ announcing

local function AnnounceText(e)
	if not e then return nil end
	local suffix = " " .. ns.KnownSpot(e, ".")
	local state = StateOf(e)
	local info = ns.KillerLine(e)
	-- Put the killer line before the location: chat truncates at 250 characters, and the location
	-- is the longest part. Losing the level/layer to the cut is what made them look unimplemented.
	local lead = info and (" Killer: " .. info .. ".") or ""
	-- A permanent list name is a standing guild order, not just tonight's death, so say so.
	local standing = e.kos and " and on the guild's permanent list" or ""
	if state == "unfunded" then
		return ("[KoS] %s%s is kill on sight%s - no bounty requested yet (%s).%s"):format(
			e.name, lead, standing, Money(DEFAULT_REWARD), suffix)
	end
	return ("[KoS] %s%s is kill on sight%s - %s live bounty, %s joins the prize pool on the kill, the bank keeps %s.%s"):format(
		e.name, lead, standing, Money(e.funded), Money(PayoutOf(e.funded)), Money(CutOf(e.funded)), suffix)
end

local function Announce(entry)
	if not entry then return false, "no entry" end
	local text = AnnounceText(entry)
	if not text then return false, "nothing to say" end
	if #text > 250 then text = text:sub(1, 250) end
	local ok = pcall(function() SendChatMessage(text, "GUILD") end)
	if not ok then
		local opened = pcall(function() ChatFrame_OpenChat(text) end)
		if opened then
			Say("this client refused the guild message (it needs a key press) - the line is in your chat box, press Enter.")
			return false, "opened"
		end
		Say("this client refused the guild message and the chat box could not be opened.")
		return false, "refused"
	end
	pendingAnnounce = { text = text, at = Mono() }
	return true
end

local function OnGuildChat(text, sender)
	if pendingAnnounce and SameName(sender, MyName()) then pendingAnnounce = nil end
end

-- ============================================================================ window

local ROWS = 10
local DEATH_ROWS = 5
-- 18 px rows leave a real footer in each list. At 20 px the last row touched
-- the constantly-changing spot and hint lines, which then wrapped over it.


-- =====================================================================
-- 2.0 glue: the refresh hook lives here so the engine's RefreshIfShown
-- calls land on the fresh page, and the sort helpers come across too.
-- =====================================================================
local refresh
-- Coalesced: during a sync burst every applied row asks for a refresh,
-- and a full board rebuild per row was a lag spike (a 100-row digest
-- meant 100 rebuilds). One refresh per 0.1s serves the whole burst.
local refreshQueued = false
RefreshIfShown = function()
	if not refresh then return end
	if refreshQueued then return end
	refreshQueued = true
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(0.1, function()
			refreshQueued = false
			pcall(refresh)
		end)
	else
		refreshQueued = false
		pcall(refresh)
	end
end

ns.RefundName = function(e)
	if not e then return "the payer" end
	local name = e.refundedTo
	if type(name) ~= "string" or name == "" then name = e.fundedBy end
	if type(name) ~= "string" or name == "" then name = "the payer" end
	return name
end

ns.KillTime = function(e)
	local t = tonumber(e and e.killAt) or 0
	if t <= 0 then t = tonumber(e and e.at) or 0 end
	return t
end

ns.EntryCompare = function(a, b)
	-- The board reads newest kill first, on every page: first page newest, last page oldest.
	-- Bounty state no longer outranks time, and a sync arriving late does not move a name up.
	local aa, bb = ns.KillTime(a), ns.KillTime(b)
	if aa ~= bb then return aa > bb end
	return (a.name or "") < (b.name or "")
end

local function SortedEntries()
	if not ns.HasGuildAccess() then return {} end
	local list = {}
	for _, e in pairs(Store().entries) do list[#list + 1] = e end
	table.sort(list, ns.EntryCompare)
	return list
end

-- The board's row order is frozen while the window is open: a sync changing money or state must
-- not make names jump. A REAL new kill is different - it belongs at the top, newest first. Track
-- the kill time each row had when the order was frozen; if it changed, that row is re-inserted at
-- the front in kill-time order. Rows whose kill time did not change keep their exact old position.
ns.FreezeBoardOrder = function()
	ui.order, ui.orderFresh, ui.orderKill = {}, true, {}
	for i, e in ipairs(SortedEntries()) do
		ui.order[i] = e.guid
		ui.orderKill[e.guid] = ns.KillTime(e)
	end
end

-- A copy stored under an alt must respect the active board's removal.
function Board.RemovedHere(mine, e)
	return mine.removed[e.guid] or (type(e.name) == "string" and mine.removed["n:" .. e.name:lower()])
end

-- The permanent list is ACCOUNT-WIDE: a standing kill order follows every
-- character. The active scope's rows come first (they are the synced ones);
-- rows living in other scopes on this account - an alt's realm/guild scope,
-- or rows captured while guild info was unreadable - are unioned in, deduped
-- by the name key so the same player never shows twice.
ns.KosList = function()
	if not ns.HasGuildAccess() then return {} end
	local list, seen, mine = {}, {}, Store()
	for _, e in ipairs(SortedEntries()) do
		if e.kos then
			list[#list + 1] = e
			local key = ns.KosKey(e.name) or e.guid
			if key then seen[key] = true end
		end
	end
	local db = DB()
	local scopes = type(db) == "table" and db.scopes or nil
	if type(scopes) == "table" then
		local extra = {}
		for _, s in pairs(scopes) do
			local entries = type(s) == "table" and s.entries or nil
			if type(entries) == "table" and s ~= mine then
				for _, e in pairs(entries) do
					if type(e) == "table" and e.kos then
						local key = ns.KosKey(e.name) or e.guid
						if key and not seen[key] and not Board.RemovedHere(mine, e) then
							seen[key] = true
							extra[#extra + 1] = e
						end
					end
				end
			end
		end
		table.sort(extra, function(a, b) return (a.name or "") < (b.name or "") end)
		for _, e in ipairs(extra) do list[#list + 1] = e end
	end
	return list
end

-- A permanent name may have been typed by hand long before that player was ever seen, so it has no
-- GUID (stored as "n:<name>"). The badge scan matches those rows by full name: lower case, realm
-- suffix dropped, whitespace trimmed to single spaces. It never matches on a bare first name, so "Bob" on the list
-- cannot put a skull over "Bob Two".
ns.KosKey = function(value)
	local plain = Plain(value)
	if not plain then return nil end
	plain = plain:lower():gsub("%-.*$", ""):gsub("%s+", " ")
	plain = plain:match("^%s*(.-)%s*$") or ""
	return plain ~= "" and plain or nil
end

ns.KosNameMap = function()
	if not ns.HasGuildAccess() then return {} end
	local now = Mono()
	if now > 0 and kosNameMapCache and now - kosNameMapAt < 2 then return kosNameMapCache end
	-- Built straight from the scopes' kos rows: a name map is never read in
	-- order, so the full copy + board sort KosList does is pure waste here -
	-- and this ran every 2s while plates were visible.
	local map = {}
	local seen = {}
	local function add(e)
		if type(e) == "table" and e.kos then
			local key = ns.KosKey(e.name)
			if key and not seen[key] then
				seen[key] = true
				map[key] = e
			end
		end
	end
	local mine = Store()
	for _, e in pairs(mine.entries) do add(e) end
	local scopes = DB().scopes
	if type(scopes) == "table" then
		for _, s in pairs(scopes) do
			if type(s) == "table" and s ~= mine and type(s.entries) == "table" then
				for _, e in pairs(s.entries) do
					if type(e) == "table" and not Board.RemovedHere(mine, e) then add(e) end
				end
			end
		end
	end
	kosNameMapCache, kosNameMapAt = map, now
	return map
end

ns.KosEntryByName = function(name)
	local want = ns.KosKey(name)
	if not want then return nil end
	for _, e in pairs(Store().entries) do
		if type(e) == "table" and e.kos and ns.KosKey(e.name) == want then return e end
	end
	return nil
end

local function ClassRGB(code)
	local hex = COLORS[code or ""] or "ffffff"
	return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

-- The death feed under the board: killer (class colour) - victim ("you" in gold) - when - bounty
-- state. Every row is clickable; the click is what starts a bounty (SelectKiller).
local function ReopenEntry(e)
	if not e or not (e.paid or e.refunded) then return false end
	e.paid, e.refunded, e.refundDue = false, nil, nil
	e.funded, e.fundedBy, e.fundedAt = 0, nil, nil
	e.paidUp = false
	e.paidTo, e.paidAt, e.refundedTo, e.refundedAt = nil, nil, nil, nil
	e.claims = {}
	e.want = math.max(tonumber(e.want) or 0, tonumber(DB().defaultReward) or 0)
	Bump(e)
	Broadcast(e, false)
	return true
end

local function FocusEntry(e)
	-- Selecting a name must never move the list. Only the Prev/Next buttons change ui.offset.
	ui.selected = e
	if not ui.frame then return end
	refresh()
end

-- The death row's killer is brought onto the board only by a click. A shared history row on its
-- own never puts anybody back: another member may have deliberately deleted him.
local function PrepareDeathKiller(d)
	local guid = Guid(d and d.kguid)
	if not guid then return nil, "no guid" end
	local e = Entry(guid)
	if not e then
		e = AddKill(guid, d.kname, d.kclass, "history",
			("killed %s"):format(d.vname ~= "" and d.vname or "a guild member"),
			d.spot, d.klevel, d.klayer)
		if not e then return nil, "the board refused him" end
		-- AddKill records the clicker as the victim; the death row knows who it really was.
		e.victims = {}
		if d.vname ~= "" then AddUnique(e.victims, d.vname, MAX_VICTIMS) end
		Bump(e)
		Broadcast(e, false)
	end
	local reopened = ReopenEntry(e)
	FocusEntry(e)
	return e, reopened
end

-- Left-click a killer: select him. Right-click: same selection plus a live 1g bounty.
function ns.SelectKiller(d, speak)
	local e, reopened = PrepareDeathKiller(d)
	if not e then return false, reopened end
	ns.FillKillerInfo(e)
	if speak ~= false and DB().notices ~= false then
		local line, tail
		if reopened then
			line = "the old bounty is settled - this starts a new one"
		elseif (tonumber(e.funded) or 0) > 0 then
			line = ("already has a live %s bounty"):format(Money(e.funded))
		elseif e.kos then
			line = "on the permanent kill on sight list - no bounty and no gold, he is just KILL"
		else
			line = ("no bounty yet - one asks for %s"):format(
				Money(math.max(0, (tonumber(e.want) or 0) - (tonumber(e.funded) or 0))))
		end
		if not e.kos then
			tail = ". |cffffffffRight-click|r him to put up a live bounty; the gold is owed to the bank and a manager clears it with /kos paidup."
		else
			tail = "."
		end
		local info = ns.KillerLine(e) or ns.KillerLine(d)
		Say("%s%s|r selected - %s%s%s",
			ClassColor(e), e.name, line, info and (" (" .. info .. ")") or "", tail)
	end
	return true, e
end

-- Shift is read at click time, the way the player is holding it. On this client a key state can be
-- refused, or arrive as a protected (secret) value, and a secret throws on ANY comparison - even
-- `down == true`. So the comparison itself happens inside the pcall, and a refused or secret read
-- counts as "cannot tell", never as a hard "no" (the old code compared outside the pcall, which is
-- what made the first shift + right-click fall through to a bounty: the click handler died).
--
-- Three sources, and the click only needs one of them to say "held":
--   1. MODIFIER_STATE_CHANGED: the client's own down/up record, a plain boolean that no protected
--      read can hide. This is what makes the FIRST shift + right-click work.
--   2. IsShiftKeyDown()
--   3. GetModifierState("SHIFT")
-- The event record only counts while it is fresh (60 s): a key-up missed after an alt-tab must never
-- turn a plain right-click into a permanent kill order.
ns.shiftDown, ns.shiftPat = nil, nil

function ns.KosNow()
	if type(GetTime) ~= "function" then return nil end
	local ok, now = pcall(GetTime)
	if ok and type(now) == "number" then return now end
	return nil
end

function ns.ShiftRead(fn, arg)
	if type(fn) ~= "function" then return nil end
	local ok, down = pcall(fn, arg)
	if not ok then return nil end
	local asked, yes = pcall(function() return down == true end)
	if not asked then return nil end
	return yes and true or false
end

function ns.ShiftFresh()
	if ns.shiftDown ~= true then return false end
	local now = ns.KosNow()
	if ns.shiftPat == nil or now == nil then return true end
	return (now - ns.shiftPat) <= 60
end

function ns.ShiftHeld()
	local live = ns.ShiftRead(IsShiftKeyDown)
	local mod = ns.ShiftRead(GetModifierState, "SHIFT")
	-- Kept only so /kos shift can prove what the client said at the moment of the click.
	ns.shiftLast = { live = live, mod = mod, cache = ns.shiftDown, fresh = ns.ShiftFresh() }
	if live == true or mod == true then
		ns.shiftDown, ns.shiftPat = true, ns.KosNow()
		return true
	end
	return ns.ShiftFresh()
end

-- Right-click a name on either list (or /kos bounty <name>): the bounty is live at once, shared with
-- the guild, and the requester owes 1g until a manager marks him paid up.
function ns.StartBounty(entry, speak)
	if not entry then return false, "no entry" end
	-- A permanent kill order is never a bounty - not even when it used to be one. Refuse before
	-- ReopenEntry can reset any money fields, so no click and no /kos command can put a 1g ask on a
	-- name the guild has already marked as KILL. Money that was already promised stays recorded.
	if entry.kos then
		if speak ~= false and DB().notices ~= false then
			Say("%s%s|r is on the permanent kill on sight list - no bounty and no gold, he is just KILL.",
				ClassColor(entry), entry.name ~= "" and entry.name or "that name")
		end
		return false, "permanent, no gold"
	end
	ns.FillKillerInfo(entry)
	local reopened = ReopenEntry(entry)
	FocusEntry(entry)
	local ok, why, need = StartJob(entry, speak)
	if ok and reopened and speak ~= false and DB().notices ~= false then
		Say("the old bounty is settled - this is a new live bounty.")
	end
	return ok, why, need
end

function ns.StartBountyFromDeath(d, speak)
	local e, why = PrepareDeathKiller(d)
	if not e then return false, why end
	return ns.StartBounty(e, speak)
end

-- Shift + right-click a name on the board: put him on the guild's Permanent KoS list. This is the
-- same flag the add box sets (wire field 37), so every guildmate receives the row and a death still
-- never adds anybody by itself.
function ns.MakePermanent(entry, speak)
	if not ns.HasGuildAccess() or not entry or Entry(entry.guid) ~= entry then return false, "no entry" end
	local name = entry.name or ""
	if entry.kos then
		if speak ~= false then
			Say("%s is already on the permanent kill on sight list.", name ~= "" and name or "that name")
		end
		return false, "already on the permanent list"
	end
	entry.kos = true
	-- A permanent row never asks for gold. Any money already promised stays as it was; the addon does
	-- not invent or move gold. This just stops a 1g ask being shown for a standing kill order.
	entry.want = 0
	Bump(entry)
	Broadcast(entry, false)
	FocusEntry(entry)
	if speak ~= false then
		Say("%s is now on the permanent kill on sight list for the whole guild. |cffffffffPost list|r gives the order to everyone - no bounty, no gold.",
			name ~= "" and name or "that name")
	end
	return true
end

-- Shift + right-click a name in the death feed: the same shortcut, from a death row instead of the
-- board. The row is brought onto the board by this click (a shared death row alone never adds
-- anybody), then marked permanent with no gold.
function ns.MakePermanentFromDeath(d, speak)
	local e, why = PrepareDeathKiller(d)
	if not e then return false, why end
	return ns.MakePermanent(e, speak)
end
-- Post the whole permanent list to guild chat in the guild's own words, the way a standing order is
-- given out: these players are KOS, no questions asked. A chat send only lands from a real click or
-- key press on this client, so this is a button and a /kos command - nothing posts by itself.
ns.PostPermanent = function(speak)
	local list = ns.KosList()
	if #list == 0 then
		Say("the permanent kill on sight list is empty - add a name first.")
		return false, "empty"
	end
	local head = "These players are KOS. No questions asked - just fucking them: "
	local budget = 255 - #head - 40
	local body, cut = "", 0
	for i = 1, #list do
		local e = list[i]
		local n = (e.name ~= "" and e.name) or "?"
		local piece = (body ~= "" and ", " or "") .. n
		if #body + #piece > budget then
			cut = cut + 1
		else
			body = body .. piece
		end
	end
	if body == "" then
		Say("those names are too long to post in one guild line - use /kos announce on one of them.")
		return false, "too long"
	end
	local text = head .. body
	if cut > 0 then
		text = text .. (" (+%d more on the Permanent KoS tab)"):format(cut)
	end
	if #text > 255 then text = text:sub(1, 255) end
	local ok = pcall(function() SendChatMessage(text, "GUILD") end)
	if not ok then
		local opened = pcall(function() ChatFrame_OpenChat(text) end)
		if opened then
			Say("this client refused the guild message (it needs a key press) - the line is in your chat box, press Enter.")
			return false, "opened"
		end
		Say("this client refused the guild message and the chat box could not be opened.")
		return false, "refused"
	end
	if speak ~= false then
		Say("posted the permanent kill on sight list to guild chat (%d name%s).", #list, #list == 1 and "" or "s")
	end
	return true
end

local function ShowWelcome(force)
	-- the first-run notice, as a Whitepaper window: the same rules the guild
	-- approved, and /kos notice reopens it any time
	if MytikasDB == nil then MytikasDB = {} end
	if not force and MytikasDB.welcomeShown then return end
	local f = OM.Window("MytikasWelcome", 560, 640, "DIALOG")
	OM.Header(f, "Kill on Sight - read this once", "FIRST RUN - HOW IT WORKS", OM.LOGO_ART)

	local warn = OM.Label(f, 13,
		"HEY. DONT YOU DARE SKIP THIS WITHOUT READING IT. DONT BE A MORON.",
		OM.LIVE[1], OM.LIVE[2], OM.LIVE[3], "CENTER", nil, true)
	warn:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -96)
	warn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, -96)
	warn:SetWordWrap(true)

	local card = OM.Card(f, 24, -130, -24, -(130 + 380))
	local body = OM.Label(card, 11, "", OM.INK[1], OM.INK[2], OM.INK[3])
	body:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -12)
	body:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -16, 12)
	body:SetJustifyH("LEFT")
	body:SetJustifyV("TOP")
	body:SetWordWrap(true)
	body:SetText(
		"1. BOARD (/kos): an enemy who kills a member is added, with level\n" ..
		"   and layer on NEW kills only, for one hour. A name is NOT a\n" ..
		"   bounty. Rows stay still. Only the guild master or Valar deletes.\n\n" ..
		"2. START: right-click his name (or /kos fund Name). One 1g bounty\n" ..
		"   is LIVE at once - no bank deposit, no waiting.\n\n" ..
		"3. OWED: the requester owes the 1g to the guild bank. /kos owed\n" ..
		"   and the Ledger tab show it. /kos paidup Name clears the debt.\n\n" ..
		"4. KILL: the bank keeps 30% (30s). The hunter's 70% (70s) joins\n" ..
		"   one prize pool - it is not paid at the kill.\n\n" ..
		"5. PRIZE: at month end the top hunter (most completed bounties)\n" ..
		"   wins the pool. An officer pays by hand; the addon never moves gold.\n\n" ..
		"6. REFUND: unclaimed bounties enter refund due after 30 days by default.\n\n" ..
		"7. DELETES: only the guild master or Valar deletes. A delete is\n" ..
		"   final. Add the name again by hand to bring it back.")

	local okBtn = OM.Button(f, "I have read this - open the guild window", 300, 34, "primary")
	okBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 24, 24)
	okBtn:SetScript("OnClick", function()
		MytikasDB.welcomeShown = true
		f:Hide()
	end)
	OM.Tip(okBtn, "Got it", "Closes this notice. /kos notice brings it back any time.")
	f:Show()
end

local function Find(input)
	input = Clean(input or "", MAX_NAME)
	if input == "" then return nil end
	local s = Store()
	local direct = s.entries["n:" .. input:lower()]
	if direct then return direct end
	local best
	for _, e in pairs(s.entries) do
		if SameName(e.name, input) then
			if not best or (tonumber(e.at) or 0) > (tonumber(best.at) or 0) then best = e end
		end
	end
	return best
end

local function Status()
	local recap = C_DeathRecap
	local has = "missing"
	if type(recap) == "table" and type(recap.HasRecapEvents) == "function" then
		local ok, yes = pcall(recap.HasRecapEvents)
		has = ok and tostring(yes) or "error"
	end
	local s = Store()
	local count = 0
	for _ in pairs(s.entries) do count = count + 1 end
	local money = BankMoney()
	Say("board: %d entries, %d queued - scope %s", count, Board.Pending(), Scope())
	local history = SortedDeaths(false)
    Say("guild feed: %d reports, latest: %s", #history, history[1] and Ago(history[1].at) or "none")
    Say("this session: %d death reports received, %d new; latest source: %s",
        stats.deathRows or 0, stats.newDeaths or 0,
        history[1] and (history[1].fromBoard and "board recovery" or "death report") or "none")
    Say("death recap: %s (ready now: %s) - last death: %s",
		type(recap) == "table" and "present" or "MISSING", has, lastWhy)
	Say("kill event: %s - in a guild: %s - sharing: %s - sent %d, refused %d, failed %d, heard %d",
		ns.partyKill and "registered" or "not registered", tostring(Ask(IsInGuild)),
		tostring(DB().share ~= false), stats.sent, stats.refused, stats.failed, stats.recv)
	Say("delete authority: guild master or %s only - their deletes stay final on every client",
		Board.MANAGER_RANK)
	local rankName, rankIndex
	if type(GetGuildInfo) == "function" then
		local ok, _, rn, ri = pcall(GetGuildInfo, "player")
		if ok and not Secret(rn, ri) then rankName, rankIndex = rn, ri end
	end
	Say("your rank: %s (index %s) - can remove/settle/clear debts: %s (needs GM or %s)",
		tostring(rankName or "UNREADABLE"), tostring(rankIndex or "?"),
		tostring(Board.CanManage()), Board.MANAGER_RANK)
	Say("guild bank gold: %s - daily withdrawal left: %s - bank keeps %d%%",
		money and Money(money) or "UNREADABLE",
		BankWithdraw() and Money(BankWithdraw()) or "unreadable", tonumber(DB().cutPercent) or 0)
	Say("bounties are live on request, no deposit needed - totals: bank keeps %s, prize paid out %s, prize pool %s, refunded %s",
		Money(s.bank.cut), Money(s.bank.paid), Money(s.bank.pool), Money(s.bank.refunded))
	local nextDue, nextName
	for _, e in pairs(s.entries) do
		local due = RefundDue(e)
		if due and (not nextDue or due < nextDue) then nextDue, nextName = due, e.name end
	end
	Say("refund policy: %d days unclaimed - %s", tonumber(DB().refundDays) or 0,
		nextDue and ("next: %s in %s"):format(nextName, Left(nextDue - Clock())) or "nothing waiting")
	local owed, debts = Ious(), Debts()
	Say("members owe the bank: %d debt(s), %s - bank owes: %d payment(s), %s - officer chat: %s",
		#owed, #owed > 0 and Money(OwedTotal(owed)) or "nothing",
		#debts, #debts > 0 and Money(OwedTotal(debts)) or "the bank is square",
		OfficerChannel() == "OFFICER" and "officer chat" or "guild chat")
	Say("addon channel: %s - prefix: %s", SendFn() and "available" or "missing", ns.prefixRegistered and "registered" or "no")
	Say("if a death went unrecorded, |cffffffff/kos recap|r prints what the client actually gave.")
end

-- What the client actually answers about the last death: the one thing that settles "why did it not
-- register" without guessing. Everything here is read through pcall/Secret, so a secret answer is
-- printed as <secret> instead of throwing.
local function ShowValue(v)
	if v == nil then return "nil" end
	if Secret(v) then return "<secret>" end
	local t = type(v)
	if t == "string" then
		if #v > 70 then v = v:sub(1, 70) .. "..." end
		return ("%q"):format(v)
	end
	if t == "number" or t == "boolean" then return tostring(v) end
	return "<" .. t .. ">"
end

local function RecapDump()
	DB()
	local build = "?"
	if type(GetBuildInfo) == "function" then
		local ok, v = pcall(GetBuildInfo)
		if ok and v ~= nil then build = tostring(v) end
	end
	Say("recap dump - client %s, KillOnSight %s", build, ns.VERSION)
	local r = C_DeathRecap
	Say("C_DeathRecap: %s", type(r))
	if ReadableTable(r) then
		local names = {}
		for k in pairs(r) do names[#names + 1] = tostring(k) end
		table.sort(names)
		Say("  members: %s", #names > 0 and table.concat(names, ", ") or "(none)")
		local okHas, has = pcall(function() return type(r.HasRecapEvents) == "function" and r.HasRecapEvents() end)
		Say("  HasRecapEvents(): ok=%s value=%s", tostring(okHas), okHas and ShowValue(has) or "error")
		local okGet, events = pcall(function() return type(r.GetRecapEvents) == "function" and r.GetRecapEvents() end)
		Say("  GetRecapEvents(): ok=%s type=%s rows=%s", tostring(okGet),
			okGet and type(events) or "error", okGet and tostring(RecapRows(events)) or "-")
		if okGet and type(events) == "table" then
			for i = 1, math.min(RecapRows(events), 3) do
				local row = events[i]
				if type(row) ~= "table" then
					Say("  row %d: %s (%s)", i, tostring(row), type(row))
				else
					local keys = {}
					for k in pairs(row) do keys[#keys + 1] = k end
					table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
					local parts = {}
					for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. "=" .. ShowValue(row[k]) end
					Say("  row %d: %s", i, #parts > 0 and table.concat(parts, " ") or "(no fields)")
				end
			end
		end
	end
	local guid = Ask(UnitGUID, "player")
	local okIn, inside, kind = pcall(IsInInstance)
	Say("player: %s | guid %s (parsed: %s)",
		ShowValue(Ask(UnitFullName, "player")), ShowValue(guid), tostring(Guid(guid)))
	Say("state: dead %s | instance %s (raw: %s, %s, %s) | server time %s",
		ShowValue(Ask(UnitIsDeadOrGhost, "player")), tostring(InstanceState()),
		tostring(okIn), tostring(inside), tostring(kind), tostring(Clock()))
	Say("last death: %s | key %s", tostring(lastWhy), tostring(lastDeathKey))
	if type(lastRecap) == "table" then
		Say("this addon has read a recap: %d row(s)%s", RecapRows(lastRecap),
			lastDeathAt and (", at " .. tostring(lastDeathAt)) or "")
	else
		Say("this addon has never read a recap.")
	end
	Say("ignore instances: %s | notices: %s | in a guild: %s",
		tostring(DB().ignoreInstances ~= false), tostring(DB().notices ~= false), tostring(Ask(IsInGuild)))
end

local function Help()
	Say("|cffffffff/kos|r - the board")
	Say("|cffffffff/kos add <name> [gold] [reason]|r - put a player on the board")
	Say("|cffffffff/kos guild <name> [reason]|r - add a name to the guild's permanent kill on sight list (Permanent KoS tab)")
	Say("|cffffffff/kos post|r - post the whole Permanent KoS list to guild chat in one line")
	Say("|cffffffff/kos bounty <name>|r, |cffffffff/kos fund <name>|r - put up a live 1g bounty now")
	Say("|cffffffff/kos paidup <name>|r - GM or " .. Board.MANAGER_RANK ..
		" only: mark a member's bounty debts paid")
	Say("|cffffffff/kos paid|r - each hunter's 70%% goes into this month's prize pool; /kos boardpaid records the hand-over")
	Say("|cffffffff/kos refund <name>|r - GM or " .. Board.MANAGER_RANK ..
		" only: decide an unclaimed bounty goes back")
	Say("|cffffffff/kos handed <name>|r - GM or " .. Board.MANAGER_RANK ..
		" only: you gave the money back; the refund is done")
	Say("|cffffffff/kos owed|r - who owes the bank for a live bounty, and what the bank has not handed over")
	Say("|cffffffff/kos log|r - who removed an entry, decided a refund, handed one back or paid the prize")
	Say("|cffffffff/kos chat|r - replay the hidden kill/death notices; |cffffffff/kos chat clear|r empties them")
	Say("|cffffffff/kos board|r - this month's ranking and the whole prize pool")
	Say("|cffffffff/kos boardpaid <name>|r - GM or " .. Board.MANAGER_RANK ..
		" only: you handed the board leader that pool")
	Say("|cffffffff/kos officers|r - say the owed line in officer chat (needs a click or this command)")
	Say("|cffffffff/kos officermode auto|officer|guild|r - where that line goes (now %s)", DB().officerMode or "auto")
	Say("|cffffffff/kos refunddays <n>|r - how long a bounty waits (now %d days, 0 = never)", tonumber(DB().refundDays) or 0)
	Say("|cffffffff/kos announce [name]|r - post one line to guild chat")
	Say("|cffffffff/kos swap [name]|r - ask the person who set the bounty for an invite onto their layer (hidden, like LayerSwap)")
	Say("|cffffffff/kos cut <pct>|r - what the bank keeps (now %d%%)", tonumber(DB().cutPercent) or 0)
	Say("|cffffffff/kos remove <name> [force]|r - GM or " .. Board.MANAGER_RANK ..
		" only: take one off the board (refused while money is owed)")
	Say("anyone can add a name, put up a bounty and announce it - only GM or " .. Board.MANAGER_RANK ..
		" can remove entries, clear a member's debt or record what the bank handed over.")
	Say("|cffffffff/kos reward <gold>|r, |cffffffff/kos list|r, |cffffffff/kos bank|r, |cffffffff/kos sync|r, |cffffffff/kos status|r")
	Say("|cffffffff/kos where [name]|r - last known location, killer level/layer and what this client exposed")
	Say("|cffffffff/kos pins|r - refresh and count the map pins (they expire after 30 minutes; addon users only)")
	Say("|cffffffff/kos badge|r - scan visible nameplates and say whether the skull is actually on the bounty")
	Say("|cffffffff/kos shift|r - show what this client reports about the shift key (use it if shift + right-click ever acts like a plain click)")
	Say("|cffffffff/kos warn|r - turn the local raid-style warning banner on/off (now %s)",
		DB().warnNearby == false and "off" or "on")
	Say("|cffffffff/kos recap|r - what the client gave about your last death (for a death that did not count)")
	Say("|cffffffff/kos kills|r - who killed who in the guild; |cffffffff/kos kills mine|r - only your deaths")
	Say("|cffffffff/kos share|r, |cffffffff/kos notices|r, |cffffffff/kos minimap|r, |cffffffff/kos reset|r")
	Say("|cffffffff/kos notice|r - show the read-this-first page again as a preview (no acknowledgement changes)")
end

-- Ported from 1.2.0 (its line 5199): add (or update) a name on the board. A hand-typed name has
-- no GUID yet, so it is stored under "n:<lowercase name>" and shared that way; the first time that
-- player is seen, AddKill folds the loose row onto his real GUID. "permanent" also puts the name on
-- the guild's Permanent KoS page.
function ns.AddName(name, want, reason, permanent)
	if not ns.HasGuildAccess() then return nil end
	name = Clean(name or "", MAX_NAME)
	if name == "" then return nil, "no name" end
	local s = Store()
	local guid = GuidForName(name)
	local e
	if guid then
		e = AddKill(guid, name, ClassFromGUID(guid), "manual", reason)
		if e then
			e.kills = math.max(0, (tonumber(e.kills) or 1) - 1)
			e.auto = false
			e.want = math.max(want or 0, tonumber(e.funded) or 0)
		end
	else
		local key = "n:" .. name:lower()
		e = s.entries[key]
		if not e then
			e = { guid = key, name = name, class = "", kills = 0, want = want or 0, funded = 0,
				auto = false, at = Clock(), by = MyName(), src = "manual",
				reason = (reason ~= "" and reason) or ("added by " .. MyName()),
				victims = {}, claims = {}, paid = false }
			s.entries[key] = e
		else
			if want and want > 0 then e.want = want end
			if reason and reason ~= "" then e.reason = reason end
		end
	end
	if not e then return nil, "could not add" end
	if permanent then
		e.kos = true
		-- A standing kill order is never a bounty: no ask, so no gold can ever be put on it from here.
		e.want = 0
	end
	Bump(e)
	-- Adding again is a new life for this row: the birth stamp clears every client's delete marker.
	e.reborn = e.stamp
	if e.guid and s.removed[e.guid] then s.removed[e.guid] = nil end
	Broadcast(e, false)
	return e
end

local function Handler(msg)
	if not ns.HasGuildAccess() then return end
	DB()
	msg = tostring(msg or "")
	local cmd, rest = msg:match("^%s*(%S*)%s*(.*)$")
	cmd = (cmd or ""):lower()
	rest = rest or ""
	if (cmd == "on" or cmd == "off") and ns.SetKosEnabled then
		ns.SetKosEnabled(cmd == "on")
		return
	end
	if cmd == "on" then
		ns.SetEnabled(true)
		Say("Kill on Sight is ON.")
		return
	end
	if cmd == "off" then
		ns.SetEnabled(false)
		Say("Kill on Sight is OFF.")
		return
	end
	if not ns.Enabled() then
		Say("Kill on Sight is OFF - use the button in the Mytikas window or /kos on to turn it back on.")
		return
	end
	if cmd == "" then ns.Toggle() return end

	if cmd == "add" then
		local name, gold, reason = rest:match("^(%S+)%s*(%S*)%s*(.*)$")
		if not name then Say("usage: /kos add <name> [gold] [reason]") return end
		local want
		-- the second word is only a gold amount when it starts like a number: "add Regular At the
		-- crossing" is a name and a reason, not a bad price
		if gold ~= "" and (gold:match("^%d") or gold:match("^%.%d")) then
			local g = tonumber(gold)
			if not g or g < 0 or g > 10000 then
				Say("usage: /kos add <name> [0-10000 gold] [reason]")
				return
			end
			want = math.max(0, math.floor(g * 10000 + 0.5))
		else
			want = tonumber(DB().defaultReward) or 0
			if gold ~= "" then
				reason = gold .. (reason ~= "" and (" " .. reason) or "")
			end
		end
		local e = ns.AddName(name, want, Clean(reason, MAX_REASON), false)
		if e then
			Say("%s added. /kos fund makes a %s bounty live at once.",
				e.name, Money(math.max(0, (tonumber(e.want) or 0) - (tonumber(e.funded) or 0))))
		end
		RefreshIfShown()
		return
	end

	-- The permanent guild list. Only a person can put a name here; a death never does.
	if cmd == "guild" or cmd == "guildkos" or cmd == "permanent" then
		local name, reason = rest:match("^(%S+)%s*(.*)$")
		if not name then Say("usage: /kos guild <name> [reason] - adds a permanent kill on sight name for the whole guild") return end
		local e = ns.AddName(name, 0, Clean(reason, MAX_REASON), true)
		if not e then Say("could not add that name.") return end
		Say("%s is on the Permanent KoS list for the whole guild - no bounty and no gold. |cffffffffPost list|r tells the guild.",
			e.name)
		RefreshIfShown()
		return
	end

	-- Give the standing order out to the guild: the whole permanent list in one line.
	if cmd == "post" or cmd == "guildpost" or cmd == "postkos" then
		ns.PostPermanent()
		return
	end

	if cmd == "bounty" or cmd == "job" then
		-- a typed name is strict: a name that is not on the board never falls back
		-- to whatever row happens to be highlighted
		local e = Find(rest)
		if not e and rest == "" then e = ui.selected end
		if not e then Say("nobody called %q is on the board.", Clean(rest, MAX_NAME)) return end
		local ok, why = ns.StartBounty(e, true)
		if not ok then Say("%s", tostring(why)) end
		return
	end

	if cmd == "fund" then
		local e = Find(rest)
		if not e and rest == "" then e = ui.selected end
		if not e then Say("nobody called %q is on the board.", Clean(rest, MAX_NAME)) return end
		local ok, _, why = StartJob(e, true)
		if not ok then Say("%s", tostring(why)) end
		return
	end
	if cmd == "paidup" then
		local ok, why = PaidUp(rest, MyName())
		if not ok then Say("%s", tostring(why)) end
		return
	end
	if cmd == "deposited" then
		Say("nothing to check: a bounty is live as soon as somebody asks for it. The requester owes the gold until a manager uses /kos paidup.")
		return
	end
	if cmd == "payout" or cmd == "paid" then
		Say("hunters are not paid per kill: each hunter's 70%% goes into this month's prize pool. " ..
			"The board leader is paid once at month end - /kos boardpaid records it.")
		return
	end
	if cmd == "refund" then
		local e = Find(rest)
		if not e then Say("nobody called %q is on the board.", Clean(rest, MAX_NAME)) return end
		local ok, why = Refund(e.guid)
		if not ok then Say("%s", tostring(why)) end
		return
	end
	if cmd == "handed" or cmd == "handback" then
		local e = Find(rest)
		if not e then Say("nobody called %q is on the board.", Clean(rest, MAX_NAME)) return end
		if not e.refundDue then
			Say("%s has no refund waiting - /kos refund %s marks one first.", e.name, e.name)
			return
		end
		local ok, why = ConfirmRefund(e.guid, MyName())
		if not ok then Say("%s", tostring(why)) end
		return
	end
	if cmd == "owed" then
		local list, ious = Debts(), Ious()
		if #list == 0 and #ious == 0 then
			Say("nobody owes anything - every bounty is either open or settled.")
			return
		end
		if #ious > 0 then
			local total = 0
			for i = 1, #ious do total = total + (tonumber(ious[i].amount) or 0) end
			Say("|cffffffffmembers owe the guild bank %s|r - %d live bounty debt%s:",
				Money(total), #ious, #ious == 1 and "" or "s")
			for i = 1, #ious do
				local d = ious[i]
				Say("  %d. %s owes %s for %s%s", i, d.name, Money(d.amount), d.target or "?",
					d.entry and d.entry.paidUp and " (already paid up)" or "")
			end
			Say("a manager clears them with |cffffffff/kos paidup <name>|r.")
		end
		if #list > 0 then
			Say("|cffffffffthe guild bank still owes %s|r - %d payment%s not handed over yet:",
				Money(OwedTotal(list)), #list, #list == 1 and "" or "s")
			for i = 1, #list do
				local d = list[i]
				Say("  %d. %s - %s %s%s", i, d.name, Money(d.amount),
					d.kind == "refund" and "back to "
						or (d.kind == "monthly" and "prize pool to " or "to "), d.to)
			end
		end
		Say("say it: |cffffffff/kos officers|r (%s) - refund: |cffffffff/kos handed <name>|r - prize: |cffffffff/kos boardpaid|r.",
			OfficerChannel() == "OFFICER" and "officer chat" or "guild chat")
		return
	end
	if cmd == "officers" then
		PostOwed()
		return
	end
	if cmd == "officermode" then
		local mode = (rest or ""):lower():match("^%s*(%a+)")
		if not mode then
			Say("officer lines go to: %s (auto) - usage: /kos officermode auto|officer|guild", OfficerChannel())
			return
		end
		if mode ~= "auto" and mode ~= "officer" and mode ~= "guild" then
			Say("usage: /kos officermode auto|officer|guild")
			return
		end
		DB().officerMode = mode
		Say("officer lines now go to %s (mode %s).", OfficerChannel(), mode)
		return
	end
	if cmd == "remove" then
		local force = false
		local name = rest
		local trimmed = name:match("^(.-)%s+force%s*$")
		if trimmed then force, name = true, trimmed end
		if name:lower() == "force" then force, name = true, "" end
		local e = Find(name)
		if not e and name == "" then e = ui.selected end
		if not e then Say("nobody called %q is on the board.", Clean(name, MAX_NAME)) return end
		local ok, why = Remove(e.guid, force)
		if not ok then
			Say("%s", tostring(why))
			Say("if the money really is gone, force it: |cffffffff/kos remove %s force|r", e.name)
			return
		end
		Say("%s removed.", e.name)
		if ui.selected and ui.selected.guid == e.guid then ui.selected = nil end
		RefreshIfShown()
		return
	end
	if cmd == "announce" then
		local e = Find(rest)
		if not e and rest == "" then e = ui.selected end
		if not e then Say("nothing to announce yet.") return end
		ns.FillKillerInfo(e)
		Announce(e)
		return
	end
	if cmd == "swap" or cmd == "swapto" then
		local e = Find(rest)
		if not e then e = ui.selected end
		ns.SwapToLayer(e)
		return
	end
	if cmd == "cut" then
		local pct = tonumber(rest)
		if not pct or pct < 0 or pct > 50 then Say("usage: /kos cut <0-50>") return end
		DB().cutPercent = math.floor(pct)
		Say("the bank now keeps %d%% of a funded bounty.", DB().cutPercent)
		return
	end
	if cmd == "refunddays" then
		local days = tonumber(rest)
		if not days or days < 0 or days > 365 then Say("usage: /kos refunddays <0-365>") return end
		DB().refundDays = math.floor(days)
		Say(DB().refundDays > 0
			and ("an unclaimed bounty now goes back to its payer after %d days."):format(DB().refundDays)
			or "unclaimed bounties now stay until somebody refunds them by hand.")
		return
	end
	if cmd == "reward" then
		local gold = tonumber(rest)
		if not gold or gold < 0 or gold > 10000 then Say("usage: /kos reward <0-10000 gold>") return end
		DB().defaultReward = math.floor(gold * 10000)
		Say("a bounty now asks for %s - live as soon as somebody requests it.", Money(DB().defaultReward))
		return
	end
	if cmd == "board" then
		Board.BoardPrint()
		return
	end
	if cmd == "boardpaid" then
		local ok, why = Board.BoardPaid(rest, MyName())
		if not ok then Say("%s", tostring(why)) end
		return
	end
	if cmd == "bank" then
		local money = BankMoney()
		local s = Store().bank
		Say("bank gold now: %s", money and Money(money) or "UNREADABLE")
		Say("bank keeps %s, prize paid out %s, prize pool %s, refunded %s - bounties are live on request",
			Money(s.cut), Money(s.paid), Money(s.pool), Money(s.refunded))
		local month = Board.BoardMonth(Clock())
		local owed = Board.FundForMonth(month)
		local a = Store().board.award
		if a.month == month and a.who and a.who ~= "" then owed = 0 end
		if owed <= 0 then
			local h = Board.PastPrize()
			if h then owed, month = h.prize, h.month end
		end
		Say("prize pool for %s: %s%s", month, Money(owed),
			owed > 0 and " (to the board leader - /kos boardpaid records the hand-over)"
				or " (nothing waiting)")
		return
	end
	if cmd == "kills" or cmd == "deaths" or cmd == "killed" then
		local mine = (rest or ""):lower():find("mine", 1, true) ~= nil
		local list = SortedDeaths(mine)
		if #list == 0 then
			Say(mine and "the guild has no death of yours recorded yet - a death shares itself with the guild."
				or "no guild deaths recorded yet - an enemy who kills a guild member appears here.")
			return
		end
		Say(mine and "|cffffffffwho killed you|r - newest first:"
			or "|cffffffffwho killed who in the guild|r - newest first:")
		for i = 1, math.min(#list, 15) do
			local d = list[i]
			local e = Entry(d.kguid)
			local bounty
			if not e then bounty = "not on the board"
			elseif (tonumber(e.funded) or 0) > 0 then bounty = Money(e.funded) .. " bounty"
			else bounty = StateText(e) end
			local where = SpotLine(d)
			local info = ns.KillerLine(d)
			Say("  %s%s|r killed %s - %s - %s%s%s", DeathColor(d), d.kname,
				SameName(d.vname, MyName()) and "|cffffffffyou|r" or (d.vname ~= "" and d.vname or "?"),
				Ago(d.at), bounty, info and (" - " .. info) or "", where and (" - " .. where) or "")
		end
		Say("click a killer's name in the window to select him and set a bounty: |cffffffff/kos|r")
		return
	end
	if cmd == "list" then
		local list = SortedEntries()
		if #list == 0 then Say("the board is empty.") return end
		for i = 1, math.min(#list, 25) do
			local e = list[i]
			Say("%d. %s%s|r - %s/%s - %d kill(s) - %s", i, ClassColor(e), e.name,
				Money(tonumber(e.funded) or 0), Money(tonumber(e.want) or 0), tonumber(e.kills) or 0, StateText(e))
		end
		return
	end
	if cmd == "log" then
		Board.LogPrint()
		return
	end
	if cmd == "chat" then
		if rest:lower():match("^clear") then
			ns.chatLog = {}
			Say("hidden kill notices cleared.")
			return
		end
		if #ns.chatLog == 0 then
			Say("no hidden kill notices yet.")
			return
		end
		Say("|cffffffffhidden kill notices (oldest first):|r")
		for i = 1, #ns.chatLog do Say("%d. %s", i, ns.chatLog[i]) end
		return
	end
	if cmd == "sync" then
		local sent, message = Board.AskForUpdates(true)
		if sent then pcall(SendDigest, true) end
		Say("%s", message)
		return
	end
	if cmd == "share" then
		DB().share = DB().share == false
		if not DB().share then Board.DiscardPending() end
		Say("sharing the board is now %s.", DB().share and "on" or "off")
		return
	end
	if cmd == "notices" then
		DB().notices = DB().notices == false
		Say("chat notices are now %s.", DB().notices and "on" or "off")
		return
	end
	if cmd == "minimap" then
		-- Shell owns the only button. Keep the legacy preference usable without it.
		local settings = MytikasLoaded and MytikasDB or DB()
		local on = settings.minimap == false
		if type(Mytikas_Minimap) == "function" then Mytikas_Minimap(on) end
		DB().minimap = on
		Say("the minimap button is now %s.", on and "shown" or "hidden")
		return
	end
	if cmd == "status" then Status() return end
	if cmd == "warn" then
		DB().warnNearby = DB().warnNearby == false
		ns.warned = {}
		Say("nearby bounty warnings are now %s (a local raid-style banner; no chat raid warning is sent).",
			DB().warnNearby == false and "off" or "on")
		return
	end
	if cmd == "badge" or cmd == "marks" then
		if ns.BadgeReport then pcall(ns.BadgeReport) end
		return
	end
	if cmd == "shift" then
		-- Proves, from a real click, which of the three shift sources this client gives us. Run it
		-- once on its own, then hold shift, right-click a name and run it again.
		local function Word(v)
			if v == true then return "held" end
			if v == false then return "not held" end
			return "cannot read"
		end
		local ev = ns.shiftDown == nil and "never seen" or (ns.shiftDown and "down" or "up")
		local now = ns.KosNow()
		if ns.shiftPat ~= nil and now ~= nil then
			ev = ev .. (", " .. math.floor(now - ns.shiftPat) .. "s ago")
		end
		Say("shift reads: IsShiftKeyDown %s; GetModifierState %s; client event %s",
			Word(ns.ShiftRead(IsShiftKeyDown)), Word(ns.ShiftRead(GetModifierState, "SHIFT")), ev)
		local last = ns.shiftLast
		if type(last) == "table" then
			Say("last name-row click: IsShiftKeyDown %s, GetModifierState %s, event %s -> %s",
				Word(last.live), Word(last.mod),
				last.cache == true and "down" or (last.cache == false and "up" or "unknown"),
				(last.live == true or last.mod == true or last.fresh) and "PERMANENT KoS" or "live 1g bounty")
		else
			Say("no name row has been clicked since this reload.")
		end
		Say("hold shift, right-click a name, then run /kos shift again to see what the client reported at that click.")
		return
	end
	if cmd == "notice" or cmd == "welcome" then
		Say("showing the read-this-first page as a preview; your acknowledgement is unchanged.")
		ShowWelcome(true)
		return
	end
	if cmd == "where" or cmd == "spot" then
		local e = Find(rest)
		if not e and rest == "" then e = ui.selected end
		if not e then
			Say("nobody called %q is on the board - select an enemy first. Client map reads: %s",
				Clean(rest, MAX_NAME), MapProbeLine())
			return
		end
		ns.FillKillerInfo(e)
		Say("%s: %s", e.name, SpotStatus(e))
		Say("killer: %s", ns.KillerLine(e) or "level and layer unknown - the client gave nothing readable")
		local cached = e and ns.seenLevels[e.guid]
		Say("level read: %s; guild roster: %s; Mytikas record: %s; LayerSwap layer: %s",
			cached and ("seen level " .. tostring(cached.level) .. " " ..
				(Clock() - (tonumber(cached.at) or 0)) .. "s ago") or "no sighting cached",
			tostring(ns.GuildLevel(e.name) or "unknown"),
			tostring(ns.MytikasLevel(e.guid, e.name) or "unknown"),
			tostring(ns.MyLayer() or "unknown"))
		Say("client map reads: %s", MapProbeLine())
		return
	end
	if cmd == "pins" then
		if not MapLib.Pins() then
			Say("map pins are unavailable - HereBeDragons-Pins did not load.")
			return
		end
		MapLib.pinDirty = true
		local n = MapLib.Refresh()
		Say("%d last-known location pin(s): %d on the world map, %d on the minimap.",
			n, MapLib.worldCount, MapLib.miniCount)
		Say("pins expire 30 minutes after the last sighting; /kos where still keeps the location.")
		Say("only people running Kill on Sight see them; a nearby point is not an exact killer pin.")
		if MapLib.GamepadUI() then Say("world map pins are off in the gamepad UI; minimap pins stay.") end
		return
	end
	if cmd == "recap" then RecapDump() return end
	if cmd == "reset" then
		local s = Store()
		-- The board, the tombstones and the entries are wiped; the bank ledger, the monthly
		-- prize rows and the audit history are guild money and guild history, so they stay.
		DB().scopes[Scope()] = { entries = {}, removed = {}, deaths = s.deaths or {},
			bank = s.bank or {}, board = s.board or {}, audit = s.audit or {}, ver = 1 }
		ui.selected = nil
		MapLib.pinDirty = true
		Say("this realm's board is wiped (the guild death history is kept).")
		RefreshIfShown()
		return
	end
	Help()
end

-- ============================================================================ nameplate badge
-- This local badge is NOT the shared raid marker - Forever refuses to let addons set that.
-- It uses Blizzard's own skull texture so it reads as the same icon, and it is drawn per client
-- for people running Kill on Sight. Nameplates are recycled between units, so the badge is made
-- once per plate and shown or hidden on every refresh; unfunded or settled targets get none.
local MARK_ART = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local marks = {}

-- A name is marked when it is on the guild's Permanent KoS list (no money involved at all) OR when it
-- is a live funded bounty. A permanent name stays marked even after its money is settled; a bounty
-- stops being marked the moment it is paid or refunded.
local function MarkWanted(e)
	if not e then return false end
	if e.kos then return true end
	if e.paid or e.refunded or e.refundDue then return false end
	return (tonumber(e.funded) or 0) > 0
end

-- A real RAID_WARNING chat send is protected on this client, but the game's own warning BANNER is
-- not: addons here already call RaidNotice_AddMessage(RaidWarningFrame, ...) from timers. Use that
-- for the "bounty is near me" notice - local to this hunter, no leader/assist needed, no spam chat.
ns.WARN_COOLDOWN = 30
ns.warned = ns.warned or {}
ns.BountyWarning = function(e)
	if not e then return end
	local name = (e.name ~= "") and e.name or "Unknown"
	local funded = tonumber(e.funded) or 0
	-- Same banner and sound for both kinds of target; only the wording changes. A Permanent KoS name
	-- carries no gold, so it never pretends there is a reward.
	local text = funded > 0
		and ("BOUNTY IN RANGE: %s (%s)"):format(name, Money(funded))
		or ("KOS IN RANGE: %s (Permanent KoS)"):format(name)
	local color = (type(ChatTypeInfo) == "table" and ChatTypeInfo["RAID_WARNING"])
		or { r = 1, g = 0.82, b = 0 }
	if type(RaidNotice_AddMessage) == "function" and type(RaidWarningFrame) == "table" then
		pcall(RaidNotice_AddMessage, RaidWarningFrame, text, color)
	elseif type(UIErrorsFrame) == "table" and type(UIErrorsFrame.AddMessage) == "function" then
		pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, text, 1, 1, 1)
	else
		Say("%s", text)
	end
	if type(PlaySoundFile) == "function" then
		pcall(PlaySoundFile, "Sound\\Interface\\RaidWarning.ogg")
	end
end

local function MakeMark(plate)
	local m = CreateFrame("Frame", nil, plate)
	m:SetSize(32, 32)
	local icon = m:CreateTexture(nil, "OVERLAY")
	icon:SetAllPoints(m)
	icon:SetTexture(MARK_ART)
	m.icon = icon
	return m
end

local lastSweepAt = 0
local function RefreshMarks()
	if not ns.Enabled() then
		for plate, m in pairs(marks) do m:Hide() end
		ns.warned = {}
		return
	end
	-- Keep the short sighting cache fed while the world is visible, before the death screen hides it.
	-- At half the per-unit probe cooldown: nothing can become probe-eligible
	-- sooner than 5s anyway, so walking ~50 unit tokens twice a second was
	-- ~100 pcall calls a second that all hit the cooldown.
	if Mono() - lastSweepAt >= 2.5 then
		lastSweepAt = Mono()
		for _, unit in ipairs(ns.InfoUnits()) do ns.RememberLevel(unit) end
	end
	if type(C_NamePlate) ~= "table" or type(C_NamePlate.GetNamePlateForUnit) ~= "function" then return end
	local seen = {}
	local nearby = {}
	local warn = (DB().warnNearby ~= false)
	if not warn then ns.warned = {} end
	-- One name lookup per refresh, not one per plate: name-only permanent rows have no GUID to match.
	local kosByName = ns.KosNameMap()
	for i = 1, 40 do
		local unit = "nameplate" .. i
		local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
		if ok and type(plate) == "table" then
			local guid = Guid(Ask(UnitGUID, unit))
			local e = guid and Entry(guid) or nil
			-- A hand-added Permanent KoS name has no GUID yet, so match the plate by its full name.
			-- Bounty rows keep matching by GUID only; a name never borrows a stranger's row.
			if not e then e = kosByName[ns.KosKey(Ask(UnitFullName, unit) or Ask(UnitName, unit)) or ""] end
			-- An older row may have been saved with both numbers at 0. A target we can actually see
			-- now is a real sighting, so fill what is missing; never fill from a name alone.
			-- One fill attempt per row per 5s: a fill walks every visible unit token and can
			-- read tooltips and the roster, so re-entering it twice a second was a spike.
			if e and guid and e.guid == guid and ((tonumber(e.klevel) or 0) <= 0 or not ns.LayerFresh(e)) then
				ns.fillTried = ns.fillTried or {}
				local nowM = Mono()
				if nowM - (ns.fillTried[guid] or 0) >= 5 then
					ns.fillTried[guid] = nowM
					pcall(ns.FillKillerInfo, e)
				end
			end
			if Ask(UnitIsPlayer, unit) ~= false and MarkWanted(e) then
				seen[plate] = true
				local m = marks[plate]
				if not m then
					m = MakeMark(plate)
					marks[plate] = m
				end
				m:SetPoint("CENTER", plate, "CENTER", 0, 30)
				m:Show()
				if warn then
					local key = e.guid or guid
					nearby[key] = true
					local now = Mono()
					local last = ns.warned[key]
					if not last or (now - last) >= ns.WARN_COOLDOWN then
						ns.warned[key] = now
						pcall(ns.BountyWarning, e)
					end
				end
			end
		end
	end
	-- Leaving the area (or settling the bounty) clears the repeat timer, so walking
	-- back into range fires the banner again instead of waiting out the cooldown.
	for guid in pairs(ns.warned) do
		if not nearby[guid] then ns.warned[guid] = nil end
	end
	for plate, m in pairs(marks) do
		if not seen[plate] then m:Hide() end
	end
end

-- /kos badge: prove what the scan above can actually see on this client. It is a diagnostic,
-- not a second badge path - the skull is still drawn only by RefreshMarks.
local function BadgeReport()
	if type(C_NamePlate) ~= "table" or type(C_NamePlate.GetNamePlateForUnit) ~= "function" then
		Say("no nameplate API here, so no badge can be drawn.")
		return
	end
	local plates, players, skulls = 0, 0, 0
	for i = 1, 40 do
		local unit = "nameplate" .. i
		local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
		if ok and type(plate) == "table" then
			plates = plates + 1
			if Ask(UnitIsPlayer, unit) ~= false then
				players = players + 1
				local guid = Guid(Ask(UnitGUID, unit))
				local name = Clean(Ask(UnitName, unit) or "?", MAX_NAME)
				local e = guid and Entry(guid) or nil
				if not e then e = ns.KosEntryByName(Ask(UnitFullName, unit) or name) end
				local m = marks[plate]
				if MarkWanted(e) and m and m:IsShown() then skulls = skulls + 1 end
				local why
				if not e then why = guid and "not on the board" or "no usable GUID"
				elseif not MarkWanted(e) then why = "not a funded live bounty"
				elseif not m then why = "badge frame missing"
				elseif not m:IsShown() then why = "badge hidden"
				elseif e.kos then why = "SKULL SHOWN (Permanent KoS)"
				else why = "SKULL SHOWN" end
				Say("plate %d: %s - %s", i, name, why)
			end
		end
	end
	Say("badge scan: %d plate(s), %d player(s), %d skull(s) on screen", plates, players, skulls)
	Say("nearby warning banner: %s (bounties and Permanent KoS; repeat %ds while one stays in range; never a chat raid warning)",
		DB().warnNearby == false and "off" or "on", tonumber(ns.WARN_COOLDOWN) or 30)
end

-- ============================================================================ wiring

local frame = CreateFrame("Frame")
ns.frame = frame
local handlers = {}

local function On(event, fn)
	handlers[event] = handlers[event] or {}
	table.insert(handlers[event], fn)
	local ok = pcall(frame.RegisterEvent, frame, event)
	if event == "PARTY_KILL" then ns.partyKill = ok end
end

frame:RegisterEvent("PLAYER_GUILD_UPDATE")
frame:RegisterEvent("GUILD_ROSTER_UPDATE")
frame:SetScript("OnEvent", function(self, event, ...)
	if event == "GUILD_ROSTER_UPDATE" or event == "PLAYER_GUILD_UPDATE" then
		rankOfCache = {}
		if not ns.HasGuildAccess() then Board.DiscardPending() else Board.CheckScope() end
	end
	if event == "PLAYER_GUILD_UPDATE" and not ns.HasGuildAccess() then
		pcall(MapLib.Release, nil)
		pcall(RefreshMarks)
	end
	-- A disabled addon does nothing in the world: no deaths, no sync, no plates, no reminders.
	-- ADDON_LOADED and PLAYER_LOGIN still pass so Init can run and the button can turn it back on.
	if not ns.Enabled() and event ~= "ADDON_LOADED" and event ~= "PLAYER_LOGIN" then return end
	local list = handlers[event]
	if not list then return end
	for i = 1, #list do
		local ok = pcall(list[i], ...)
		if not ok and DB().notices ~= false and not ns.reported then
			ns.reported = true
			Say("something in this addon failed (%s); /kos status still works.", tostring(event))
		end
	end
end)

-- The client's own shift record: a plain down/up boolean that no protected key read can hide.
-- ns.ShiftHeld uses it first, so the very first shift + right-click lands on the permanent list.
On("MODIFIER_STATE_CHANGED", function(key, state)
	if key ~= "LSHIFT" and key ~= "RSHIFT" and key ~= "SHIFT" then return end
	ns.shiftDown = (state == "DOWN")
	ns.shiftPat = ns.KosNow()
end)

-- Saved variables are ready here. Welcome, prefix and timers belong to PLAYER_LOGIN.
On("ADDON_LOADED", function(name)
	if name == "Mytikas" then DB() end
end)

-- The gquit spit: the game posts "<Name> has left the guild." as a system
-- message the moment it happens, so the chat is watched for it and EVERY
-- client running the addon answers it at once - the whole guild spits in
-- chorus, each member posting the text form, never the command.
local function SpitOnLeave(text)
	if type(text) ~= "string" then return end
	if not text:find("has left the guild", 1, true) then return end
	if Ask(IsInGuild) ~= true then return end
	if type(ns.Enabled) == "function" and not ns.Enabled() then return end
	local leaver = text:match("|Hplayer:([^|:]+)|h") or text:match("([^%s]+)%s+has left the guild")
	if not leaver or leaver == "" then return end
	leaver = Clean(leaver, MAX_NAME)
	if type(SendChatMessage) == "function" then
		-- the leading space: the text form, never the command. Silent: the
		-- guild sees the spit, the local log says nothing.
		pcall(SendChatMessage, " /spit", "GUILD")
	end
end
ns.SpitOnLeave = SpitOnLeave

On("PLAYER_LOGIN", function()
	DB()
	Board.EnsurePrefix()
end)

function Board.PrepareScope()
	if not ns.Enabled() or Board.preparedScope == Scope() then return end
	Board.CleanScopes(Clock())
	Board.BoardRollover(Clock())
	-- Permanent rows are ACCOUNT-WIDE: adopt any kos rows living in OTHER
	-- scopes (an alt's realm/guild scope, or the "?" scope a row landed in
	-- while guild info was still unreadable) into this character's own scope,
	-- then let the normal sync share them with the guild. One-time per row:
	-- after the first login the row lives here and nothing more is sent.
	if ns.Enabled() and type(DB().scopes) == "table" then
		local mine = Store()
		local adopted = 0
		for _, s in pairs(DB().scopes) do
			local entries = type(s) == "table" and s.entries or nil
			if type(entries) == "table" and s ~= mine then
				for _, e in pairs(entries) do
					if type(e) == "table" and e.kos and type(e.name) == "string" and e.name ~= "" then
						local key = ns.KosKey(e.name)
						local dup = false
						for _, m in pairs(mine.entries) do
							if type(m) == "table" and (m.guid == e.guid or (key and ns.KosKey(m.name) == key)) then
								dup = true
								break
							end
						end
						if not dup and not Board.RemovedHere(mine, e) then
							ns.AddName(e.name, 0, "", true)
							adopted = adopted + 1
						end
					end
				end
			end
		end
		if adopted > 0 then
			Say("permanent list repaired: %d name(s) adopted from another character's board.", adopted)
		end
	end
	Board.preparedScope = Scope()
end

On("PLAYER_GUILD_UPDATE", Board.PrepareScope)
On("PLAYER_LOGIN", function()
	Board.PrepareScope()
	if ns.Enabled() then ShowWelcome() end
	if type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
		local live = function() return ns.Enabled() end
		C_Timer.NewTicker(SEND_INTERVAL, function() if live() then pcall(Pump) end end)
		C_Timer.NewTicker(180, function() if live() then pcall(Sweep) end end)
		-- The debt reminder keeps coming back until somebody actually hands the gold over.
		C_Timer.NewTicker(OFFICER_REMIND, function() if live() then pcall(Remind) end end)
		-- A death watch, so a client that raises no PLAYER_DEAD still records who killed you.
		C_Timer.NewTicker(2, function() if live() then pcall(WatchDeath) end end)
		-- Nameplates come and go (and are recycled), so the bounty badge is reconciled often.
		C_Timer.NewTicker(0.5, function() if live() then pcall(RefreshMarks) end end)
		-- The map pins are changed by board updates and input-mode switches, not every frame.
		-- A pin also ages out on its own 30 minutes after the last sighting.
		C_Timer.NewTicker(1, function()
			if not live() then return end
			local ok, expired = pcall(MapLib.HasExpired)
			if MapLib.pinDirty or (ok and expired) then pcall(MapLib.Refresh) end
		end)
	end
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		-- Old rows stay in saved variables with 0 level/layer. Repair them from Mytikas evidence and
		-- LayerSwap's letter table on login so the board shows the fix without needing a new death.
		C_Timer.After(2, function() if ns.Enabled() then pcall(ns.BackfillSavedInfo) end end)
		C_Timer.After(8, function()
            if ns.Enabled() then
                Board.AskForUpdates(false)
                pcall(Sweep)
                pcall(SendDigest, false)
            end
        end)
		if type(C_Timer.NewTicker) == "function" then
            C_Timer.NewTicker(60, function()
                if not ns.Enabled() or not CanSend() then return end
                local rows = Deaths()
                if not ns.prefixRegistered or not rows[1] or Clock() - (tonumber(rows[1].at) or 0) >= HELLO_EVERY then
                    Board.AskForUpdates(false)
                end
            end)
        end
		C_Timer.After(20, function()
			-- Let other clients answer the first digest first, then remind debtors.
			if ns.Enabled() then pcall(Remind) end
		end)
	end
end)

On("PLAYER_ENTERING_WORLD", function()
	DB()
	if not MytikasLoaded and type(Mytikas_Minimap) == "function" then Mytikas_Minimap(DB().minimap) end
	MapLib.pinDirty = true
	pcall(RefreshMarks)
end)

-- Blizzard's gamepad map touches protected canvas state on this client. The ticker then clears the
-- world pins; the minimap ones are harmless and stay.
On("INPUT_DEVICE_INTERFACE_TRANSITION", function() MapLib.pinDirty = true end)

-- Plates churn constantly in combat: a full 40-plate rescan per
-- add/remove event was a spike, so the rescan is coalesced to one per
-- 0.25s however many plates came and went.
local marksQueued = false
QueueRefreshMarks = function()
	if marksQueued then return end
	marksQueued = true
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(0.25, function()
			marksQueued = false
			pcall(RefreshMarks)
		end)
	else
		marksQueued = false
		pcall(RefreshMarks)
	end
end
On("NAME_PLATE_UNIT_ADDED", function() QueueRefreshMarks() end)
On("NAME_PLATE_UNIT_REMOVED", function() QueueRefreshMarks() end)

On("PLAYER_DEAD", function() OnPlayerDead() end)
On("PARTY_KILL", function(a, b) OnPartyKill(a, b) end)
On("CHAT_MSG_ADDON", function(prefix, text, dist, sender) OnAddonMessage(prefix, text, dist, sender) end)
-- the visible ask in our own channel (LayerSwap's host scan): only
-- lines from the MytikasLayer channel count, so nothing anywhere else
-- can trigger a guild invite
On("CHAT_MSG_CHANNEL", function(text, sender, _, channelName)
	if type(text) ~= "string" or type(sender) ~= "string" then return end
	if Secret(text, sender) then return end
	if type(channelName) ~= "string" or channelName:lower() ~= ns.LAYER_CHANNEL_NAME then return end
	local killer, addressee = text:match("^Mytikas layer invite for (.+) %- (.+), please invite me$")
	if not killer or not addressee then return end
	if ns.HandleChannelAsk then pcall(ns.HandleChannelAsk, sender, Clean(killer, MAX_NAME), Clean(addressee, MAX_NAME)) end
end)
-- every guildmate joins the layer channel at login. The OLD passworded
-- channel is left first - that erases the game's stale remembered entries
-- for it, so its auto-rejoin can never pop the password dialog again -
-- and the fresh passwordless MytikasLayer2 joins silently behind General.
On("PLAYER_LOGIN", function()
	if Ask(IsInGuild) ~= true then return end
	pcall(LeaveChannelByName, ns.OLD_LAYER_CHANNEL)
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(2, function() if ns.JoinLayerChannel then pcall(ns.JoinLayerChannel) end end)
	else
		if ns.JoinLayerChannel then pcall(ns.JoinLayerChannel) end
	end
end)
On("CHAT_MSG_GUILD", function(text, sender) OnGuildChat(text, sender) end)
-- the gquit spit: fire the moment the game posts the leave
On("CHAT_MSG_SYSTEM", function(text) pcall(SpitOnLeave, text) end)
SLASH_KILLONSIGHT1 = "/kos"
SLASH_KILLONSIGHT2 = "/killonsight"
SlashCmdList["KILLONSIGHT"] = function(msg) Handler(msg) end

ns.Handler = Handler
ns.Init = function() return DB(true) end
-- The merged shell calls this from its on/off button; KoS stands alone if it is absent.
KillOnSight_SetEnabled = ns.SetEnabled
KillOnSight_Enabled = ns.Enabled
ns.ui = ui
ns.ShowWelcome = ShowWelcome
ns.PreviewWelcome = function() ShowWelcome(true) end
ns.Status = Status
ns.RecapDump = RecapDump
ns.CaptureDeath = CaptureDeath
ns.OnPlayerDead = OnPlayerDead
ns.OnPartyKill = OnPartyKill
ns.OnAddonMessage = OnAddonMessage
ns.ApplyEntry = ApplyEntry
ns.ApplyRemoval = ApplyRemoval
ns.ParseEntry = ParseEntry
ns.RowFor = RowFor
ns.AddKill = AddKill
ns.ClaimKill = ClaimKill
ns.Fund = Fund
ns.PoolKill = PoolKill
ns.Refund = Refund
ns.Expire = Expire
ns.ConfirmRefund = ConfirmRefund
ns.HandOver = HandOver
ns.Debts = Debts
ns.Ious = Ious
ns.PaidUp = PaidUp
ns.BoardMonth = Board.BoardMonth
ns.BoardRow = Board.BoardRow
ns.ParseBoardRow = Board.ParseBoardRow
ns.BoardCredit = Board.BoardCredit
ns.ApplyBoardCredit = Board.ApplyBoardCredit
ns.FundForMonth = Board.FundForMonth
ns.ApplyBoardPaid = Board.ApplyBoardPaid
ns.PastPrize = Board.PastPrize
ns.BoardScores = Board.BoardScores
ns.BoardRanks = Board.BoardRanks
ns.BoardWinner = Board.BoardWinner
ns.BoardRollover = Board.BoardRollover
ns.BoardPaid = Board.BoardPaid
ns.BoardPrint = Board.BoardPrint
ns.OwedTotal = OwedTotal
ns.OwedLine = OwedLine
ns.OfficerChannel = OfficerChannel
ns.PostOwed = PostOwed
ns.Remind = Remind
ns.Sweep = Sweep
ns.RefundDue = RefundDue
ns.Left = Left
ns.Remove = Remove
ns.CanManage = Board.CanManage
ns.MANAGER_RANK = Board.MANAGER_RANK
ns.AuditRow = Board.AuditRow
ns.ParseAudit = Board.ParseAudit
ns.LogPrint = Board.LogPrint
ns.StateOf = StateOf
ns.StateText = StateText
ns.StartJob = StartJob
ns.ReopenEntry = ReopenEntry
ns.PayoutOf = PayoutOf
ns.CutOf = CutOf
ns.Scope = Scope
ns.KosStore = Store
ns.Store = Store -- legacy export until the guild store loads
ns.Entry = Entry
ns.Pump = Pump
ns.QueueParts = QueueParts
ns.SendDigest = SendDigest
ns.Announce = Announce
ns.AnnounceText = AnnounceText
ns.Money = Money
ns.MyName = MyName
ns.SortedEntries = SortedEntries
ns.RecordDeath = RecordDeath
ns.ApplyDeath = ApplyDeath
ns.ParseDeath = ParseDeath
ns.DeathRow = DeathRow
ns.SortedDeaths = SortedDeaths
ns.Ago = Ago
ns.KillingBlowRecap = KillingBlowRecap
ns.CaptureSpot = CaptureSpot
ns.SpotLine = SpotLine
ns.MapPins = MapLib
ns.RefreshMapPins = function()
	MapLib.pinDirty = true
	return MapLib.Refresh()
end
ns.RefreshMarks = RefreshMarks
ns.BadgeReport = BadgeReport
ns.marks = marks
ns.BankMoney = BankMoney
ns.stats = stats
ns.queue = queue
ns.PREFIX = PREFIX
ns.db = function() return DB() end

-- ===========================================================================
-- The 2.0 KoS page, drawn on the Whitepaper primitives. Same data, same wire
-- format, same money rules - a completely fresh surface.
-- ===========================================================================

local function Toggle(force)
    OM.Show("kos")
end
ns.Toggle = Toggle

OM.RegisterPage("kos", function(pf)
    local wide = (tonumber(pf:GetWidth()) or 0) >= 1087
    local function column(x)
        if not wide then return pf end
        local frame = CreateFrame("Frame", nil, pf)
        frame:SetSize(560, 444)
        frame:SetPoint("TOPLEFT", pf, "TOPLEFT", x, 0)
        return frame
    end
    local left, right = column(-8), column(536)
    ui.frame = pf
    ui.tab = "board"
    ui.offset = 0
    ui.order = nil
    ui.mineOnly = false
    ui.feedOffset = 0
    -- 1.2.0 initialised these in its window builder; missing ones crashed
    -- their refresh (an uninitialized ledger offset is nil arithmetic)
    ui.ledgerOffset = 0
    ui.ledgerOrder = nil

    local ink, sub, soft, hair = OM.INK, OM.SUB, OM.SOFT, OM.HAIR
    local function ink3() return ink[1], ink[2], ink[3] end
    local function grey3() return sub[1], sub[2], sub[3] end

    -- the four views, stacked: exactly one is on screen per chip
    local views = {}

    ---------------------------------------------------------------- board view
    local boardCard = OM.Card(left, 24, -60, -24, wide and -396 or -360)
    views.board = boardCard
    local heads = { "ENEMY", "BOUNTY", "KILLS", "STATE" }
    -- one clean line per row: ENEMY is wide, BOUNTY only ever holds "-", "KILL"
    -- or a short amount, KILLS a count, and the STATE text grows inward from
    -- the right edge. Every label is no-wrap so a long value can never spill
    -- into the next column or onto the row below.
    local hx = { 16, 210, 300 }   -- card-relative, matching the row labels (row x=10 + 6/200/290)
    for i = 1, 4 do
        local h = OM.Label(boardCard, 11, heads[i], sub[1], sub[2], sub[3])
        if i == 4 then
            -- the STATE header sits at the card's right edge, above the
            -- right-anchored row states
            h:SetPoint("TOPRIGHT", boardCard, "TOPRIGHT", -16, -8)
            h:SetJustifyH("RIGHT")
        else
            h:SetPoint("TOPLEFT", boardCard, "TOPLEFT", hx[i], -8)
        end
    end

    ui.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Button", nil, boardCard)
        row:SetSize(492, 18)
        row:SetPoint("TOPLEFT", boardCard, "TOPLEFT", 10, -(30 + (i - 1) * 20))
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        row:SetScript("OnClick", function(self, button)
            local e = row.entry
            if not e then return end
            if button == "RightButton" then
                ui.selected = e
                if ns.ShiftHeld and ns.ShiftHeld() then
                    ns.MakePermanent(e)
                else
                    ns.StartBounty(e)
                end
            else
                ui.selected = e
                refresh()
            end
        end)
        local function cell(label, x, w)
            label:SetPoint("LEFT", row, "LEFT", x, 0)
            label:SetWidth(w)
            label:SetJustifyH("LEFT")
            label:SetWordWrap(false)   -- one line, never two
            return label
        end
        row.name = cell(OM.Label(row, 12, "", 1, 1, 1), 6, 190)
        row.reward = cell(OM.Label(row, 12, "", 1, 1, 1), 200, 84)
        row.kills = cell(OM.Label(row, 12, "", 1, 1, 1), 290, 44)
        -- right-anchored: long states ("in prize pool lvl60") can never touch
        -- the card border - the text grows inward, still on a single line
        row.state = OM.Label(row, 10, "", 1, 1, 1)
        row.state:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        row.state:SetJustifyH("RIGHT")
        row.state:SetWidth(146)
        row.state:SetWordWrap(false)
        ui.rows[i] = row
    end

    ui.spot = OM.Label(boardCard, 10, "LAST KNOWN LOCATION: select an enemy above",
        ink[1], ink[2], ink[3])
    ui.spot:SetPoint("BOTTOMLEFT", boardCard, "BOTTOMLEFT", 16, 34)
    ui.spot:SetWidth(430)

    local prevBtn = OM.Button(boardCard, "<", 26, 20, "ghost")
    prevBtn:SetPoint("BOTTOMLEFT", boardCard, "BOTTOMLEFT", 10, 6)
    prevBtn:SetScript("OnClick", function()
        if ui.offset > 0 then ui.offset = math.max(0, ui.offset - ROWS) end
        refresh()
    end)
    local pageLabel = OM.Label(boardCard, 10, "", sub[1], sub[2], sub[3])
    pageLabel:SetPoint("BOTTOM", boardCard, "BOTTOM", 0, 10)
    local nextBtn = OM.Button(boardCard, ">", 26, 20, "ghost")
    nextBtn:SetPoint("BOTTOMRIGHT", boardCard, "BOTTOMRIGHT", -10, 6)
    nextBtn:SetScript("OnClick", function()
        local list = SortedEntries()
        if ui.offset + ROWS < #list then ui.offset = ui.offset + ROWS end
        refresh()
    end)
    ui.pageLabel = pageLabel

    ---------------------------------------------------------------- feed view data
    local feedCard = OM.Card(right, 24, wide and -22 or -372, -24, wide and -162 or -512)
    views.feed = feedCard
    ui.feedTitle = OM.Label(feedCard, 11, "", ink[1], ink[2], ink[3])
    ui.feedTitle:SetPoint("TOPLEFT", feedCard, "TOPLEFT", 16, -6)
    local syncNote = OM.Label(feedCard, 10, "", sub[1], sub[2], sub[3])
    syncNote:SetPoint("BOTTOMLEFT", feedCard, "BOTTOMLEFT", 16, 5)
    local recoveryNote = OM.Label(feedCard, 10, "", sub[1], sub[2], sub[3])
    recoveryNote:SetPoint("BOTTOMRIGHT", feedCard, "BOTTOMRIGHT", -12, 5)
    local mineBtn = OM.Button(feedCard, "Mine", 46, 18, "ghost")
    mineBtn:SetPoint("TOPRIGHT", feedCard, "TOPRIGHT", -10, -4)
    mineBtn:SetScript("OnClick", function()
        ui.mineOnly = not ui.mineOnly
        ui.feedOffset = 0
        mineBtn:SetText(ui.mineOnly and "All" or "Mine")
        refresh()
    end)
    local older = OM.Button(feedCard, "Older", 52, 18, "ghost")
    local newer = OM.Button(feedCard, "Newer", 52, 18, "ghost")
    older:SetPoint("RIGHT", mineBtn, "LEFT", -4, 0)
    newer:SetPoint("RIGHT", older, "LEFT", -4, 0)
    older:SetScript("OnClick", function()
        ui.feedOffset = ui.feedOffset + DEATH_ROWS
        ui.refreshFeed()
    end)
    newer:SetScript("OnClick", function()
        ui.feedOffset = math.max(0, ui.feedOffset - DEATH_ROWS)
        ui.refreshFeed()
    end)
    ui.deaths = {}
    for i = 1, DEATH_ROWS do
        local row = CreateFrame("Button", nil, feedCard)
        row:SetSize(492, 16)
        row:SetPoint("TOPLEFT", feedCard, "TOPLEFT", 10, -(26 + (i - 1) * 18))
        row:RegisterForClicks("LeftButtonUp")
        row:SetScript("OnClick", function()
            if not row.death then return end
            if wide and ui.tab ~= "board" then ui.chips.board:GetScript("OnClick")() end
            ns.SelectKiller(row.death)
        end)
        row.killer = OM.Label(row, 11, "", 1, 1, 1)
        row.killer:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.killer:SetWidth(180) row.killer:SetJustifyH("LEFT") row.killer:SetWordWrap(false)
        row.victim = OM.Label(row, 11, "", 1, 1, 1)
        row.victim:SetPoint("LEFT", row, "LEFT", 190, 0)
        row.victim:SetWidth(84) row.victim:SetJustifyH("LEFT") row.victim:SetWordWrap(false)
        row.when = OM.Label(row, 11, "", 1, 1, 1)
        row.when:SetPoint("LEFT", row, "LEFT", 280, 0)
        row.when:SetWidth(74) row.when:SetJustifyH("LEFT") row.when:SetWordWrap(false)
        row.bounty = OM.Label(row, 11, "", 1, 1, 1)
        row.bounty:SetPoint("LEFT", row, "LEFT", 360, 0)
        row.bounty:SetWidth(126) row.bounty:SetJustifyH("LEFT") row.bounty:SetWordWrap(false)
        ui.deaths[i] = row
    end

    ---------------------------------------------------------------- detail view
    local detailCard = OM.Card(right, 24, wide and -174 or -524, -24, wide and -322 or -620)
    views.detail = detailCard
    ui.killerLine = OM.Label(detailCard, 11, "", ink[1], ink[2], ink[3])
    ui.killerLine:SetPoint("TOPLEFT", detailCard, "TOPLEFT", 16, -8)
    ui.killerLine:SetWidth(344)
    ui.killerLine:SetWordWrap(false)
    ui.detail = OM.Label(detailCard, 11, "select an enemy on the board", sub[1], sub[2], sub[3])
    ui.detail:SetPoint("TOPLEFT", detailCard, "TOPLEFT", 16, -24)
    ui.detail:SetWidth(330)
    ui.detail:SetWordWrap(true)
    local swapBtn = OM.Button(detailCard, "Ask layer invite", 130, 24, "ghost")
    swapBtn:SetPoint("TOPRIGHT", detailCard, "TOPRIGHT", -10, -10)
    swapBtn:SetScript("OnClick", function()
        local e = ui.tab == "ledger" and Store().entries[ui.ledgerSel] or ui.selected
        if e and ns.SwapToLayer then ns.SwapToLayer(e) end
    end)
    OM.Tip(swapBtn, "Ask layer invite",
        "Hidden-whispers the person who set the bounty (like LayerSwap): their addon invites you straight onto their layer.")

    ---------------------------------------------------------------- ledger view
    local ledgerCard = OM.Card(left, 24, -60, -24, wide and -396 or -520)
    views.ledger = ledgerCard
    -- empty state: a bare white card reads as broken, so say why it is empty
    ui.ledgerEmpty = OM.Label(ledgerCard, 12, "Nothing owed - every bounty is settled.",
        ink[1], ink[2], ink[3], "CENTER")
    ui.ledgerEmpty:SetPoint("CENTER", ledgerCard, "CENTER", 0, 26)
    ui.ledgerEmpty:SetWidth(440)
    ui.ledgerEmpty:Hide()
    ui.ledgerRows = {}
    for i = 1, 14 do
        local row = CreateFrame("Button", nil, ledgerCard)
        row:SetSize(492, 16)
        row:SetPoint("TOPLEFT", ledgerCard, "TOPLEFT", 10, -(24 + (i - 1) * 16))
        row.hl = row:CreateTexture(nil, "ARTWORK", nil, 1)
        row.hl:SetColorTexture(ink[1], ink[2], ink[3], 0.14)
        row.hl:SetAllPoints(row)
        row.hl:Hide()
        row:EnableMouse(true)
        row:SetScript("OnClick", function()
            if row.guid then
                ui.ledgerSel = row.guid
                if wide then refresh() else ui.refreshLedger() end
            end
        end)
        row.who = OM.Label(row, 11, "", ink[1], ink[2], ink[3])
        row.who:SetPoint("LEFT", row, "LEFT", 4, 0) row.who:SetWidth(120) row.who:SetJustifyH("LEFT")
        row.gold = OM.Label(row, 11, "", ink[1], ink[2], ink[3])
        row.gold:SetPoint("LEFT", row, "LEFT", 128, 0) row.gold:SetWidth(50) row.gold:SetJustifyH("LEFT")
        row.target = OM.Label(row, 11, "", sub[1], sub[2], sub[3])
        row.target:SetPoint("LEFT", row, "LEFT", 182, 0) row.target:SetWidth(110) row.target:SetJustifyH("LEFT")
        row.when = OM.Label(row, 11, "", sub[1], sub[2], sub[3])
        row.when:SetPoint("LEFT", row, "LEFT", 296, 0) row.when:SetWidth(60) row.when:SetJustifyH("LEFT")
        row.status = OM.Label(row, 11, "", ink[1], ink[2], ink[3])
        row.status:SetPoint("LEFT", row, "LEFT", 360, 0) row.status:SetWidth(110) row.status:SetJustifyH("LEFT")
        for _, label in ipairs({row.who, row.gold, row.target, row.when, row.status}) do label:SetWordWrap(false) end
        ui.ledgerRows[i] = row
    end
    ui.ledgerTotal = OM.Label(ledgerCard, 10, "", ink[1], ink[2], ink[3])
    -- clear of the pager buttons: the totals line used to touch the "<" box
    ui.ledgerTotal:SetPoint("BOTTOMLEFT", ledgerCard, "BOTTOMLEFT", 16, 34)
    -- the pager 1.2.0 had: 14 rows per page, like the board
    local ledgerPrev = OM.Button(ledgerCard, "<", 26, 20, "ghost")
    ledgerPrev:SetPoint("BOTTOMLEFT", ledgerCard, "BOTTOMLEFT", 10, 6)
    ledgerPrev:SetScript("OnClick", function()
        ui.ledgerOffset = math.max(0, ui.ledgerOffset - 14)
        refresh()
    end)
    local ledgerNext = OM.Button(ledgerCard, ">", 26, 20, "ghost")
    ledgerNext:SetPoint("BOTTOMRIGHT", ledgerCard, "BOTTOMRIGHT", -10, 6)
    ledgerNext:SetScript("OnClick", function()
        ui.ledgerOffset = ui.ledgerOffset + 14
        refresh()
    end)

    ---------------------------------------------------------------- hunters view
    local hunterCard = OM.Card(left, 24, -60, -24, wide and -396 or -520)
    views.hunters = hunterCard
    ui.hunterTitle = OM.Label(hunterCard, 12, "", ink[1], ink[2], ink[3], "LEFT", nil, true)
    ui.hunterTitle:SetPoint("TOPLEFT", hunterCard, "TOPLEFT", 16, -8)
    -- the empty month: a centred message plus a one-line explainer, instead of
    -- one lonely label in the card's top-left corner
    ui.hunterEmpty = OM.Label(hunterCard, 12, "the pool waits for the first kill",
        ink[1], ink[2], ink[3], "CENTER")
    ui.hunterEmpty:SetPoint("CENTER", hunterCard, "CENTER", 0, 12)
    ui.hunterEmpty:SetWidth(440)
    ui.hunterEmptySub = OM.Label(hunterCard, 10,
        "Kill anyone with a live bounty this month - the hunter with the most kills takes the whole pool.",
        sub[1], sub[2], sub[3], "CENTER")
    ui.hunterEmptySub:SetPoint("TOP", ui.hunterEmpty, "BOTTOM", 0, -6)
    ui.hunterEmptySub:SetWidth(440)
    ui.hunterEmpty:Hide()
    ui.hunterEmptySub:Hide()
    ui.hunterRows = {}
    for i = 1, 10 do
        local row = CreateFrame("Frame", nil, hunterCard)
        row:SetSize(492, 20)
        row:SetPoint("TOPLEFT", hunterCard, "TOPLEFT", 10, -(38 + (i - 1) * 22))
        row.rank = OM.Label(row, 11, "", 1, 1, 1)
        row.rank:SetPoint("LEFT", row, "LEFT", 4, 0) row.rank:SetWidth(40) row.rank:SetJustifyH("LEFT")
        row.who = OM.Label(row, 11, "", 1, 1, 1)
        row.who:SetPoint("LEFT", row, "LEFT", 50, 0) row.who:SetWidth(140) row.who:SetJustifyH("LEFT")
        row.count = OM.Label(row, 11, "", 1, 1, 1)
        row.count:SetPoint("LEFT", row, "LEFT", 196, 0) row.count:SetWidth(150) row.count:SetJustifyH("LEFT")
        row.credit = OM.Label(row, 11, "", 1, 1, 1)
        row.credit:SetPoint("LEFT", row, "LEFT", 356, 0) row.credit:SetWidth(126) row.credit:SetJustifyH("LEFT")
        ui.hunterRows[i] = row
    end

    ---------------------------------------------------------------- permanent view
    local permCard = OM.Card(left, 24, -60, -24, wide and -396 or -520)
    views.perm = permCard
    -- header: the raw name list needs one line of context
    local permHead = OM.Label(permCard, 12, "Permanent kill orders", ink[1], ink[2], ink[3])
    permHead:SetPoint("TOPLEFT", permCard, "TOPLEFT", 16, -8)
    local permSub = OM.Label(permCard, 10, "These names stay on the board until a GM deletes them.",
        sub[1], sub[2], sub[3])
    permSub:SetPoint("TOPLEFT", permCard, "TOPLEFT", 16, -26)
    ui.kosRows = {}
    for i = 1, 10 do
        local row = CreateFrame("Frame", nil, permCard)
        row:SetSize(492, 16)
        row:SetPoint("TOPLEFT", permCard, "TOPLEFT", 10, -(46 + (i - 1) * 16))
        row.name = OM.Label(row, 11, "", 1, 1, 1)
        row.name:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.name:SetWidth(200) row.name:SetJustifyH("LEFT") row.name:SetWordWrap(false)
        ui.kosRows[i] = row
    end
    -- the input sits right under the list: a label, the box, the two buttons
    local addLabel = OM.Label(permCard, 10, "Add a name (first and last name)",
        sub[1], sub[2], sub[3])
    addLabel:SetPoint("TOPLEFT", permCard, "TOPLEFT", 16, -(46 + 10 * 16 + 2))
    local addBox = OM.Card(permCard, 10, -(46 + 10 * 16 + 20), -10, -(46 + 10 * 16 + 20 + 34))
    local eb = CreateFrame("EditBox", nil, addBox)
    eb:SetPoint("TOPLEFT", addBox, "TOPLEFT", 14, -8)
    eb:SetPoint("BOTTOMRIGHT", addBox, "BOTTOMRIGHT", -14, 8)
    eb:SetFontObject(GameFontHighlightSmall)
    eb:SetTextColor(ink[1], ink[2], ink[3])
    eb:SetJustifyH("LEFT")
    eb:SetAutoFocus(false)
    local addBtn = OM.Button(permCard, "Add name", 140, 26, "primary")
    addBtn:SetPoint("TOPLEFT", permCard, "TOPLEFT", 10, -(46 + 10 * 16 + 62))
    addBtn:SetWidth(140) addBtn:SetHeight(26)
    addBtn:SetScript("OnClick", function()
        local name = eb:GetText()
        if name ~= "" then
            ns.AddName(name, nil, nil, true)
            eb:SetText("")
            refresh()
        end
    end)
    local postBtn = OM.Button(permCard, "Post list to guild", 140, 26, "ghost")
    postBtn:SetPoint("TOPLEFT", addBtn, "TOPRIGHT", 8, 0)
    postBtn:SetWidth(140) postBtn:SetHeight(26)
    postBtn:SetScript("OnClick", function() if ns.PostPermanent then ns.PostPermanent() end end)
    OM.Tip(postBtn, "Post list", "Posts the whole permanent list into guild chat in one line.")

    ---------------------------------------------------------------- chips
    local chipDefs = {
        { "board",   "Board" },
        { "hunters", "Hunter Board" },
        { "ledger",  "Ledger" },
        { "perm",    "Permanent KoS" },
    }
    ui.chips = {}
    local cx = 24
    for i = 1, #chipDefs do
        local key = chipDefs[i][1]
        local c = OM.Button(left, chipDefs[i][2], 122, 26, key == ui.tab and "chip-on" or "chip")
        c:SetPoint("TOPLEFT", left, "TOPLEFT", cx, -22)
        c:SetWidth(122) c:SetHeight(26)
        OM.Tip(c, chipDefs[i][2], key == "board" and "The bounty board and the death feed."
            or key == "hunters" and "The monthly prize pool standings."
            or key == "ledger" and "Who owes what to the bank. Click a player, then Start refund, Delete or Mark paid act on them."
            or "The standing kill orders, added by hand.")
        ui.chips[key] = c
        cx = cx + 130   -- 4 chips x 122 + 3 gaps of 8: rows ends flush with the cards (24..536)
    end

    -- the action row, bottom of the page. Every button SAYS what it did or why
    -- it refused - a silent click reads as a broken button.
    local needSel = function(what)
        local e = nil
        if ui.tab == "ledger" and ui.ledgerSel then e = Store().entries[ui.ledgerSel] end
        if not e then e = ui.selected end
        if e then return e end
        if ui.tab == "ledger" then
            Say("click a player in the ledger first, then " .. what)
        else
            Say("select an enemy on the board first, then " .. what)
        end
        return nil
    end
    local actions = {
        { "Put up 1g",    function()
              local e = needSel("put up the bounty")
              if not e then return end
              local ok, why = Fund(e)
              if not ok and why then Say(tostring(why)) end
          end,
          "Puts a live 1g bounty on the selected enemy at once. The gold is owed to the bank.", 72 },
        { "Announce",     function()
              local e = needSel("announce him")
              if not e then return end
              Announce(e)
          end,
          "Posts the bounty to guild chat: who he is, his level and layer, and the last known location.", 66 },
        { "Start refund", function()
              local e = needSel("start the refund")
              if not e then return end
              local ok, why
              if e.refundDue then ok, why = ConfirmRefund(e.guid, MyName())
              else ok, why = Refund(e.guid) end
              if not ok and why then Say(tostring(why)) end
          end,
          "First click decides the refund (the bank owes it back). Click again once you have handed the gold over in game to clear it.", 92 },
        { "Mark paid",    function()
              local e = needSel("mark the debt paid")
              if not e then return end
              local by = e.fundedBy or ""
              if by ~= "" then
                  local ok, why = PaidUp(by, MyName())
                  if not ok and why then Say(tostring(why)) end
              else
                  Say("no requester on this row - nobody owes anything.")
              end
          end,
          "Clears the requester's debt: only after the 1g was handed to the bank. GM or Valar.", 74 },
        { "Post owed",    function() PostOwed(OfficerChannel()) end,
          "Posts the debt list to the officers, so the people who owe see it.", 74 },
        { "Sync",         function()
              ui.feedOffset, ui.mineOnly = 0, false
              mineBtn:SetText("Mine")
              ui.refreshFeed()
              local sent, message = Board.AskForUpdates(true)
              if not sent and message == "Already requested" then return end
              syncNote:SetText(message)
              ui.syncToken = (ui.syncToken or 0) + 1
              local token, received, added = ui.syncToken, stats.deathRows or 0, stats.newDeaths or 0
              if sent then
                  C_Timer.After(12, function()
                      if ui.syncToken ~= token then return end
                      if (stats.newDeaths or 0) > added then syncNote:SetText("New reports received")
                      elseif (stats.deathRows or 0) > received then syncNote:SetText("No newer reports received")
                      else syncNote:SetText("No death reports received yet - /kos status") end
                  end)
                  pcall(SendDigest, true)
              end
          end,
          "Asks every guildmate for their board, so the lists agree.", 52 },
        { "Delete",       function()
              local e = needSel("delete him")
              if not e then return end
              local ok, why = Remove(e.guid, true)
              if not ok and why then Say(tostring(why)) end
          end,
          "Removes the selected name for everyone. Guild master or Valar only - a delete is final.", 62 },
    }
    -- the action row: two tidy rows, every button the same height, both rows
    -- starting at the same left margin and both ending flush with the cards.
    -- Row 1 carries four buttons, row 2 the remaining three stretched to the
    -- same span, so there is no ragged edge under the card edge.
    local ax, ay = 24, wide and 46 or 34
    for i = 1, #actions do
        local a = actions[i]
        local firstRow = i <= 4
        local w = firstRow and 122 or ((512 - 16) / 3)
        local pitch = firstRow and 130 or (w + 8)
        local btn = OM.Button(right, a[1], w, 30, i == 1 and "primary" or "ghost")
        btn:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", ax, ay)
        -- this client sometimes drops SetSize: the width is pinned explicitly
        btn:SetWidth(w) btn:SetHeight(30)
        btn:SetScript("OnClick", a[2])
        OM.Tip(btn, a[1], a[3])
        ui.actionBtns = ui.actionBtns or {}
        ui.actionBtns[i] = btn
        if i == 4 then ax, ay = 24, wide and 12 or 68 else ax = ax + pitch end
    end
    -- footer strip: hairline, then totals and owed lines both
    -- left-aligned at the same margin so they read as one tidy summary
    local footLine = left:CreateTexture(nil, "ARTWORK", nil, 1)
    footLine:SetColorTexture(ink[1], ink[2], ink[3], 0.35)
    footLine:SetHeight(1)
    footLine:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 24, 33)
    footLine:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -24, 33)
    local owed = OM.Label(left, 10, "", sub[1], sub[2], sub[3], "LEFT")
    owed:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 24, 3)
    ui.owedLine = owed
    local totals = OM.Label(left, 10, "", ink[1], ink[2], ink[3], "LEFT", nil, true)
    totals:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 24, 19)
    ui.totals = totals

    -- view switching
    local function ShowView(which)
        for k2, v in pairs(views) do
            local on = (k2 == which)
            if (wide or which == "board") and (k2 == "feed" or k2 == "detail") then on = true end
            if on then v:Show() else v:Hide() end
        end
    end
    ui.ShowView = ShowView

    ---------------------------------------------------------------- refreshers
    ui.refreshBoard = function()
        local list, boardCount
        if ui.tab == "perm" then
            -- KosList already sorts internally: calling SortedEntries here
            -- too was a second full copy + sort per refresh on this tab
            list = ns.KosList()
            local n = 0
            for _ in pairs(Store().entries) do n = n + 1 end
            boardCount = n
        else
            list = SortedEntries()
            boardCount = #list
        end
        if not ui.selected or not ui.selected.guid or not Entry(ui.selected.guid) then
            ui.selected = list[1]
        end
        if ui.offset > math.max(0, #list - ROWS) then ui.offset = math.max(0, #list - ROWS) end
        for i = 1, ROWS do
            local row = ui.rows[i]
            local e = list[ui.offset + i]
            if e then
                row.entry = e
                row:Show()
                local rr, gg, bb = 1, 1, 1
                if ClassRGB then rr, gg, bb = ClassRGB(e.class) end
                row.name:SetText(e.name)
                row.name:SetTextColor(math.min(rr or 1, 0.72), math.min(gg or 1, 0.72), math.min(bb or 1, 0.72))
                row.reward:SetText((tonumber(e.funded) or 0) > 0 and Money(e.funded)
                    or (e.kos and "KILL" or "-"))
                if (tonumber(e.funded) or 0) > 0 then
                    row.reward:SetTextColor(ink[1], ink[2], ink[3])
                else
                    row.reward:SetTextColor(sub[1], sub[2], sub[3])
                end
                row.kills:SetText(tostring(tonumber(e.kills) or 0))
                row.kills:SetTextColor(sub[1], sub[2], sub[3])
                local tag = ns.KillerTag and ns.KillerTag(e) or nil
                -- the row has ~110px of state space: drop the word "layer"
                -- from the tag here; the detail card keeps the full wording
                if tag then tag = tag:gsub("layer ", "") end
                row.state:SetText((e.kos and "KOS " or "") .. StateText(e)
                    .. (tag and (" " .. tag) or ""))
                local st = StateOf(e)
                if st == "live" then
                    row.state:SetTextColor(ink[1], ink[2], ink[3])
                elseif st == "paid" or st == "refunded" then
                    row.state:SetTextColor(0.48, 0.50, 0.53)
                else
                    row.state:SetTextColor(0.40, 0.42, 0.45)
                end
                if ui.selected == e then
                    row.name:SetTextColor(ink[1], ink[2], ink[3])
                end
            else
                row.entry = nil
                row:Hide()
            end
        end
        ui.pageLabel:SetText((ui.offset + 1) .. "-" .. math.min(ui.offset + ROWS, #list)
            .. " of " .. #list)
        local e = ui.tab == "ledger" and Store().entries[ui.ledgerSel] or ui.selected
        if e then
            ui.spot:SetText("LAST KNOWN LOCATION: " .. (ns.SpotPlace and ns.SpotPlace(e) or "unavailable"))
            ui.killerLine:SetText(ns.KillerLine(e) or "")
            local lines = {}
            if e.kos then
                lines[#lines + 1] = "permanent kill order - no bounty, no gold"
            else
                lines[#lines + 1] = "bounty " .. Money(tonumber(e.funded) or 0) .. " of "
                    .. Money(tonumber(e.want) or 0)
                if (tonumber(e.funded) or 0) > 0 then
                    lines[#lines + 1] = "LIVE - kill him and the 70% joins the monthly pool"
                end
            end
            if ns.KnownSpot then
                local sp = ns.KnownSpot(e)
                -- KnownSpot already carries its own "last known location:"
                -- lead-in - adding another doubled the line in the detail card
                if sp then lines[#lines + 1] = sp end
            end
            ui.detail:SetText(table.concat(lines, "\n"))
        else
            ui.killerLine:SetText("")
            ui.detail:SetText("select an enemy on the board")
        end
        local funded, want, live = 0, 0, 0
        for _, e2 in pairs(Store().entries) do
            if not e2.paid and not e2.refunded then
                funded = funded + (tonumber(e2.funded) or 0)
                want = want + (tonumber(e2.want) or 0)
                if StateOf(e2) == "live" or StateOf(e2) == "claimed" then live = live + 1 end
            end
        end
        -- one ledger build per refresh: OwedLine and the owed sum below
        -- share it instead of scanning the entries table twice
        local debtsNow = Debts and Debts() or {}
        if OwedLine then
            local owedText = OwedLine(1, debtsNow) or ""
            owedText = owedText:gsub("^%[KoS%] ", ""):gsub(" %- /kos owed$", "")
            if #owedText > 0 then owedText = owedText:sub(1, 1):upper() .. owedText:sub(2) end
            if #owedText > 88 then owedText = owedText:sub(1, 85) .. "..." end
            ui.owedLine:SetText(owedText)
        end
        local d = debtsNow
        local owedSum, settled = 0, 0
        for i = 1, #d do
            if d[i].kind == "monthly" or d[i].kind == "refund" then
                owedSum = owedSum + d[i].amount
            end
        end
        totals:SetText(boardCount .. " names - " .. Money(funded) .. " funded - pool "
            .. Money(funded - math.floor(funded * 0.30 + 0.5)) .. " - owed " .. Money(owedSum))
        if ui.actionBtns and ui.actionBtns[3] then
            local ae = nil
            if ui.tab == "ledger" and ui.ledgerSel then ae = Store().entries[ui.ledgerSel] end
            if not ae then ae = ui.selected end
            ui.actionBtns[3]:SetText(ae and ae.refundDue and "Handed back" or "Start refund")
        end
    end

    ui.refreshLedger = function()
        local rows = LedgerRows()
        if ui.ledgerOffset > math.max(0, #rows - 14) then
            ui.ledgerOffset = math.max(0, #rows - 14)
        end
        if ui.ledgerSel then
            local alive = false
            for i = 1, #rows do
                if rows[i].guid == ui.ledgerSel then alive = true break end
            end
            if not alive then ui.ledgerSel = nil end
        end
        local open, closed = 0, 0
        for i = 1, #rows do
            if rows[i].status == "owes bank" or rows[i].status == "refund due" then
                open = open + rows[i].amount
            else
                closed = closed + rows[i].amount
            end
        end
        ui.ledgerTotal:SetText("outstanding  " .. Money(open) .. "   -   settled  " .. Money(closed))
        if ui.ledgerEmpty then
            if #rows == 0 then ui.ledgerEmpty:Show() else ui.ledgerEmpty:Hide() end
        end
        if ui.actionBtns and ui.actionBtns[3] then
            local ae = nil
            if ui.ledgerSel then ae = Store().entries[ui.ledgerSel] end
            if not ae then ae = ui.selected end
            ui.actionBtns[3]:SetText(ae and ae.refundDue and "Handed back" or "Start refund")
        end
        for i = 1, 14 do
            local row = ui.ledgerRows[i]
            local r = rows[ui.ledgerOffset + i]
            if r then
                row:Show()
                row.who:SetText(ns.ShortName(r.who))
                row.gold:SetText(Money(r.amount))
                row.guid = r.guid
                if row.hl then
                    if ui.ledgerSel == r.guid then row.hl:Show() else row.hl:Hide() end
                end
                row.target:SetText(r.target)
                row.when:SetText(Ago(r.when))
                row.status:SetText(r.status .. (r.by ~= "" and (" (" .. r.by .. ")") or ""))
                -- ink on the paper card: these labels are born white and would
                -- be invisible on the white card without this
                row.who:SetTextColor(ink[1], ink[2], ink[3])
                row.gold:SetTextColor(ink[1], ink[2], ink[3])
                row.target:SetTextColor(sub[1], sub[2], sub[3])
                row.when:SetTextColor(sub[1], sub[2], sub[3])
                row.status:SetTextColor(sub[1], sub[2], sub[3])
            else
                row:Hide()
            end
        end
    end

    ui.refreshHunters = function()
        -- ONE winner each month: the hunter with the most kills takes the
        -- whole pool. Standings come from BoardRanks - the same ranking the
        -- month-end award uses (most kills, earliest to reach the score,
        -- then name) - aggregated per hunter, not one row per claim.
        local board = Store().board
        local ranks = {}
        if type(Board) == "table" and type(Board.BoardRanks) == "function" then
            local ok, res = pcall(Board.BoardRanks, board.month)
            if ok and type(res) == "table" then ranks = res end
        end
        local pool = 0
        if type(Board) == "table" and type(Board.FundForMonth) == "function" then
            local ok2, v2 = pcall(Board.FundForMonth, board.month)
            if ok2 then pool = math.floor(tonumber(v2) or 0) end
        end
        ui.hunterTitle:SetText("Monthly prize pool - " .. (board.month or "")
            .. (pool > 0 and (" - " .. Money(pool)) or ""))
        if #ranks == 0 then
            -- nothing killed yet: show the pool building up from live bounties
            local livePool = 0
            for _, e in pairs(Store().entries) do
                if (tonumber(e.funded) or 0) > 0 and not e.paid and not e.refunded then
                    livePool = livePool + PayoutOf(tonumber(e.funded) or 0)
                end
            end
            if ui.hunterEmpty then
                ui.hunterEmpty:SetText(livePool > 0
                    and ("the pool waits for the first kill - " .. Money(livePool) .. " waiting")
                    or "the pool waits for the first kill")
                ui.hunterEmpty:Show()
                ui.hunterEmptySub:Show()
            end
            for i = 1, 10 do
                local row = ui.hunterRows[i]
                row.rank:SetText("") row.who:SetText("") row.count:SetText("") row.credit:SetText("")
                row:Hide()
            end
            return
        end
        if ui.hunterEmpty then
            ui.hunterEmpty:Hide()
            ui.hunterEmptySub:Hide()
        end
        for i = 1, 10 do
            local row = ui.hunterRows[i]
            local r = ranks[i]
            if r then
                row:Show()
                local winner = (i == 1)
                row.rank:SetText(winner and "1st" or tostring(i))
                row.who:SetText(ns.ShortName(r.who))
                row.count:SetText(r.count .. (r.count == 1 and " kill" or " kills") .. (winner and " - winner" or ""))
                row.credit:SetText(Money(PayoutOf(r.amount or 0)))
                row.who:SetTextColor(ink[1], ink[2], ink[3])
                row.credit:SetTextColor(ink[1], ink[2], ink[3])
                row.rank:SetTextColor(winner and ink[1] or sub[1], winner and ink[2] or sub[2], winner and ink[3] or sub[3])
                row.count:SetTextColor(winner and ink[1] or sub[1], winner and ink[2] or sub[2], winner and ink[3] or sub[3])
            else
                row.rank:SetText("") row.who:SetText("") row.count:SetText("") row.credit:SetText("")
            end
        end
    end

    ui.refreshPerm = function()
        local list = ns.KosList()
        ui.kosOrder = ui.kosOrder or {}
        local seen, ordered = {}, {}
        for i = 1, #ui.kosOrder do
            for j = 1, #list do
                if list[j].guid == ui.kosOrder[i] and not seen[list[j].guid] then
                    ordered[#ordered + 1] = list[j]
                    seen[list[j].guid] = true
                end
            end
        end
        for j = 1, #list do
            if not seen[list[j].guid] then
                ordered[#ordered + 1] = list[j]
                ui.kosOrder[#ui.kosOrder + 1] = list[j].guid
            end
        end
        for i = 1, 10 do
            local row = ui.kosRows[i]
            local e = ordered[i]
            if e then
                row:Show()
                local rr, gg, bb = 1, 1, 1
                if ClassRGB then rr, gg, bb = ClassRGB(e.class) end
                row.name:SetText(e.name)
                row.name:SetTextColor(math.min(rr or 1, 0.72), math.min(gg or 1, 0.72), math.min(bb or 1, 0.72))
            else
                row:Hide()
            end
        end
        ui.totals:SetText(#list .. " permanent names")
    end

    ui.refreshFeed = function()
        local list = SortedDeaths(ui.mineOnly)
        local maxOff = math.floor(math.max(0, #list - 1) / DEATH_ROWS) * DEATH_ROWS
        ui.feedOffset = math.min(ui.feedOffset, maxOff)
        if ui.feedOffset < maxOff then older:Enable() else older:Disable() end
        if ui.feedOffset > 0 then newer:Enable() else newer:Disable() end
        local range = #list > 0 and ("%d-%d of %d"):format(ui.feedOffset + 1,
            math.min(ui.feedOffset + DEATH_ROWS, #list), #list) or "none in 7 days"
        ui.feedTitle:SetText((ui.mineOnly and "My deaths" or "Guild deaths") .. "   /   " .. range)
        local recovery = false
        for i = 1, DEATH_ROWS do
            local row = ui.deaths[i]
            local d = list[ui.feedOffset + i]
            if d then
                row.death = d
                if d.fromBoard then recovery = true end
                row:Show()
                row.killer:SetText(d.kname ~= "" and d.kname or "Unknown")
                local rr, gg, bb = ClassRGB(d.kclass)
                row.killer:SetTextColor(math.min(rr, 0.72), math.min(gg, 0.72), math.min(bb, 0.72))
                local mine = SameName(d.vname, MyName())
                row.victim:SetText(mine and "you" or (d.vname ~= "" and ns.ShortName(d.vname) or "?"))
                if mine then
                    row.victim:SetTextColor(ink[1], ink[2], ink[3])
                else
                    row.victim:SetTextColor(sub[1], sub[2], sub[3])
                end
                row.when:SetText(Ago(d.at) .. (d.fromBoard and "*" or ""))
                row.when:SetTextColor(sub[1], sub[2], sub[3])
                local e = Entry(d.kguid)
                if not e then
                    row.bounty:SetText("no bounty")
                    row.bounty:SetTextColor(0.48, 0.50, 0.53)
                elseif (tonumber(e.funded) or 0) > 0 then
                    row.bounty:SetText(Money(e.funded))
                    row.bounty:SetTextColor(ink[1], ink[2], ink[3])
                else
                    row.bounty:SetText(StateText(e))
                    row.bounty:SetTextColor(0.48, 0.50, 0.53)
                end
            else
                row.death = nil
                row:Hide()
            end
        end
        recoveryNote:SetText(recovery and "* From board" or "")
    end

    -- THE refresh hook the engine calls through RefreshIfShown
    refresh = function()
        if not ui.frame or not ui.frame:IsShown() then return end
        if wide then
            if ui.tab == "ledger" then ui.refreshLedger() end
            ui.refreshBoard()
            ui.refreshFeed()
            if ui.tab == "hunters" then ui.refreshHunters()
            elseif ui.tab == "perm" then ui.refreshPerm() end
        elseif ui.tab == "ledger" then
            ui.refreshLedger()
            ui.refreshFeed()
        elseif ui.tab == "hunters" then
            ui.refreshHunters()
        elseif ui.tab == "perm" then
            ui.refreshPerm()
        else
            ui.refreshBoard()
            ui.refreshFeed()
        end
    end

    -- chip clicks drive the views
    for key2, c in pairs(ui.chips) do
        c:SetScript("OnClick", function()
            ui.tab = key2
            for k3, cc in pairs(ui.chips) do
                cc:SetStyle(k3 == key2 and "chip-on" or "chip")
            end
            ShowView(key2 == "board" and "board" or key2)
            refresh()
        end)
    end
    ShowView("board")
    pf:SetScript("OnShow", function()
        local okr2, errr2 = pcall(refresh)
        if not okr2 then
            OM.Say("|cffff3333kos page refresh error: " .. tostring(errr2) .. "|r")
            ui.totals:SetText("refresh error: " .. tostring(errr2))
        end
    end)
    -- a refresh failure must not kill the whole built page: the error goes on
    -- the page summary line, where a screenshot can see it
    local okr, errr = pcall(refresh)
    if not okr then
        OM.Say("|cffff3333kos page refresh error: " .. tostring(errr) .. "|r")
    ui.totals:SetText("refresh error: " .. tostring(errr))
    end
end)
