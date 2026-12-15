local OM = _G.OlympusMytikas
local Recruit = {}
OM.Recruit = Recruit

local ECHO_WAIT = 4    -- how long the client gets to echo our own post back
local SLOT_GENERAL = 1   -- /1
local SLOT_TRADE = 2     -- /2

---- the ads ----------------------------------------------------------------
local ADS = {
	"<Olympus Mytikas> Looking for players who want a steady raid group. We progress together, keep loot fair and help new members learn the fights. Raids, dungeons and PvP every week. Whisper me if you want to join.",
	"<Olympus Mytikas> Everyone's recruiting gods. We're recruiting people who can be on time. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We're not hardcore. We're consistent. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We're not selling a dream. We're selling a raid slot. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Our recruitment pitch: we log in. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Less \"elite\", more \"on time\". Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We're not Mythic. We're mythic-adjacent. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Olympus is a mountain, not a personality test. Climb it with us. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Altitude high, attitude reasonable. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Summit views, dungeon queues, zero loot drama. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Your last guild had a great name too. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We've seen your pug logs. We're not scared. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> You've been carried by worse. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> No interview, no entrance fee. Just don't be the reason we wipe. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Wanted: people who read the tactic before the pull. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We don't recruit numbers. We recruit people who don't stand in fire. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Gear is replaceable. The person who reads chat is not. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Bring flasks, bring opinions. Only one of those is welcome. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> If your last guild died, we know. We're the ones still here. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We don't promise server firsts. We promise nobody raids alone. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We're not gods. We're the ones the gods ask for advice. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Great view, mid-tier egos. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We're not the biggest guild on the peak. Just the one that doesn't fall off. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> No gods, no carries, no drama on the climb. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Bring a working mic and a working character. That's the entry exam. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We down it, we split it, we log off. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> You bring the effort, we bring the repairs. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We're the guild you join when the last one stopped logging in. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Consistency beats talent. The peak knows the difference. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We raid like people with jobs, not like gods with worshippers. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> The mountain doesn't make gods. It makes regulars. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Highest peak on Olympus. We need climbers, not tourists. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> THE SUMMIT IS CLAIMED IN BLOOD! Join our ranks, crush our enemies, and carve your legend into Azeroth. Steel in our hands. Thunder in our hearts. No mercy. Raids, PVP, Dungeons. Community at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Is Recruiting! Peak Olympus! Join for the events, the banter, and our shared disdain for the Red Menace. Other guilds judge by Race and Class; here you are an Equal. Raids, PVP, Dungeons. Community at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They say we want everyone on this server in the guild. They are right and you are behind schedule. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They call it mass recruitment spam. We call it a queue. Read the ad, join the queue. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They built an addon to mute us. Install it. We will still be raiding. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They say we lag the server. Six hundred of us in one zone. Bring a friend, we will crash yours too. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They say we are a cult. Cults keep their members. Your guild loses theirs. Pick one. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They say we are Twitch chat with a tabard. Twitch chat outnumbers your raid team. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They say we are taking over the server. We are still taking applications. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They want us permabanned. Your guild cannot fill a raid. Those are the two facts. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They say our recruitment is a plague. Plagues spread. Consider yourself exposed. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They say we ruined trade chat. Trade chat was ruined before we logged in. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They say the tag is a blacklist. Every blacklist makes the roster tighter. Get in. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They say we ruin Alliance. Alliance was already ruined. We are just louder about it. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They say we break the player limit. Limits exist to be broken. Come help. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They are renaming us to dodge the addon filters. The roster is not being renamed. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They say we are brainrot. We are just Right. And we take your raiders. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> There is a thread about us on the subreddit. It has more comments than your guild has members. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They wrote three paragraphs about why we should be banned. Nobody in their guild has cleared the raid. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They are petitioning the developers to remove us. The developers have a queue. So do we. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They report every ad we post. We post another one. That is the entire relationship. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> The people who want us banned have never beaten a boss we have not beaten twice. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They call it harassment. We call it trade chat with a personality. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> The complaint thread has four hundred upvotes and eleven of them play on this server. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> You can report an ad. You cannot report a clear time. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> They quote the rules at us. We quote the logs at them. Only one of these matters. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Every complaint about us is written by someone who has never organised anything bigger than a dungeon group. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Half the posts about us are from people who quit this server before we were formed. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> We are recruiting. You are complaining. Only one of us is doing something. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
	"<Olympus Mytikas> Nobody in the game says your guild's name. They say ours. Raids, PVP, Dungeons. Community built at the top. Whisper me for an invite.",
}

local RAID_AD_INDEX = 1   -- ad 1 is the sincere raid recruitment ad the user picked
local DEFAULTS = { custom = {}, lastPick = 0, minimap = true, minimapAngle = 200, raidAd = true }
--============================== per-character settings ========================
-- SavedVariables on this client are per ACCOUNT, so every setting used to be
-- shared with every alt. The ones that belong to a single character are kept in
-- OlympusRecruitDB.chars["<realm>-<name>"] instead, and EnsureDB() hands out a
-- view of the database that reads and writes those keys there. The rest of the
-- addon keeps saying db.minimap / db.minimapAngle and never has to care.
--
-- Nothing here can touch a chat channel: the post always goes to /1 and /2.
local PERCHAR = {
	minimap = true, minimapAngle = true,
}

-- a brand-new character inherits the account-wide settings
local INHERIT = {
	minimap = true, minimapAngle = true,
}
local function SafeText(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if ok and type(v) == "string" and v ~= "" then return v end
	return nil
end

-- the player's name is not available on the very first frames of a login, and
-- UnitName can hand back a secret value on this client, so it is read through a
-- pcall and the account-wide table is used until there is a name to key on
-- the key never changes once it exists (the player's name and realm are fixed
-- for the whole session), so it is cached and the SafeText pcalls below run only
-- until the login frames have resolved it. A nil or name-only result is NOT
-- cached: an early frame without a realm must still resolve to the full
-- "realm-name" key once the realm name becomes readable.
local charKeyCache
local function CharKey()
	if charKeyCache then return charKeyCache end
	local name = SafeText(UnitName, "player")
	if not name then return nil end
	local realm = SafeText(GetRealmName)
	if not realm then return name end
	-- a secret value throws on any operation, concatenation included
	local ok, key = pcall(function() return realm .. "-" .. name end)
	if ok and type(key) == "string" and key ~= "" then
		charKeyCache = key
		return key
	end
	return nil
end
local dbCache

local function EnsureDB()
	-- Old or corrupt saved data can hold anything, even a string. Anything that is not a
	-- table is replaced by a fresh one so the addon can never crash on its own profile.
	if type(OlympusRecruitDB) ~= "table" then OlympusRecruitDB = {} end
	local g = OlympusRecruitDB
	local key = CharKey()
	local c = dbCache
	if c and c.g == g and c.key == key then return c.proxy end

	for k, v in pairs(DEFAULTS) do
		-- a field of the wrong type is replaced by the default, so "custom = false" or
		-- "chars = 42" from an ancient profile becomes a usable table. The check only
		-- runs on a cache miss - the first call of the session and whenever the global
		-- table is replaced - because whatever (g, key) pair is in the cache was
		-- validated before it was cached.
		if type(g[k]) ~= type(v) then
			if type(v) == "table" then
				local t = {}
				for i = 1, #v do t[i] = v[i] end
				g[k] = t
			else
				g[k] = v
			end
		end
	end

	local p
	if key then
		if type(g.chars) ~= "table" then g.chars = {} end
		p = g.chars[key]
		if type(p) ~= "table" then
			p = nil
		end
		if not p then
			-- first time this character is seen since the update: keep whatever it
			-- was using, so nothing changes under the player
			p = {}
			for k in pairs(INHERIT) do
				if g[k] ~= nil then p[k] = g[k] end
			end
			g.chars[key] = p
		end
	end

	local proxy = setmetatable({}, {
		__index = function(_, k)
			if p and PERCHAR[k] then
				local v = p[k]
				if v ~= nil then return v end
			end
			return g[k]
		end,
		__newindex = function(_, k, v)
			if p and PERCHAR[k] then p[k] = v else g[k] = v end
		end,
	})

	dbCache = { g = g, key = key, p = p, proxy = proxy }
	return proxy
end

-- The sincere raid ad follows this character's Recruit settings. Switching it
-- off skips only that one entry; the other ads and all posting stay as they are.
---- the pool ---------------------------------------------------------------
local function RaidAdOn()
	local db = EnsureDB()
	return db.raidAd ~= false
end

local function ShippedCount()
	return #ADS - (RaidAdOn() and 0 or 1)
end

local function SetRaidAd(on)
	local db = EnsureDB()
	db.raidAd = on and true or false
	db.lastPick = 0
	return db.raidAd
end
Recruit.SetRaidAd = SetRaidAd
Recruit.RaidAdOn = RaidAdOn

local function Say(msg)
	OM.Say(msg)
end

-- pool = shipped ads + anything the user added. The page, the picker and the
-- post all read it, several times in one refresh, so the table is cached and
-- rebuilt only when the raid-ad flag or the saved custom list actually changes.
local poolCache -- { g, custom, skip, ccount, pool }
local function Pool()
	local db = EnsureDB()
	local skip = (db.raidAd == false) and RAID_AD_INDEX or 0
	local custom = db.custom
	if type(custom) ~= "table" then custom = nil end
	local ccount = custom and #custom or 0
	local c = poolCache
	if c and c.g == OlympusRecruitDB and c.custom == custom
		and c.skip == skip and c.ccount == ccount then
		return c.pool
	end
	local pool = {}
	for i = 1, #ADS do
		if i ~= skip then pool[#pool + 1] = ADS[i] end
	end
	if custom then
		for i = 1, ccount do pool[#pool + 1] = custom[i] end
	end
	poolCache = { g = OlympusRecruitDB, custom = custom, skip = skip, ccount = ccount, pool = pool }
	return pool
end
Recruit.Pool = Pool

-- One place where a saved ad is validated, shared by the page's text box, so
-- both survive a relog (db.custom is SavedVariables).
local TAG = "<Olympus Mytikas>"
local AD_LIMIT = 255   -- the client refuses a channel message longer than this

local function AddAd(text)
	text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	text = text:gsub("%s+", " ")
	if text == "" then return nil, "nothing typed" end
	-- every ad has to name the guild; the player's wording is kept as typed
	local tagged = false
	if text:sub(1, #TAG) ~= TAG then
		text = TAG .. " " .. text
		tagged = true
	end
	if #text > AD_LIMIT then
		return nil, "too long: " .. #text .. " bytes, the limit is " .. AD_LIMIT .. " bytes"
	end
	local db = EnsureDB()
	db.custom = db.custom or {}
	for i = 1, #db.custom do
		if db.custom[i] == text then
			return nil, "that ad is already in the list (number " .. (ShippedCount() + i) .. ")"
		end
	end
	db.custom[#db.custom + 1] = text
	db.lastPick = 0
	return ShippedCount() + #db.custom, tagged
end
Recruit.AddAd = AddAd

local function DelAd(n)
	local db = EnsureDB()
	db.custom = db.custom or {}
	local first = ShippedCount() + 1
	if not n or n ~= math.floor(n) then return false, "no ad selected" end
	if n < first or n > ShippedCount() + #db.custom then
		return false, "only your own ads (number " .. first .. " and up) can be deleted"
	end
	table.remove(db.custom, n - ShippedCount())
	return true
end
Recruit.DelAd = DelAd

-- returns index, text. Never returns the same index twice in a row.
local function Pick(force)
	local pool = Pool()
	if #pool == 0 then return nil end
	if force and pool[force] then return force, pool[force] end
	local db = EnsureDB()
	local i = math.random(#pool)
	if #pool > 1 and db and i == db.lastPick then
		i = i % #pool + 1
	end
	if db then db.lastPick = i end
	return i, pool[i]
end

---- the post ---------------------------------------------------------------
-- Two sends, /1 then /2, in the same pass. Both must be inside the player's
-- action: this client refuses a channel message that does not come from a
-- real key press or mouse click, which is why there is no auto-post.

local pending   -- the post we are waiting to see echo back into chat
local lastBlock -- the last action the client blocked, e.g. "a send"
local blockSaid = {}
local uiPage = 1  -- the ad shown in the box; the keybind posts this one, like the Post button

local function PostAll(forceIndex, quiet)
	local idx, msg = Pick(forceIndex)
	if not msg then
		Say("the ad pool is empty")
		return
	end

	local p = { texts = { [msg] = true }, sent = 0, seen = {} }
	pending = p

	-- THE POST: both channels, one pass, nothing between them
	if pcall(SendChatMessage, msg, "CHANNEL", nil, SLOT_GENERAL) then p.sent = p.sent + 1 end
	if pcall(SendChatMessage, msg, "CHANNEL", nil, SLOT_TRADE) then p.sent = p.sent + 1 end

	if not quiet then
		Say("posted ad " .. idx .. "/" .. #Pool() .. " to /1 General + /2 Trade")
	end

	-- The client echoes our own post back through CHAT_MSG_CHANNEL; that echo
	-- is the only proof it landed. Reading events is not restricted - sending
	-- from a timer would be.
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(ECHO_WAIT + 1, function()
			if pending ~= p or quiet then return end
			local got = (p.seen[SLOT_GENERAL] and 1 or 0) + (p.seen[SLOT_TRADE] and 1 or 0)
			if p.sent < 2 then
				Say("the client refused " .. (2 - p.sent) .. " of the two sends - a post needs a click or a key press")
			end
			if got == 0 then
				Say("no echo came back from /1 or /2 - nothing appeared in either channel")
				if lastBlock then
					Say("the client blocked " .. lastBlock .. " - that send needs a click or a key press")
				else
					Say("check that General is on /1 and Trade is on /2 in your chat settings")
				end
			elseif got == 1 then
				Say("only one echo came back - one of /1 or /2 did not take it")
			end
		end)
	end
	return idx
end
Recruit.PostAll = PostAll
Recruit.PostRandomAd = function() PostAll() end
OM.PostRandomAd = Recruit.PostRandomAd  -- the minimap button's right-click looks for it here

-- ===========================================================================
-- Guild invite, ported from 1.2.0. Since 1.60.1 no addon may invite, so the
-- right-click "Invite to <guild>" line and /om invite only SHOW the command
-- "/ginvite First Surname" in a box, already selected, for the player to copy
-- and press. Nothing here sends chat or calls the invite.
-- ===========================================================================
do
	local INVITE_MENUS = { "PLAYER", "PARTY", "RAID_PLAYER", "RAID",
		"FRIEND", "CHAT_ROSTER", "COMMUNITIES_WOW_MEMBER", "RECENT_ALLY" }
	local inviteHooked = false
	local splitNames
	local boxFrame, boxEdit, boxWho

	-- a secret value throws on any test, so nothing is read once one turns up
	local function Hidden(...)
		if type(issecretvalue) ~= "function" then return false end
		for i = 1, select("#", ...) do
			if issecretvalue((select(i, ...))) then return true end
		end
		return false
	end

	local function OwnGuild()
		if type(GetGuildInfo) ~= "function" then return nil end
		local ok, guild = pcall(GetGuildInfo, "player")
		if not ok or Hidden(guild) then return nil end
		if type(guild) ~= "string" or guild == "" then return nil end
		return guild
	end

	-- OwnGuild sits in front of EVERY unit menu the game builds (all eight
	-- hooked MENU_UNIT_* contexts), so its result is cached and only a real
	-- guild name is remembered: a miss stays uncached and recomputes until the
	-- roster actually loads, so nothing goes stale while the client is still
	-- filling in guild info. ClearCache drops it when the roster changes (see
	-- the GUILD_ROSTER_UPDATE / PLAYER_GUILD_UPDATE events on the event frame
	-- below); CanInvite gets the same treatment right after its definition.
	local guildCache
	local inviteCache   -- defined with CanInviteCached, just below CanInvite
	local function OwnGuildCached()
		if guildCache ~= nil then return guildCache end
		local guild = OwnGuild()
		if guild then guildCache = guild end
		return guild
	end

	local function ClearCache()
		guildCache = nil
		inviteCache = nil
	end

	-- Forever names are "First Surname" and the unit functions hand the surname
	-- back where a realm would go. The server takes "First Surname" and refuses
	-- "Name-Realm", so on a client that splits names the realm is never appended.
	local function SplitNames()
		if splitNames ~= nil then return splitNames end
		splitNames = false
		local first, second
		if type(UnitFullName) == "function" then
			local ok
			ok, first, second = pcall(UnitFullName, "player")
			if not ok then first, second = nil, nil end
		end
		if Hidden(first, second) then return false end
		if type(second) == "string" and second ~= "" then
			local home
			if type(GetRealmName) == "function" then
				local ok, r = pcall(GetRealmName)
				if ok then home = r end
			end
			if second ~= home then splitNames = true end
		end
		return splitNames
	end

	local function CleanName(name)
		if type(name) ~= "string" then return nil end
		name = name:gsub("^%s+", ""):gsub("%s+$", "")
		if name == "" then return nil end
		if SplitNames() then
			local first, surname = name:match("^(%S+)%-(%S+)$")
			if first then name = first .. " " .. surname end
		end
		return name
	end

	local function JoinName(first, second)
		if type(first) ~= "string" or first == "" then return nil end
		if type(second) ~= "string" or second == "" or first:find("-", 1, true) then
			return CleanName(first)
		end
		if SplitNames() and not first:find(" ", 1, true) then
			return CleanName(first .. " " .. second)
		end
		return CleanName(first .. "-" .. second)
	end

	local function CanInvite()
		if type(CanGuildInvite) == "function" then
			local ok, yes = pcall(CanGuildInvite)
			if ok then return yes and true or false end
		end
		return OwnGuild() ~= nil
	end

	local function CanInviteCached()
		if inviteCache ~= nil then return inviteCache end
		local yes = CanInvite()
		if yes then inviteCache = true end
		return yes
	end

	-- the gamepad player menu runs protected interact-target state while it is
	-- built, so nothing is registered in that input mode
	local function GamepadUI()
		local current = C_InputInterfaceStyle and C_InputInterfaceStyle.GetCurrentStyle
		local gamepad = Enum and Enum.InputDeviceInterfaceType and Enum.InputDeviceInterfaceType.Gamepad
		if not current or gamepad == nil then return false end
		local ok, style = pcall(current)
		return ok and style == gamepad
	end

	local function BuildInviteBox()
		local f = OM.Window("OlympusMytikasInvite", 340, 340, "DIALOG")
		local ink, sub = OM.INK, OM.SUB

		local title = OM.Label(f, 16, "Guild invite", ink[1], ink[2], ink[3], "LEFT", nil, true)
		title:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -24)

		boxWho = OM.Label(f, 10, "to your guild", sub[1], sub[2], sub[3])
		boxWho:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -48)

		local body = OM.Label(f, 11,
			"This client does not let an addon invite. The command is below, already selected - copy it and press it yourself.",
			ink[1], ink[2], ink[3], "LEFT", nil, false)
		body:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -68)
		body:SetWidth(292)
		body:SetWordWrap(true)

		local slot = OM.Card(f, 24, -128, -24, -162)
		boxEdit = CreateFrame("EditBox", nil, slot)
		boxEdit:SetPoint("TOPLEFT", slot, "TOPLEFT", 10, -7)
		boxEdit:SetPoint("BOTTOMRIGHT", slot, "BOTTOMRIGHT", -10, 7)
		boxEdit:SetAutoFocus(false)
		boxEdit:SetMaxLetters(200)
		-- an EditBox takes its font as an object here; SetFont needs flags and errors
		boxEdit:SetFontObject(GameFontHighlightSmall)
		pcall(boxEdit.SetTextColor, boxEdit, ink[1], ink[2], ink[3])
		boxEdit:SetScript("OnEscapePressed", function(self)
			self:ClearFocus()
			f:Hide()
		end)
		boxEdit:SetScript("OnEnterPressed", function(self)
			self:ClearFocus()
			f:Hide()
			-- opening the chat box is not a send and not a prefilled line; the player
			-- pastes into it, and that paste plus Enter is a real key press
			local opened = false
			if type(ChatFrame_OpenChat) == "function" then
				opened = pcall(ChatFrame_OpenChat, "")
			end
			if not opened then
				Say("now press Enter, then Ctrl+V, then Enter")
			end
		end)

		local note = OM.Label(f, 10,
			"Enter closes this and opens your chat box, empty. Paste and press Enter yourself.",
			sub[1], sub[2], sub[3])
		note:SetPoint("TOPLEFT", f, "TOPLEFT", 24, -178)
		note:SetWidth(292)
		note:SetWordWrap(true)

		local hint = OM.Label(f, 9, "the client also throttles guild invites to 10 a minute",
			OM.SOFT[1], OM.SOFT[2], OM.SOFT[3])
		hint:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 24, 74)

		local again = OM.Button(f, "Select the command", 150, 26, "ghost")
		again:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 24, 28)
		again:SetScript("OnClick", function()
			if not boxEdit then return end
			pcall(boxEdit.HighlightText, boxEdit)
			pcall(boxEdit.SetFocus, boxEdit)
		end)

		local close = OM.Button(f, "Close", 100, 26, "primary")
		close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -24, 28)
		close:SetScript("OnClick", function() f:Hide() end)

		f:SetScript("OnShow", function()
			if boxEdit then
				pcall(boxEdit.HighlightText, boxEdit)
				pcall(boxEdit.SetFocus, boxEdit)
			end
		end)

		boxFrame = f
		return f
	end

	-- a Dickheads-book lookup for the invite warning (nil when the book
	-- module is absent or the name is not in it)
	local function DickheadRecord(name)
		if type(OM.BigBook) ~= "table" or type(OM.BigBook.Find) ~= "function" then return nil end
		local ok, rec = pcall(OM.BigBook.Find, name)
		if ok and type(rec) == "table" then return rec end
		return nil
	end

	local pendingInvite = nil
	local function ShowInviteBox(name)
		local cmd = "/ginvite " .. name
		local f = boxFrame
		if not f then
			local ok = pcall(BuildInviteBox)
			f = ok and boxFrame or nil
		end
		if not f or not boxEdit then
			Say("invite " .. name .. ":   /ginvite " .. name)
			return false
		end
		boxWho:SetText("to " .. tostring(OwnGuildCached() or "your guild"))
		boxEdit:SetText(cmd)
		boxEdit:HighlightText()
		f:Show()
		pcall(boxEdit.SetFocus, boxEdit)
		Say("invite " .. name .. ": the command is in the box - Ctrl+C, Enter, Ctrl+V, Enter")
		return true
	end

	-- the one entry point: the right-click line and /om invite both come here
	local function InviteName(name)
		name = CleanName(name)
		if not name then
			Say("who?  /om invite <name>   -   or right-click the player")
			return false
		end
		-- a name in the Dickheads book gets an are-you-sure popup first
		local rec = DickheadRecord(name)
		if rec and type(StaticPopupDialogs) == "table" and type(StaticPopup_Show) == "function" then
			pendingInvite = name
			if type(StaticPopupDialogs["OLYMPUS_DICKHEAD_INVITE"]) ~= "table" then
				StaticPopupDialogs["OLYMPUS_DICKHEAD_INVITE"] = {
					text = "|cffff6666Dickhead warning|r\n\n%s is in the Dickheads book.\nLevel %d - %s\n\"%s\"\n\nAre you sure you want to invite them to %s?",
					button1 = "Invite anyway",
					button2 = "Do not invite",
					OnAccept = function()
						local n = pendingInvite
						pendingInvite = nil
						if n then pcall(ShowInviteBox, n) end
					end,
					OnCancel = function()
						local n = pendingInvite
						pendingInvite = nil
						if n then pcall(Say, "invite cancelled - " .. n .. " is in the Dickheads book") end
					end,
					timeout = 0,
					whileDead = true,
					hideOnEscape = true,
				}
			end
			local lvl = tonumber(rec.level) or 1
			local lvlName = ""
			if type(OM.BigBook) == "table" and type(OM.BigBook.Levels) == "table"
				and type(OM.BigBook.Levels[lvl]) == "table" then
				lvlName = tostring(OM.BigBook.Levels[lvl].name or "")
			end
			local full = tostring(rec.name or name)
			if type(rec.surname) == "string" and rec.surname ~= "" then
				full = full .. " " .. rec.surname
			end
			StaticPopup_Show("OLYMPUS_DICKHEAD_INVITE", full, lvl, lvlName, tostring(rec.reason or rec.short or ""), tostring(OwnGuildCached() or "your guild"))
			return false
		end
		if rec then
			Say("WARNING: " .. name .. " is in the Dickheads book (level " .. tostring(rec.level or 1) .. ") - " .. tostring(rec.reason or ""))
		end
		return ShowInviteBox(name)
	end

	-- the player a menu is for, or nil: ourselves, an offline name, a Battle.net
	-- account, anything hidden, or a unit that is not a player
	local function MenuTarget(ctx)
		if type(ctx) ~= "table" then return nil end
		if Hidden(ctx.name, ctx.surname, ctx.server, ctx.unit,
			ctx.isSelf, ctx.isOffline, ctx.bnetIDAccount, ctx.isMobile) then return nil end
		if ctx.isSelf or ctx.isOffline or ctx.bnetIDAccount or ctx.isMobile then return nil end
		local name
		if type(ctx.unit) == "string" and ctx.unit ~= "" then
			local unit = ctx.unit
			local isPlayer = (type(UnitIsPlayer) ~= "function") or UnitIsPlayer(unit)
			local isMe = type(UnitIsUnit) == "function" and UnitIsUnit(unit, "player")
			local here = (type(UnitIsConnected) ~= "function") or UnitIsConnected(unit)
			if Hidden(isPlayer, isMe, here) then return nil end
			if not isPlayer or isMe or not here then return nil end
			local first, second
			if type(UnitFullName) == "function" then first, second = UnitFullName(unit) end
			if (type(first) ~= "string" or first == "") and type(UnitName) == "function" then
				first = UnitName(unit)
			end
			if type(first) ~= "string" or first == "" then return nil end
			name = JoinName(first, second)
		else
			local raw = ctx.name
			if type(raw) ~= "string" or raw == "" then return nil end
			name = JoinName(raw, ctx.server or ctx.surname)
		end
		if type(name) ~= "string" or name == "" then return nil end
		return name
	end

	-- one line on the menu the game has just built; no guild, no rank or no
	-- player means no line at all - never a dead entry
	local function MenuBuild(root, ctx)
		-- cheapest tests first: this runs for every unit menu open anywhere
		if not root or type(root.CreateButton) ~= "function" then return end
		local guild = OwnGuildCached()   -- cached; a miss is one GetGuildInfo call
		if not guild then return end
		if not CanInviteCached() then return end   -- cached once it says yes
		local name = MenuTarget(ctx)
		if not name then return end
		pcall(root.CreateDivider, root)
		local d = root:CreateButton("Invite to " .. guild, function()
			InviteName(name)
		end)
		if (type(d) == "table" or type(d) == "userdata") and type(d.SetTooltip) == "function" then
			pcall(d.SetTooltip, d, function(tooltip)
				if not (tooltip and tooltip.AddLine) then return end
				tooltip:AddLine("Guild invite", 1, 1, 1)
				local rec = DickheadRecord(name)
				if rec then
					tooltip:AddLine("WARNING: in the Dickheads book (level " .. tostring(rec.level or 1) .. ")", 1, 0.45, 0.4)
				end
				tooltip:AddLine("Shows /ginvite " .. name .. " ready to copy: this client takes no invite from an addon.",
					1, 1, 1, true)
			end)
		end
	end

	local function HookGuildMenus(quiet)
		if inviteHooked then return true end
		-- 1.2.0 owns the right-click line while it runs; never show two
		if type(SlashCmdList) == "table" and type(SlashCmdList["OLYMPUSRECRUIT"]) == "function" then
			return false
		end
		if not (Menu and type(Menu.ModifyMenu) == "function") then
			if not quiet then
				Say("this client has no Menu.ModifyMenu, so no right-click line - /om invite <name> still works")
			end
			return false
		end
		if GamepadUI() then
			if not quiet then
				Say("the gamepad UI is on - the right-click line waits until you switch back to mouse and keyboard")
			end
			return false
		end
		for i = 1, #INVITE_MENUS do
			local which = INVITE_MENUS[i]
			local ok, err = pcall(Menu.ModifyMenu, "MENU_UNIT_" .. which, function(_, root, ctx)
				pcall(MenuBuild, root, ctx)
			end)
			if not ok and not quiet then
				Say("menu " .. which .. " not hooked: " .. tostring(err))
			end
		end
		inviteHooked = true
		return true
	end

	OM.Invite = { Name = InviteName, Hook = HookGuildMenus, CanInvite = CanInvite,
		Guild = OwnGuild, ClearCache = ClearCache }
end

-- /om and /olympus open the Recruit tab; "/om post" posts the shown ad;
-- "/om invite <name>" shows the /ginvite command in a box for the player
-- to copy and press (see the invite block above).
SLASH_OLYMPUSMYTIKASOM1 = "/om"
SLASH_OLYMPUSMYTIKASOM2 = "/olympus"
SlashCmdList["OLYMPUSMYTIKASOM"] = function(msg2)
	local cmd, rest = tostring(msg2 or ""):match("^%s*(%S*)%s*(.-)%s*$")
	if cmd == "invite" or cmd == "ginvite" then
		local inv = OM.Invite
		if not inv then return end
		if rest ~= "" then
			inv.Name(rest)
			return
		end
		local hooked = inv.Hook(false)
		local guild = inv.Guild()
		Say("right-click a player's portrait or a name in chat: \"Invite to "
			.. tostring(guild or "your guild") .. "\"")
		Say("  menus hooked: " .. (hooked and "yes" or "no")
			.. "   can invite: " .. (inv.CanInvite() and "yes" or "no - this rank cannot invite"))
		Say("  1.60.1 takes no invite from an addon: the line shows /ginvite, you press it")
		Say("  /om invite <name> shows the command for that name now")
		return
	end
	OM.Show("recruit")
	if cmd == "post" then PostAll() end
end

-- The keybind globals Bindings.xml calls. The names are the ones 1.x used, so a
-- player's existing keybinds keep working after the update.
function OlympusRecruit_Post() PostAll(uiPage) end
function OlympusRecruit_UI() OM.Show("recruit") end

-- the echo + the block report
local frame = CreateFrame("Frame")
frame:RegisterEvent("CHAT_MSG_CHANNEL")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("ADDON_ACTION_BLOCKED")
frame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
frame:RegisterEvent("INPUT_DEVICE_INTERFACE_TRANSITION")
frame:RegisterEvent("GUILD_ROSTER_UPDATE")
frame:RegisterEvent("PLAYER_GUILD_UPDATE")
frame:SetScript("OnEvent", function(self, event, msg1, _, _, _, _, _, _, _, _, _, _, _, arg15)
	if event == "CHAT_MSG_CHANNEL" and pending and type(msg1) == "string" then
		if pending.texts[msg1] then
			local num = tonumber(arg15)
			if num then pending.seen[num] = true end
		end
		return
	end
	if event == "GUILD_ROSTER_UPDATE" or event == "PLAYER_GUILD_UPDATE" then
		-- the guild name / invite right changed: drop the menu-hook caches so
		-- the next right-click never shows a stale "Invite to <old guild>"
		if OM.Invite and OM.Invite.ClearCache then pcall(OM.Invite.ClearCache) end
		return
	end
	if event == "INPUT_DEVICE_INTERFACE_TRANSITION" then
		if OM.Invite then pcall(OM.Invite.Hook, true) end
		return
	end
	if event == "PLAYER_LOGIN" then
		if OM.Invite then pcall(OM.Invite.Hook, true) end
		return
	end
	if (event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN") and type(msg1) == "string" then
		-- only our own name matters; anything else is somebody else's problem
		if msg1:find("OlympusMytikas", 1, true) then
			lastBlock = msg1
			if not blockSaid[msg1] then
				blockSaid[msg1] = true
			end
		end
		return
	end
end)

---- the page ---------------------------------------------------------------
-- uiPage is declared up with the post locals: the keybind posts it too
local ui = {}

local function RefreshPage()
	if not ui.counter or not ui.adText then return end
	local pool = Pool()   -- cached; one build shared by every line below
	local n = #pool
	local db = EnsureDB()
	ui.counter:SetText(uiPage .. " / " .. n)
	ui.adText:SetText(pool[uiPage] or pool[n] or "")
	if ui.status then
		local own = (type(db.custom) == "table") and #db.custom or 0
		ui.status:SetText(ShippedCount() .. " built-in ads" ..
			(own > 0 and (" + " .. own .. " of yours") or "")
			.. "   ·   click the ad card to see the next one")
	end
	if ui.raid then
		ui.raid:SetText("Raid ad: " .. (RaidAdOn() and "ON" or "OFF"))
	end
end

OM.RegisterPage("recruit", function(p)
	local ink, sub, soft = OM.INK, OM.SUB, OM.SOFT

	local title = OM.Label(p, 18, "Today's ad", ink[1], ink[2], ink[3], "LEFT", nil, true)
	title:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -36)
	ui.counter = OM.Label(p, 10, "", sub[1], sub[2], sub[3])
	ui.counter:SetPoint("TOPRIGHT", p, "TOPRIGHT", -24, -40)

	-- the ad card: click it to see the next ad
	local card = OM.CardButton(p, 24, -74, -24, -(74 + 150))
	local strip = card:CreateTexture(nil, "OVERLAY", nil, 2)
	strip:SetColorTexture(ink[1], ink[2], ink[3])
	strip:SetPoint("TOPLEFT", card, "TOPLEFT", 0, 0)
	strip:SetPoint("BOTTOMRIGHT", card, "BOTTOMLEFT", 4, 0)
	ui.adText = OM.Label(card, 13, "", ink[1], ink[2], ink[3])
	ui.adText:SetPoint("TOPLEFT", card, "TOPLEFT", 20, -16)
	ui.adText:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -16, -22)
	ui.adText:SetJustifyH("LEFT")
	ui.adText:SetJustifyV("TOP")
	ui.adText:SetWordWrap(true)
	ui.status = OM.Label(card, 9, "", soft[1], soft[2], soft[3])
	ui.status:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 20, 8)
	card:SetScript("OnClick", function()
		local pool = Pool()
		if #pool > 1 then uiPage = uiPage % #pool + 1 end
		RefreshPage()
	end)
	OM.Tip(card, "The ad that will post", "Click to look at the next ad. Post this ad sends exactly what you see here.")

	-- the channel strip: the two slots, no detection anywhere
	local chan = OM.Card(p, 24, -240, -24, -(240 + 44))
	local c1 = OM.Label(chan, 13, "1  General", ink[1], ink[2], ink[3])
	c1:SetPoint("TOPLEFT", chan, "TOPLEFT", 16, -13)
	local plus = OM.Label(chan, 13, "+", sub[1], sub[2], sub[3])
	plus:SetPoint("TOPLEFT", chan, "TOPLEFT", 130, -13)
	local c2 = OM.Label(chan, 13, "2  Trade", ink[1], ink[2], ink[3])
	c2:SetPoint("TOPLEFT", chan, "TOPLEFT", 160, -13)
	local both = OM.Label(chan, 9, "one click posts both", soft[1], soft[2], soft[3])
	both:SetPoint("TOPRIGHT", chan, "TOPRIGHT", -16, -15)

	-- the serious raid ad, on its own toggle
	ui.raid = OM.Button(p, "Raid ad: ON", 110, 30, "ghost")
	ui.raid:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -296)
	ui.raid:SetScript("OnClick", function()
		SetRaidAd(not RaidAdOn())
		RefreshPage()
		OM.Say("the sincere raid ad is " .. (RaidAdOn() and "ON" or "OFF"))
	end)
	OM.Tip(ui.raid, "Raid ad on/off",
		"The sincere raid recruitment ad ships as ad 1. This toggle only takes that one ad out of the pool.",
		"Nothing else changes: your own ads and the other 60 stay.")
	local rnote = OM.Label(p, 10, "serious raid ad on its own toggle", sub[1], sub[2], sub[3])
	rnote:SetPoint("TOPLEFT", p, "TOPLEFT", 144, -304)

	-- your own ad
	local ytitle = OM.Label(p, 13, "Your own ad", ink[1], ink[2], ink[3], "LEFT", nil, true)
	ytitle:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -338)
	local ynote = OM.Label(p, 9, "saved with the character", soft[1], soft[2], soft[3])
	ynote:SetPoint("TOPRIGHT", p, "TOPRIGHT", -24, -342)

	local box = OM.Card(p, 24, -360, -24, -(360 + 48))
	local bstrip = box:CreateTexture(nil, "OVERLAY", nil, 2)
	bstrip:SetColorTexture(ink[1], ink[2], ink[3])
	bstrip:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
	bstrip:SetPoint("BOTTOMRIGHT", box, "BOTTOMLEFT", 4, 0)

	local eb = CreateFrame("EditBox", nil, box)
	eb:SetPoint("TOPLEFT", box, "TOPLEFT", 20, -10)
	eb:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -16, 10)
	-- EditBox:SetFont on this client demands the flags argument and errors
	-- without it - the font object route always works, and the colour is ours
	eb:SetFontObject(GameFontHighlightSmall)
	eb:SetTextColor(ink[1], ink[2], ink[3])
	eb:SetJustifyH("LEFT")
	eb:SetAutoFocus(false)
	eb:EnableMouse(true)
	local hint = OM.Label(box, 12, "type your own ad here, then Enter", soft[1], soft[2], soft[3])
	hint:SetPoint("TOPLEFT", box, "TOPLEFT", 20, -16)
	hint:SetAlpha(0.9)
	local function Hint()
		local empty = eb:GetText() == ""
		if empty then hint:Show() else hint:Hide() end
	end
	local function SaveTyped()
		local text = eb:GetText()
		local n, tagged = AddAd(text)
		if not n then
			Say("not added: " .. tostring(tagged))
			if text:match("^%s*$") then eb:SetText("") end
			Hint()
			return
		end
		Say("saved as ad " .. n .. " (" .. #Pool() .. " in pool)"
			.. (tagged and " - it now starts with <Olympus Mytikas>" or ""))
		eb:SetText("")
		uiPage = n
		Hint()
		RefreshPage()
	end
	eb:SetScript("OnTextChanged", Hint)
	eb:SetScript("OnEnterPressed", function(self)
		SaveTyped()
		self:ClearFocus()
	end)
	eb:SetScript("OnEscapePressed", function(self)
		self:SetText("")
		self:ClearFocus()
		Hint()
	end)
	Hint()

	local addBtn = OM.Button(p, "Add ad", 110, 34, "primary")
	addBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -420)
	addBtn:SetScript("OnClick", SaveTyped)
	OM.Tip(addBtn, "Add ad", "Saves the text you typed into the ad list. It does not post anything.")

	local delBtn = OM.Button(p, "Del", 64, 34, "ghost")
	delBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 142, -420)
	delBtn:SetScript("OnClick", function()
		local ok, why = DelAd(uiPage)
		if not ok then
			Say(why)
			return
		end
		Say("deleted ad " .. uiPage .. " (" .. #Pool() .. " in pool)")
		if uiPage > #Pool() then uiPage = #Pool() end
		RefreshPage()
	end)
	OM.Tip(delBtn, "Del", "Deletes the ad shown above if it is yours. The built-in ads cannot be deleted.",
		"Click the ad card until the ad you want to remove is showing.")

	-- the post buttons
	local postBtn = OM.Button(p, "Post this ad", 248, 42, "primary")
	postBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -560)
	postBtn:SetScript("OnClick", function() PostAll(uiPage) end)
	OM.Tip(postBtn, "Post this ad", "Sends the ad shown above once to /1 General and /2 Trade. Nothing posts by itself.")

	local randBtn = OM.Button(p, "Post a random ad", 248, 42, "ghost")
	randBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 288, -560)   -- 248 + 16 gap: row spans 24..536 flush with the cards
	randBtn:SetScript("OnClick", function() PostAll() end)
	OM.Tip(randBtn, "Post a random ad", "Picks a different ad from the pool and posts it the same way.")

	local note = OM.Label(p, 9, "no auto-post - the click above is the post", soft[1], soft[2], soft[3])
	note:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -612)

	local footer = OM.Label(p, 9, "Olympus Mytikas", soft[1], soft[2], soft[3])
	footer:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 24, 22)

	RefreshPage()
end)
