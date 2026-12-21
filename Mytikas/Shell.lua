-- ===========================================================================
-- Mytikas 2.0 - Shell.lua
-- Mytikas pages live in the guild window. All commands share the same router.

local ADDON, OM = ...
local shell, content, active
local tabButtons, pages = {}, {}
local officersRefresh

-- One redraw per burst: several credit/answer messages can land in the same
-- instant, and a full row rebuild (labels made and released) per message was
-- a visible hitch during a sync burst. Everything that wants the officers
-- page repainted calls this instead of officersRefresh directly.
local officersRefreshDirty = false
local function OfficersRefreshSoon()
	if officersRefreshDirty then return end
	officersRefreshDirty = true
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(0.1, function()
			officersRefreshDirty = false
			if officersRefresh then pcall(officersRefresh) end
		end)
	else
		officersRefreshDirty = false
		if officersRefresh then pcall(officersRefresh) end
	end
end

-- ---------------------------------------------------------------- tabs
local TABS = {
	{ "guide", "Start here", 94 },
	{ "recruit", "Recruit", 86 },
	{ "kos", "Kill on Sight", 112 },
	{ "officers", "Leadership", 108 },
}

local function KosEnabled()
	return MytikasDB == nil or MytikasDB.kosEnabled ~= false
end

local Navigation
local function SetKosEnabled(on)
	on = on and true or false
	MytikasDB = MytikasDB or {}
	MytikasDB.kosEnabled = on
	-- let the engine release its pins and stop its timers too
	if type(OM.SetEnabled) == "function" then pcall(OM.SetEnabled, on) end
	if shell and shell.kosPill then
		shell.kosPill:SetText(on and "KoS ON" or "KoS OFF")
		shell.kosPill:SetStyle(on and "pill-on" or "pill-off")
	end
	if shell and shell.tabButtons and shell.tabButtons.kos then
		Navigation(active)
	end
	if not on and active == "kos" then
		if shell and (not shell.IsVisible or shell:IsVisible()) then OM.Show("recruit")
		else active, MytikasDB.lastTab = "recruit", "recruit" end
	end
	OM.Say("Kill on Sight is now " .. (on and "ON" or "OFF") .. ".")
end
OM.SetKosEnabled = SetKosEnabled

-- Saved variables are shared by alts. Never infer access from saved data.
local function CurrentGuild(leadership)
	if IsInGuild() ~= true then return false end
	local guild, rank, index = GetGuildInfo("player")
	if issecretvalue and issecretvalue(guild) then return false end
	if guild ~= "Olympus Mytikas" then return false end
	if not leadership then return true end
	if issecretvalue and (issecretvalue(rank) or issecretvalue(index)) then return false end
	if type(rank) ~= "string" or not rank:find("%S") or type(index) ~= "number"
		or index < 0 or index > 9 or index % 1 ~= 0 then return false end
	if index == 0 then
		if type(IsGuildLeader) == "function" then return IsGuildLeader() == true end
		local key = OM.RankDragons and OM.RankDragons.RankKey and OM.RankDragons.RankKey(rank) or rank:lower()
		return key == "eru iluvatar" or key == "guild master"
	end
	return rank:lower() == "valar"
end

function OM.HasGuildAccess()
	local ok, allowed = pcall(CurrentGuild, false)
	return ok and allowed == true
end

local function IsOfficer()
	local ok, allowed = pcall(CurrentGuild, true)
	return ok and allowed == true
end
OM.HasLeadershipAccess = IsOfficer

Navigation = function(key)
	local x = 240
	for _, spec in ipairs(TABS) do
		local id, width = spec[1], spec[3]
		local b = tabButtons[id]
		local visible = (id ~= "officers" or IsOfficer()) and (id ~= "kos" or KosEnabled())
		if visible then
			b:ClearAllPoints()
			b:SetPoint("TOPLEFT", shell, "TOPLEFT", x, -6)
			b:SetStyle(id == key and "chip-on" or "chip")
			b:Show()
			x = x + width + 6
		else
			b:Hide()
		end
	end
end

local function BuildShell(panel)
	if shell then return end
	local f = CreateFrame("Frame", "MytikasFrame", panel)
	f:SetSize(1088, 486)
	f:SetPoint("TOP", panel, "TOP", 0, 0)
	f.tabButtons = tabButtons
	local logo = f:CreateTexture(nil, "ARTWORK")
	logo:SetSize(216, 54)
	logo:SetPoint("TOPLEFT", f, "TOPLEFT", 10, 7)
	logo:SetTexture(OM.WORDMARK_ART)
	f.omLogo = logo
	for _, spec in ipairs(TABS) do
		local id = spec[1]
		local b = OM.Button(f, spec[2], spec[3], 26, "chip")
		b:SetScript("OnClick", function() OM.Show(id) end)
		tabButtons[id] = b
	end
	local pill = OM.Button(f, KosEnabled() and "KoS ON" or "KoS OFF", 104, 28,
		KosEnabled() and "pill-on" or "pill-off")
	pill:SetPoint("TOPRIGHT", f, "TOPRIGHT", -16, -5)
	pill:SetScript("OnClick", function() SetKosEnabled(not KosEnabled()) end)
	OM.Tip(pill, "Kill on Sight", "Toggle kill notices, board sync, badges and pins.")
	f.kosPill = pill
	content = CreateFrame("Frame", nil, f)
	content:SetSize(1088, 444)
	content:SetPoint("TOP", f, "TOP", 0, -42)
	f.content = content
	shell = f
end

local function Resize(panel)
	local w, h = panel:GetWidth(), panel:GetHeight()
	if w <= 0 or h <= 0 then return end
	local scale = math.min(1.35, w / 1088, h / 486)
	shell:SetScale(scale)
	shell:SetHeight(h / scale)
	content:SetHeight(h / scale - 42)
end

-- ---------------------------------------------------------------- pages
-- A page registers a builder; the builder fills the page frame once and the
-- frame is shown/hidden from then on.
function OM.RegisterPage(key, builder)
	local old = pages[key]
	if old and old.frame then
		-- a ported page replaces a placeholder that was already built: hide
		-- and release the stale frame so it can never show through
		old.frame:Hide()
		old.frame:SetParent(nil)
		pages[key].frame = nil
	end
	pages[key] = { build = builder }
end

local function Render(key)
	if not OM.HasGuildAccess() then return end
	if not pages[key] or (key == "officers" and not IsOfficer()) then key = "guide" end
	if key == "kos" and not KosEnabled() then key = "recruit" end
	local p = pages[key]
	if not p then return shell end
	if p.frame and p.builtFor ~= p.build then
		-- the registered builder changed (a page was ported): rebuild
		p.frame:Hide()
		p.frame:SetParent(nil)
		p.frame = nil
	end
	if not p.frame then
		local pf = CreateFrame("Frame", nil, content)
		pf:Hide()
		pf:SetAllPoints(content)
		p.builtFor = p.build
		local ok, err = pcall(p.build, pf)
		if not ok then
			-- the half-built page is wiped; the error goes ON the page so a
			-- screenshot alone is a diagnosis - no chat-pasting needed
			pf:Hide()
			pf:SetParent(nil)
			local ef = CreateFrame("Frame", nil, content)
			ef:SetAllPoints(content)
			local cardOk = pcall(function()
				local head = OM.Label(ef, 16, key .. " failed to build", 0.72, 0.10, 0.10)
				head:SetPoint("TOPLEFT", ef, "TOPLEFT", 24, -24)
				local body = OM.Label(ef, 11, tostring(err), 0.72, 0.10, 0.10, "LEFT")
				body:SetPoint("TOPLEFT", ef, "TOPLEFT", 24, -56)
				body:SetPoint("TOPRIGHT", ef, "TOPRIGHT", -24, -56)
				body:SetJustifyH("LEFT")
				body:SetWordWrap(true)
			end)
			OM.Say("|cffff3333" .. key .. " page error: " .. tostring(err) .. "|r")
			if cardOk then p.frame = ef end
		else
			-- THE critical line: a successful build must store its frame, or
			-- the show loop finds nothing and the hide loop blanks the tab
			p.frame = pf
		end
	end
	for k, pg in pairs(pages) do
		if pg.frame then
			if k == key then pg.frame:Show() else pg.frame:Hide() end
		end
	end
	-- belt and braces: hide EVERY child of the content area, so a half-built
	-- page (a build that errored part-way) can never stay visible behind the
	-- page the player switched to
	for _, child in ipairs({ content:GetChildren() }) do
		if child ~= pages[key].frame and child.Hide then child:Hide() end
	end
	Navigation(key)
	active = key
	if MytikasDB == nil then MytikasDB = {} end
	MytikasDB.lastTab = key
	if key == "officers" then OfficersRefreshSoon() end
	shell:Show()
	return shell
end
-- Old shortcuts and saved page keys now select the canonical guild tabs.
local guildTabs = { book = "blacklist", bank = "bank", stats = "stats" }
local requested
function OM.Show(key)
	if not OM.HasGuildAccess() then return end
	if guildTabs[key] then
		if OM.UI and OM.UI.OpenGuildTab then return OM.UI.OpenGuildTab(guildTabs[key]) end
		return
	end
	if OM.UI and OM.UI.OpenGuildTab then
		requested = key or "guide"
		local ok, err = pcall(OM.UI.OpenGuildTab, "mytikas")
		requested = nil
		if not ok then error(err, 0) end
		return shell
	end
	-- Isolated page hosts (the page test harness loads only the Mytikas modules).
	BuildShell(UIParent)
	return Render(key)
end

function OM.BuildMytikasView(panel)
	BuildShell(panel)
	local function Show()
		Resize(panel)
		local first = GuildyDB and GuildyDB.firstMytikasGuide
		Render(requested or (first and "guide") or active or (MytikasDB and MytikasDB.lastTab) or "guide")
		if first and active == "guide" and pages.guide.frame and pages.guide.frame:IsVisible() then
			GuildyDB.firstMytikasGuide = nil
		end
	end
	return {
		GamepadEntry = tabButtons.guide,
		OnShow = Show,
		OnResize = function() Resize(panel) end,
		Refresh = function(_, event)
			if event == "ROSTER" or event == "GUILD" then
				if active == "officers" and not IsOfficer() then Render("guide")
				else Navigation(active) end
			end
		end,
	}
end

-- ---------------------------------------------------------------- guide page
-- Start here: the guild window first, with the longer board rules one click away.
OM.RegisterPage("guide", function(p)
	local ink = OM.INK
	local title = OM.Label(p, 16, "Start here", ink[1], ink[2], ink[3])
	title:SetPoint("TOPLEFT", p, "TOPLEFT", 16, -14)
	local intro = OM.Button(p, "Guild window", 122, 26, "chip-on")
	intro:SetPoint("TOPLEFT", p, "TOPLEFT", 144, -10)
	local details = OM.Button(p, "Recruit & KoS", 122, 26, "chip")
	details:SetPoint("TOPLEFT", p, "TOPLEFT", 274, -10)
	local dataLine = OM.Label(p, 11, "", ink[1], ink[2], ink[3], "RIGHT")
	dataLine:SetPoint("TOPRIGHT", p, "TOPRIGHT", -16, -16)
	local function UpdateData()
		local total, live, perm = 0, 0, 0
		local db = rawget(_G, "KillOnSightDB")
		local scopes = type(db) == "table" and db.scopes or nil
		if type(scopes) == "table" then
			for _, sc in pairs(scopes) do
				local entries = type(sc) == "table" and sc.entries or nil
				if type(entries) == "table" then
					for _, e in pairs(entries) do
						if type(e) == "table" then
							total = total + 1
							local f = tonumber(e.funded) or 0
							if f > 0 and not e.paid and not e.refunded and not e.refundDue then
								live = live + 1
							end
							if e.kos then perm = perm + 1 end
						end
					end
				end
			end
		end
		dataLine:SetText(string.format(
			"Your board right now: %d killers - %d live - %d permanent",
			total, live, perm))
	end

	local guild = {
		{ "What's new: one guild window",
			"Press J to open the guild window. Drag the bottom-right corner to resize it.",
			"The top row holds all guild tools, including Bank, Dickheads and Stats.",
			"Choose Mytikas for Recruit and Kill on Sight. See Recruit & KoS above for help.",
			"Leadership shows installs and monthly recruiter credits to the GM and Valar.",
			"GuildY is built in. Disable the separate GuildY addon if you still have it." },
		{ "Find a guildmate or a crafter",
			"Members: search by name or note. Click a column heading to sort the list.",
			"Date Joined reads dates in member notes. Click again to reverse the order.",
			"Professions: search for a recipe to find someone who can craft it.",
			"Overview: check the guild's classes, levels and recent activity.",
			"Ranks: look up the permissions that come with each guild rank." },
		{ "Catch up and sign up",
			"Chat: read the guild messages you missed and check when they were sent.",
			"Info & Log: check guild information, joins, departures and promotions.",
			"Events: select an event in the calendar to see the details and sign up.",
			"Hall of Fame: compare character records across the guild.",
			"Settings: choose whether to receive reminders before guild events." },
		{ "Check the bank and guild activity",
			"Bank: visit a guild banker to refresh the tabs you have permission to see.",
			"Check items and transactions, or follow the gold balance over time.",
			"The charts now show daily deposits and withdrawals separately.",
			"Stats: compare hunter rankings, monthly prizes and dangerous zones.",
			"Look here for level gains and activity, or type /mytikas stats to jump in." },
		{ "Dickheads: report an outsider",
			"Right-click the player's portrait and choose Report dickhead.",
			"Or open Dickheads > New report. Target the player first to show their portrait.",
			"Check the name, enter a reason, choose a level from 1 to 5, then save.",
			"Search by name, reason or location. Select a report to read or add notes.",
			"Target the player to capture their portrait. Only reports and notes sync." },
		{ "Shortcuts and personal settings",
			"Left-click the minimap badge to open Mytikas. Drag it to move it.",
			"Right-clicking the badge posts a random recruitment ad immediately.",
			"Use /mytikas guide to return here or /mytikas to open your last Mytikas page.",
			"Type /mytikas track on to share your map pin. Use /mytikas track off to stop.",
			"Hide rank dragons with /mytikas dragons off. Restore them with /mytikas dragons on." },
	}
	local operations = {
		{ "Recruit: post an ad",
			"Open Recruit or type /om. Click Today's ad to browse without posting.",
			"Post this ad sends it to /1 General and /2 Trade. Post a random ad picks one.",
			"Use the Raid ad switch to include or exclude the raid message.",
			"Type your own message and click Add ad to save it. Del removes the shown ad.",
			"Ads only go out when you post them. There is no automatic posting." },
		{ "Invite a player",
			"Right-click the player and choose Invite to your guild, or type /om invite Name.",
			"Use the player's full name. The box prepares a /ginvite command.",
			"Select the command, copy it, paste it into chat and press Enter to send it.",
			"You need guild invite permission. Opening the box sends nothing.",
			"Leadership uses the guild log to count invites each month." },
		{ "Kill on Sight: find a target",
			"Open Kill on Sight or type /kos. If the tab is missing, click KoS OFF above.",
			"Board and feed cover 7 days. Click a name for its last known location.",
			"Map pins fade after 30 minutes. Ask layer invite whispers the requester.",
			"Announce shares the target's level, layer and location in guild chat.",
			"Sync exchanges reports with guildmates. Use /kos chat to replay notices." },
		{ "Set a bounty or a permanent order",
			"Right-click a Board name or select it and click Put up 1g. It goes live at once.",
			"You owe the bank 1g. Hand it over in game. The addon never moves gold.",
			"Shift + right-click adds a permanent order instead, with no bounty fee.",
			"Or open Permanent KoS, type a name and click Add name.",
			"Post list to guild shares the entire permanent list in guild chat." },
		{ "Hunter Board and Ledger",
			"Hunter Board shows this month's standings and prize pool.",
			"For each completed bounty, the bank keeps 30% and 70% goes into the pool.",
			"The hunter with the most completed bounties wins the pool at month end.",
			"Open Ledger or type /kos owed to see who still owes gold.",
			"Paid entries stay in the Ledger. Post owed sends the debt list to officers." },
		{ "Payments, refunds and sync",
			"GM or Valar: select the requester in Ledger after payment and click Mark paid.",
			"Unclaimed bounties are due for a refund after 30 days by default.",
			"Return the gold in game before clicking Handed back.",
			"Only the GM or Valar can delete a board entry. Deletion is final for everyone.",
			"KoS OFF hides pins and alerts, and pauses sync for the board and Dickheads." },
	}

	-- Six fixed cards fit the minimum 1088 x 444 page. Reuse them on each switch.
	local cards = {}
	for i = 1, 6 do
		local x = (i % 2 == 1) and 16 or 552
		local top = 46 + math.floor((i - 1) / 2) * 132
		local card = OM.Card(p, x, -top, x - 568, -top - 122)
		local labels = {}
		for j = 1, 6 do
			local heading = j == 1
			local y = heading and 9 or 32 + (j - 2) * 17
			local line = OM.Label(card, heading and 13 or 10, "", ink[1], ink[2], ink[3], "LEFT", nil, heading)
			line:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -y)
			line:SetWidth(492)
			line:SetWordWrap(false)
			labels[j] = line
		end
		cards[i] = labels
	end
	local function Display(page)
		intro:SetStyle(page == guild and "chip-on" or "chip")
		details:SetStyle(page == operations and "chip-on" or "chip")
		for i, labels in ipairs(cards) do
			for j, label in ipairs(labels) do label:SetText(page[i][j]) end
		end
	end
	intro:SetScript("OnClick", function() Display(guild) end)
	details:SetScript("OnClick", function() Display(operations) end)
	Display(guild)
	pcall(UpdateData)
	p:SetScript("OnShow", function() pcall(UpdateData) end)
end)

-- ---------------------------------------------------------------- minimap
-- The guild's badge around (or outside) the minimap: left click opens the
-- window, drag moves it anywhere - rim, inside or well past the minimap -
-- the angle AND radius are saved per account.
local minimapBtn
local function UpdateMapPosition(btn)
	local db = MytikasDB or {}
	local angle = db.minimapAngle or 200
	local radius = db.minimapRadius or 78
	if radius < 0 then radius = 0 elseif radius > 700 then radius = 700 end
	local x = math.cos(math.rad(angle)) * radius
	local y = math.sin(math.rad(angle)) * radius
	btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end
local function BuildMinimap()
	if minimapBtn or type(Minimap) ~= "table" then return minimapBtn end
	local b = CreateFrame("Button", "MytikasMinimap", Minimap)
	-- click area: a 31x31 button (OneForAll collects 18-48px square buttons)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetHighlightTexture(136477) -- "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", as LibDBIcon does
	-- the standard LibDBIcon layout every other minimap button uses:
	-- 31px button, minimap-background disc, mountain icon, tracking-border ring
	local bgTex = b:CreateTexture(nil, "BACKGROUND")
	bgTex:SetTexture(136467) -- "Interface\\Minimap\\UI-Minimap-Background", as LibDBIcon does
	bgTex:SetSize(20, 20)
	bgTex:SetPoint("TOPLEFT", 7, -5)
	-- the icon is our mountain artwork (white, circular-clipped), sized to
	-- the background disc so the border's black edge separates ring and art
	local iconTex = b:CreateTexture(nil, "ARTWORK")
	iconTex:SetTexture("Interface\\AddOns\\Mytikas\\Media\\minimap-mountain")
	iconTex:SetSize(20, 20)
	iconTex:SetPoint("TOPLEFT", 7, -5)
	local borderTex = b:CreateTexture(nil, "OVERLAY")
	borderTex:SetTexture(136430) -- "Interface\\Minimap\\MiniMap-TrackingBorder", as LibDBIcon does
	borderTex:SetSize(53, 53)
	borderTex:SetPoint("TOPLEFT", 0, 0)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")
	UpdateMapPosition(b)
	b:SetScript("OnClick", function(self, button)
		if button == "RightButton" and OM.PostRandomAd then
			OM.PostRandomAd()
		else
			OM.Show(MytikasDB and MytikasDB.lastTab or "guide")
		end
	end)
	OM.Tip(b, "Mytikas",
		"Left click: the window. Right click: post a random ad.",
		"Drag: move me anywhere - on the minimap or out past it.")
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function(self2)
			local mx, my = Minimap:GetCenter()
			local px, py = GetCursorPosition()
			local scale = Minimap:GetEffectiveScale() or 1
			px, py = px / scale, py / scale
			local dx, dy = px - mx, py - my
			MytikasDB = MytikasDB or {}
			MytikasDB.minimapAngle = math.deg(math.atan2(dy, dx))
			local r = math.sqrt(dx * dx + dy * dy)
			-- anywhere from the centre out to well past the minimap
			if r < 0 then r = 0 elseif r > 700 then r = 700 end
			MytikasDB.minimapRadius = r
			UpdateMapPosition(self2)
		end)
	end)
	b:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
	end)
	minimapBtn = b
	return b
end
-- /kos minimap calls this to show or hide the button.
function Mytikas_Minimap(on)
	MytikasDB = MytikasDB or {}
	MytikasDB.minimap = on and true or false
	local b = BuildMinimap()
	if b then if on then b:Show() else b:Hide() end end
end
local mapFrame = CreateFrame("Frame")
mapFrame:RegisterEvent("PLAYER_LOGIN")
mapFrame:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_LOGIN" then
		BuildMinimap()
		if minimapBtn and (not OM.HasGuildAccess() or (MytikasDB and MytikasDB.minimap == false)) then
			minimapBtn:Hide()
		end
	end
end)

-- ===========================================================================
-- The shell features: the quiet chat filter, the
-- /mytikas + /omg shortcuts, the new-version check (OMVER) and the keybind
-- globals.
-- ===========================================================================

-- ---- the quiet chat filter -----------------------------------------------
local commandDepth = 0
local hiddenChat = {}
local HIDDEN_MAX = 50
local wrappedCommands = {}

local function StripColors(s)
	return tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local function IsMytikasLocal(text)
	local s = StripColors(text):gsub("^%s+", "")
	return s:match("^Mytikas:") ~= nil
		or s:match("^Mytikas%s") ~= nil
		or s:match("^%[Mytikas") ~= nil
		or s:match("^%[KoS%]") ~= nil
		or s:match("^Montgomery's Tool Box:") ~= nil
		or s:match("^Bones:") ~= nil
		or s:match("^%[Arena") ~= nil
		or s:match("^%[Arène") ~= nil
		or s:match("^%[Арена") ~= nil
end

local function RecordHidden(text)
	if text == nil or text == "" then return end
	hiddenChat[#hiddenChat + 1] = tostring(text)
	if #hiddenChat > HIDDEN_MAX then table.remove(hiddenChat, 1) end
end

local function ShouldWrapCommand(key)
	if type(key) ~= "string" then return false end
	if key:find("MYTIKAS", 1, true) or key:find("KOS", 1, true) then return true end
	for i = 1, 12 do
		local alias = _G["SLASH_" .. key .. i]
		if type(alias) ~= "string" then break end
		local a = alias:lower()
		if a:match("^/om") or a:match("^/kos") or a:match("^/mytikas") or a:match("^/oly") then
			return true
		end
	end
	return false
end

local function Pack(...)
	return { n = select("#", ...), ... }
end

local function WrapCommand(key)
	if type(SlashCmdList) ~= "table" then return end
	local fn = SlashCmdList[key]
	if type(fn) ~= "function" or wrappedCommands[key] == fn then return end
	local original = fn
	SlashCmdList[key] = function(...)
		commandDepth = commandDepth + 1
		local results = Pack(pcall(original, ...))
		commandDepth = commandDepth - 1
		if not results[1] then error(results[2], 0) end
		return unpack(results, 2, results.n)
	end
	wrappedCommands[key] = SlashCmdList[key]
end

local function WrapCommands()
	if type(SlashCmdList) ~= "table" then return end
	for key in pairs(SlashCmdList) do
		if ShouldWrapCommand(key) then WrapCommand(key) end
	end
end

-- A line is only turned into text when every argument is a plain value. A table can carry its
-- own __tostring (and this client has secret values that throw when they are read), so anything
-- unusual is left alone: the message is forwarded exactly as it arrived, like any other addon's.
local function PlainArg(v)
	if type(issecretvalue) == "function" then
		local ok, secret = pcall(issecretvalue, v)
		if ok and secret then return nil end
	end
	local t = type(v)
	if t == "string" or t == "number" or t == "boolean" then return tostring(v) end
	return nil
end

local function LocalText(...)
	local n = select("#", ...)
	local parts = {}
	for i = 1, n do
		local piece = PlainArg((select(i, ...)))
		if not piece then return nil end
		parts[i] = piece
	end
	return table.concat(parts, " ")
end

local realPrint = print
if type(realPrint) == "function" then
	print = function(...)
		local text = LocalText(...)
		if text and commandDepth == 0 and IsMytikasLocal(text) then RecordHidden(text) return end
		return realPrint(...)
	end
end

local realAddMessage = DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage or nil
if realAddMessage then
	DEFAULT_CHAT_FRAME.AddMessage = function(self, text, ...)
		local line = LocalText(text, ...)
		if line and commandDepth == 0 and IsMytikasLocal(line) then RecordHidden(line) return end
		return realAddMessage(self, text, ...)
	end
end

-- OM.SayDirect: skip the hiding filter. Used only for the newer-version
-- notice and the loaded line, which must be seen even though every other
-- Mytikas line is held for /mytikas hidden.
function OM.SayDirect(msg)
	local text = "|cffffffffMytikas|r: " .. tostring(msg)
	if DEFAULT_CHAT_FRAME then
		if realAddMessage then
			pcall(realAddMessage, DEFAULT_CHAT_FRAME, text)
		else
			pcall(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME, text)
		end
	end
end

MytikasChat = { hidden = hiddenChat, wrap = WrapCommands, isMytikas = IsMytikasLocal }
WrapCommands()

-- ---- the new-version check (OMVER, the same wire as 1.x) ------------------
local VER_PREFIX = "OMVER"
local VER_ASK_AFTER = 15
local VER_LOGIN_WINDOW = 180

local function VerNow()
	if type(GetTime) == "function" then return GetTime() end
	return 0
end

local function MyVersion()
	local v
	if type(C_AddOns) == "table" and type(C_AddOns.GetAddOnMetadata) == "function" then
		v = C_AddOns.GetAddOnMetadata("Mytikas", "Version")
	end
	if (type(v) ~= "string" or v == "") and type(GetAddOnMetadata) == "function" then
		v = GetAddOnMetadata("Mytikas", "Version")
	end
	if type(v) ~= "string" or v == "" then v = "2.3.10" end
	return v
end

local function ParseVersion(v)
	if type(v) ~= "string" then return nil end
	local nums = v:match("^%s*v?(%d+%.%d+%.%d+)%s*$") or v:match("^%s*v?(%d+%.%d+)%s*$")
	if not nums then return nil end
	local t = {}
	for n in nums:gmatch("%d+") do t[#t + 1] = tonumber(n) end
	return #t > 0 and t or nil
end

local function NewerVersion(a, b)
	for i = 1, math.max(#a, #b) do
		local x, y = a[i] or 0, b[i] or 0
		if x ~= y then return x > y end
	end
	return false
end

local myVersion = MyVersion()
local myNums = ParseVersion(myVersion) or { 0 }
local verLoginAt, verLastSeen
local verTold, verReports, verLastAnswer = {}, {}, {}

local function VersionEnabled()
	return MytikasDB.versionNotice ~= false
end

local function AnnounceVersion(v)
	if verTold[v] then return end
	verTold[v] = true
	OM.SayDirect("|cffffffffA newer version of Mytikas is available: " .. tostring(v)
		.. " (you have " .. myVersion .. ").|r")
end

local function ConfirmVersion(v)
	if not VersionEnabled() then return end
	if verLoginAt and VerNow() - verLoginAt <= VER_LOGIN_WINDOW then
		AnnounceVersion(v)
		return
	end
	local old = ParseVersion(MytikasDB.pendingNewVersion)
	local t = ParseVersion(v)
	if t and (not old or NewerVersion(t, old)) then
		MytikasDB.pendingNewVersion = v
	end
end

local function SendVersion(msg, dist)
	if not OM.HasGuildAccess() then return end
	if type(C_ChatInfo) ~= "table" or type(C_ChatInfo.SendAddonMessage) ~= "function" then return end
	pcall(C_ChatInfo.SendAddonMessage, VER_PREFIX, msg, dist)
end

local function AskVersion()
	local q = "Q\t" .. myVersion
	if type(IsInGuild) == "function" and IsInGuild() then SendVersion(q, "GUILD") end
	if type(IsInRaid) == "function" and IsInRaid() then
		SendVersion(q, "RAID")
	elseif type(IsInGroup) == "function" and IsInGroup() then
		SendVersion(q, "PARTY")
	end
end

-- the officers' sweep ask: same wire, sent two ways so older builds answer
-- too. Older builds answer an ordinary ask only when they are NEWER than
-- the asker, so the ordinary ask carries a deliberately tiny version
-- (0.0.1) that every install is newer than; this build also answers the
-- flagged ask whatever its version. Older builds ignore the flag.
local function AskSweep()
	if type(IsInGuild) == "function" and IsInGuild() then
		SendVersion("Q\t" .. myVersion .. "\tS", "GUILD")
		SendVersion("Q\t0.0.1", "GUILD")
	end
end

local function AnswerVersion(dist, force)
	if not dist then return end
	local t = VerNow()
	if not force and verLastAnswer[dist] and t - verLastAnswer[dist] < 60 then return end
	verLastAnswer[dist] = t
	local function go()
		SendVersion("V\t" .. myVersion, dist)
	end
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		pcall(C_Timer.After, 1 + math.random() * 5, go)
	else
		go()
	end
end

local function OnVersionReport(v, sender, dist)
	if dist ~= "GUILD" and dist ~= "PARTY" and dist ~= "RAID" then return end
	local t = ParseVersion(v)
	if not (t and NewerVersion(t, myNums)) then return end
	verLastSeen = v
	if verTold[v] then return end
	local seen = verReports[v] or {}
	verReports[v] = seen
	seen[tostring(sender or "?")] = true
	ConfirmVersion(v)
end

-- ---- the officers' install check -------------------------------------------
-- GM/Valar only, and only ever shown on their own screens: the sweep ping
-- goes out like the ordinary version ask, installers answer it, and the
-- list of online members who did NOT answer is built locally on the
-- officer's client. Nothing naming anybody is ever sent anywhere.
local SWEEP_WINDOW = 10
local sweepActive = false
local sweepCooldownUntil = 0
local sweepSeen = {}
local installReport = nil -- { at, checked, missing = { { name, rank, level }, ... } }

local function SweepKey(name)
	if type(name) ~= "string" then return nil end
	local s = name:lower():gsub("%-.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
	return s ~= "" and s or nil
end

-- Forever names are two words and the roster, the sender of an addon
-- message and UnitName do not all carry the same form ("First Surname"
-- here, "First-Realm" there), so matching uses the full name and the
-- first word alike
local function SweepKeys(name)
	local out = {}
	local full = SweepKey(name)
	if full then
		out[full] = true
		local first = full:match("^(%S+)")
		if first then out[first] = true end
	end
	return out
end

-- every version reply also remembers that sender's version, so the
-- install check can show who is on what however they were asked
local memberVersion = {}
local function RecordSweepReply(sender, v)
	if type(v) ~= "string" or v == "" then return end
	for key in pairs(SweepKeys(sender)) do memberVersion[key] = v end
	if not sweepActive then return end
	for key in pairs(SweepKeys(sender)) do sweepSeen[key] = v end
end

-- Exported for the Guild window (Guild\Core and Guild\UI): the version a member was last
-- seen running, from this client's OMVER sweep. nil when we have heard nothing from them.
OM.MemberVersionOf = function(name)
	local full = type(name) == "string" and name ~= "" and SweepKey(name) or nil
	if not full then return nil end
	local v = sweepSeen[full] or memberVersion[full]
	if v then return v end
	local first = full:match("^(%S+)")
	if first then return sweepSeen[first] or memberVersion[first] end
	return nil
end

local function RequestRoster()
	if type(C_GuildInfo) == "table" and type(C_GuildInfo.GuildRoster) == "function" then
		pcall(C_GuildInfo.GuildRoster)
	elseif type(GuildRoster) == "function" then
		pcall(GuildRoster)
	end
end

local function FinishSweep()
	if not IsOfficer() then return end
	if not sweepActive then return end
	sweepActive = false
	RequestRoster()
	local missing, answered, checked = {}, {}, 0
	local selfKeys = {}
	if type(UnitName) == "function" then
		local ok, myName = pcall(UnitName, "player")
		if ok then selfKeys = SweepKeys(myName) end
	end
	if type(GetNumGuildMembers) == "function" and type(GetGuildRosterInfo) == "function" then
		local ok, total = pcall(GetNumGuildMembers)
		if ok and type(total) == "number" and total > 0 and total <= 5000 then
			for i = 1, total do
				pcall(function()
					local name, rankName, _, level, _, _, _, _, online = GetGuildRosterInfo(i)
					if type(name) == "string" and online == true then
						local keys = SweepKeys(name)
						local isSelf, hasAnswered, ver = false, false, nil
						for key in pairs(keys) do
							if selfKeys[key] then isSelf = true end
							local vv = sweepSeen[key] or memberVersion[key]
							if vv then hasAnswered = true ver = vv end
						end
						if not isSelf then
							checked = checked + 1
							if hasAnswered then
								answered[#answered + 1] = { name = name, version = ver }
							else
								missing[#missing + 1] = { name = name, rank = rankName, level = level }
							end
						end
					end
				end)
			end
		end
	end
	table.sort(missing, function(a, b) return tostring(a.name) < tostring(b.name) end)
	table.sort(answered, function(a, b) return tostring(a.name or a) < tostring(b.name or b) end)
	installReport = { at = VerNow(), checked = checked, missing = missing, answered = answered }
	OfficersRefreshSoon()
end

local function StartSweep()
	if not IsOfficer() then
		OM.Say("the Leadership tab is for the guild master and Valar only")
		return false
	end
	if type(IsInGuild) ~= "function" or not IsInGuild() then
		OM.Say("you are not in a guild")
		return false
	end
	local now = VerNow()
	if now < sweepCooldownUntil then
		OM.Say("install check ready again in " .. math.ceil(sweepCooldownUntil - now) .. " seconds")
		return false
	end
	sweepCooldownUntil = now + 60
	sweepSeen = {}
	sweepActive = true
	RequestRoster()
	AskSweep()
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		pcall(C_Timer.After, SWEEP_WINDOW, FinishSweep)
	end
	OM.Say("install check running - online guildmates have " .. SWEEP_WINDOW .. " seconds to answer")
	return true
end

-- ---- the recruit leaderboard --------------------------------------------------
-- Who brought whom into the guild. The invite box remembers the last person
-- invited; when that name appears in the roster, the inviter is credited
-- (and the credit syncs to other officers over OMVER). Invites done outside
-- the box can be credited by hand on the officers page.
local function MonthKey()
	local ok, t = pcall(date, "*t")
	if ok and type(t) == "table" and t.year and t.month then
		return string.format("%04d-%02d", t.year, t.month)
	end
	if ok and type(t) == "string" and t:match("^%d+-%d+$") then return t end
	return "unknown"
end

local function RecruitDB()
	MytikasDB = MytikasDB or {}
	local r = MytikasDB.recruit
	if type(r) ~= "table" then
		r = { seen = {}, credits = {} }
		MytikasDB.recruit = r
	end
	if type(r.seen) ~= "table" then r.seen = {} end
	if type(r.credits) ~= "table" then r.credits = {} end
	if type(r.stats) ~= "table" then r.stats = { seen = {}, people = {} } end
	if type(r.stats.seen) ~= "table" then r.stats.seen = {} end
	if type(r.stats.people) ~= "table" then r.stats.people = {} end
	-- counts are per month: a new month starts the leaderboard from zero
	local mk = MonthKey()
	if r.monthKey ~= mk then
		r.monthKey = mk
		r.credits = {}
		r.seen = {}
		r.stats = { seen = {}, people = {} }
	end
	return r
end

local function RecordCredit(memberKey, recruiter)
	if type(memberKey) ~= "string" or memberKey == "" then return false end
	if type(recruiter) ~= "string" or recruiter == "" then return false end
	local db = RecruitDB()
	if db.credits[memberKey] then return false end
	db.credits[memberKey] = recruiter
	return true
end

local function CreditInvite(name, byName, broadcast)
	if not OM.HasGuildAccess() then return end
	local key = SweepKey(name)
	if not key then return false end
	local by = byName
	if type(by) ~= "string" or by == "" then
		local ok, myName = pcall(UnitName, "player")
		by = (ok and myName) or "officer"
	end
	if RecordCredit(key, by) and broadcast then
		SendVersion("I\t" .. key .. "\t" .. tostring(by), "GUILD")
	end
	OfficersRefreshSoon()
	return true
end

-- Invites-sent vs joined, per inviter, banked from the same guild-log
-- scans that feed the credits (monthly, like them). Leadership tab only.
-- Events are deduped by kind|inviter|member|hour so re-reading the log
-- never double-counts; sent/joined dedupe per member per inviter.
local function RecruitStats()
	local db = RecruitDB()
	if type(db.stats) ~= "table" then db.stats = { seen = {}, people = {} } end
	if type(db.stats.seen) ~= "table" then db.stats.seen = {} end
	if type(db.stats.people) ~= "table" then db.stats.people = {} end
	return db.stats
end

local function StatSeen(key)
	local st = RecruitStats()
	if st.seen[key] then return false end
	st.seen[key] = true
	return true
end

local function StatPerson(byDisplay)
	local k = SweepKey(byDisplay) or tostring(byDisplay or ""):lower()
	local st = RecruitStats()
	local p = st.people[k]
	if type(p) ~= "table" then
		p = { by = byDisplay, sent = 0, joined = 0, sentTo = {}, joinedTo = {} }
		st.people[k] = p
		-- seed invites already credited before the tracker existed, so
		-- counts like 103 carry over instead of restarting from zero
		for memberKey, recruiter in pairs(RecruitDB().credits) do
			if SweepKey(recruiter) == k and not p.sentTo[memberKey] then
				p.sentTo[memberKey] = true
				p.sent = p.sent + 1
			end
		end
	end
	if type(p.sentTo) ~= "table" then p.sentTo = {} end
	if type(p.joinedTo) ~= "table" then p.joinedTo = {} end
	p.by = byDisplay
	return p
end

-- Guild tenure/activity banking for the Stats tab. The roster/log APIs only
-- give snapshots (the log reaches back ~2 days), so first-seen/left dates
-- are banked whenever an officer client reads the roster (log scans run
-- every 30s while an officer is online, plus leadership checks). Timestamps
-- are epoch seconds so they survive relogs; tenure before banking began
-- shows as "not tracked yet" until the member is first banked.
local function EpochNow()
	if type(time) == "function" then
		local ok, v = pcall(time)
		if ok and type(v) == "number" then return v end
	end
	if type(date) == "function" then
		local ok, v = pcall(date, "%s")
		local n = tonumber(v)
		if ok and n then return n end
	end
	return VerNow()
end

local lastLogAudit = {}

local rosterBankAt = -9999
local rosterBankActive = false
local rosterBankPending = false
local rosterBankQueued = false

local previousRoster, previousHistory
local function BankGuildRoster()
	if type(GetNumGuildMembers) ~= "function" or type(GetGuildRosterInfo) ~= "function" then return false end
	if rosterBankActive then
		rosterBankPending = true
		return true
	end
	local now0 = EpochNow()
	if now0 - rosterBankAt < 45 then
		-- bank at most every 45s, however often the roster changes: a full
		-- roster walk in one frame was a visible hitch in a busy guild
		if not rosterBankQueued and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			rosterBankQueued = true
			C_Timer.After(45 - (now0 - rosterBankAt), function()
				rosterBankQueued = false
				BankGuildRoster()
			end)
		end
		return true
	end
	MytikasDB = MytikasDB or {}
	local gs = MytikasDB.guildStats
	if type(gs) ~= "table" then gs = { members = {} } MytikasDB.guildStats = gs end
	if type(gs.members) ~= "table" then gs.members = {} end
	local ok, total = pcall(GetNumGuildMembers)
	if not ok or type(total) ~= "number" or total <= 0 then return false end
	rosterBankActive = true
	rosterBankAt = now0
	local now = now0
	local present = {}
	local onlineNow = 0
	local idx, unique = 1, 0
	local function FinishRosterBank()
		local okCount, count = pcall(GetNumGuildMembers)
		local complete = okCount and count == total and unique == total
		if complete then
			if type(gs.hours) ~= "table" then gs.hours = {} end
			local hv = nil
			if type(date) == "function" then
				local okH, vH = pcall(date, "%H", now)
				hv = tonumber(vH)
			end
			if hv and hv >= 0 and hv <= 23 then
				local b = math.floor(hv / 3)
				local hb = gs.hours[b]
				if type(hb) ~= "table" then hb = { sum = 0, n = 0 } gs.hours[b] = hb end
				hb.sum = (hb.sum or 0) + onlineNow
				hb.n = (hb.n or 0) + 1
			end
			-- A single truncated roster is not proof that someone left.
			if previousHistory == gs and previousRoster then
				for k, m in pairs(gs.members) do
					if not present[k] and not previousRoster[k] and not m.leftAt then m.leftAt = now end
				end
			end
			previousHistory, previousRoster = gs, present
		else
			previousRoster = nil
		end
		rosterBankActive = false
		if rosterBankPending then
			rosterBankPending = false
			if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
				C_Timer.After(1, BankGuildRoster)
			end
		end
	end
	local function Step()
		local upto = math.min(total, idx + 59)
		for i = idx, upto do
			local nm, lvl, cls, isOn, lastSec = nil, nil, nil, nil, nil
			pcall(function()
				local a, _b, _c, d, e, _f, _g, _h, onn, _st, _cf, _ap, _dk, lastOn = GetGuildRosterInfo(i)
				nm, lvl, cls, isOn, lastSec = a, d, e, onn, lastOn
			end)
			local k = nm and SweepKey(nm) or nil
			if k then
				if not present[k] then unique = unique + 1 end
				present[k] = true
				local m = gs.members[k]
				if type(m) ~= "table" then
					m = { first = now }
					gs.members[k] = m
				end
				m.name = nm
				if m.firstLevel == nil then m.firstLevel = tonumber(lvl) end
				m.level = tonumber(lvl) or m.level
				if type(cls) == "string" and cls ~= "" then m.class = cls end
				m.lastRoster = now
				if isOn == true then onlineNow = onlineNow + 1 end
				m.leftAt = nil
				local ls = tonumber(lastSec)
				if isOn == true then
					m.lastOnlineAt = now
				elseif ls then
					m.lastOnlineAt = math.max(0, now - ls)
				end
			end
		end
		idx = upto + 1
		if idx <= total then
			if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
				C_Timer.After(0, Step)
			else
				Step()
			end
			return
		end
		FinishRosterBank()
	end
	Step()
	return true
end

local lastLogRead = -9999
local recruitTicker = false
local function ReadGuildLog()
	if not IsOfficer() then return false end
	if type(QueryGuildEventLog) ~= "function" or type(GetNumGuildEvents) ~= "function" or type(GetGuildEventInfo) ~= "function" then return false end
	local now = VerNow()
	if now - lastLogRead < 25 then return true end
	lastLogRead = now
	pcall(QueryGuildEventLog)
	return true
end

local logScanActive = false
local logScanPending = false
local lastLogSig = nil

local function FinishLogScan(events)
	if not IsOfficer() then return end
	if #events == 0 then return end
	local way = 1
	if events[#events].hour ~= events[1].hour and events[#events].hour < events[1].hour then way = -1 end
	local ordered = {}
	if way == 1 then
		ordered = events
	else
		for i = #events, 1, -1 do ordered[#ordered + 1] = events[i] end
	end
	lastLogAudit = {}
	MytikasDB = MytikasDB or {}
	local gsA = MytikasDB.guildStats
	if type(gsA) ~= "table" then gsA = { members = {} } MytikasDB.guildStats = gsA end
	if gsA.auditMonth ~= MonthKey() then
		gsA.auditMonth = MonthKey()
		gsA.auditCounts = {}
		gsA.auditSeen = {}
	end
	if type(gsA.auditCounts) ~= "table" then gsA.auditCounts = {} end
	if type(gsA.auditSeen) ~= "table" then gsA.auditSeen = {} end
	local lastInviter = {}
	for _, e in ipairs(ordered) do
		if type(e.kind) == "string" then
			lastLogAudit[e.kind] = (lastLogAudit[e.kind] or 0) + 1
			local ak = e.kind .. "|" .. tostring(e.p1 or ""):lower() .. "|"
				.. tostring(e.p2 or ""):lower() .. "|" .. tostring(e.hour)
			if not gsA.auditSeen[ak] then
				gsA.auditSeen[ak] = true
				gsA.auditCounts[e.kind] = (gsA.auditCounts[e.kind] or 0) + 1
			end
		end
		if e.kind == "invite" and type(e.p2) == "string" and type(e.p1) == "string" then
			-- the log's invite line itself: p1 invited p2. Credited on the
			-- invite (not the later join), deduped by member in
			-- RecordCredit so re-reading the log never double-counts
			local by = e.p1:gsub("%-.*$", "")
			local mkey = SweepKey(e.p2)
			if mkey then
				lastInviter[mkey] = by
				if StatSeen("i|" .. by:lower() .. "|" .. mkey .. "|" .. tostring(e.hour)) then
					local p = StatPerson(by)
					if not p.sentTo[mkey] then
						p.sentTo[mkey] = true
						p.sent = p.sent + 1
					end
				end
			end
			CreditInvite(e.p2, by, true)
		elseif e.kind == "join" and type(e.p1) == "string" and e.p1 ~= "" then
			-- a join counts for whoever invited that member most recently
			-- before it in the log; deduped per inviter+member all month
			local mkey = SweepKey(e.p1)
			local by = mkey and lastInviter[mkey] or nil
			if by and mkey then
				if StatSeen("j|" .. by:lower() .. "|" .. mkey .. "|" .. tostring(e.hour)) then
					local p = StatPerson(by)
					if not p.joinedTo[mkey] then
						p.joinedTo[mkey] = true
						p.joined = p.joined + 1
					end
				end
			end
		end
	end
	pcall(BankGuildRoster)
	OfficersRefreshSoon()
end

local function OnGuildLogUpdate()
	if not IsOfficer() then return end
	if type(GetNumGuildEvents) ~= "function" or type(GetGuildEventInfo) ~= "function" then return end
	if logScanActive then
		logScanPending = true
		return
	end
	local ok, total = pcall(GetNumGuildEvents)
	if not ok or type(total) ~= "number" or total <= 0 then return end
	-- unchanged log (same count, same first/last events)? skip the scan:
	-- re-reading thousands of events every 30s was a periodic hitch
	local function SigAt(idx)
		local s = ""
		pcall(function()
			local kind, p1, p2, _, y, mo, d, h = GetGuildEventInfo(idx)
			s = tostring(kind) .. "|" .. tostring(p1) .. "|" .. tostring(p2) .. "|" .. tostring(h)
		end)
		return s
	end
	local sig = total .. "#" .. SigAt(1) .. "#" .. SigAt(total)
	if sig == lastLogSig then return end
	lastLogSig = sig
	logScanActive = true
	local hourNow = math.floor(VerNow() / 3600)
	local events = {}
	local limit = math.min(total, 10000)
	local idx = 1
	local function Step()
		local upto = math.min(limit, idx + 119)
		for i = idx, upto do
			pcall(function()
				local kind, p1, p2, _, y, mo, d, h = GetGuildEventInfo(i)
				if type(kind) == "string" and type(p1) == "string" and p1 ~= "" then
					local ago = ((tonumber(y) or 0) * 365 + (tonumber(mo) or 0) * 30 + (tonumber(d) or 0)) * 24 + (tonumber(h) or 0)
					events[#events + 1] = { kind = kind, p1 = p1, p2 = p2, hour = hourNow - ago }
				end
			end)
		end
		idx = upto + 1
		if idx <= limit then
			if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
				C_Timer.After(0, Step)
			else
				Step()
			end
			return
		end
		logScanActive = false
		local again = logScanPending
		logScanPending = false
		if again then lastLogSig = nil end
		FinishLogScan(events)
		if again then OnGuildLogUpdate() end
	end
	Step()

end

-- ---- live locations (opt-in) --------------------------------------------------
-- Anyone with the addon can share their position: while sharing is on, the
-- client broadcasts it over OMVER every 15s when it has moved (or at least
-- once a minute), and receivers plot pins on the world map and minimap.
-- Pins expire after 90s. Sharing is OFF until /mytikas track on.
local trackTicker = false
local tracked = {}
-- what the map pins currently show: a nil signature means nothing drawn
-- yet. Sites that change the tracked set (a position recorded, a pin
-- dropped) mark the draw dirty so the 15s refresh repaints; when nothing
-- changed the refresh is skipped entirely.
local trackDrawnSig = nil
local trackDirty = true
local lastSentPos, lastSentAt = nil, -9999
-- OneForAll/OpenMap wire compatibility (protocol only, our own code):
-- OFAGuildPos "P\tmap\tx*10000\ty*10000\tCLASS\tlevel\ttoken" / "X" gone,
-- OpenMapLoc "L1\tmap\tx\ty\tCLASS\tlevel" / "L0" stopped. When OneForAll
-- itself is loaded it draws those senders, so we only pin our own format.
local OFA_PREFIX = "OFAGuildPos"
local OPENMAP_PREFIX = "OpenMapLoc"
local TRACK_TOKEN = string.format("%06x", math.random(0, 0xffffff))

local function AddonLoaded(name)
	if type(C_AddOns) == "table" and type(C_AddOns.IsAddOnLoaded) == "function" then
		local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
		if ok then return loaded == true end
	end
	if type(IsAddOnLoaded) == "function" then
		local ok, loaded = pcall(IsAddOnLoaded, name)
		if ok then return loaded == true end
	end
	return false
end

local function OneForAllLoaded() return AddonLoaded("OneForAll") end

local function SendOFA(msg)
	if type(C_ChatInfo) ~= "table" or type(C_ChatInfo.SendAddonMessage) ~= "function" then return end
	pcall(C_ChatInfo.SendAddonMessage, OFA_PREFIX, msg, "GUILD")
end

local function TrackEnabled()
	return type(MytikasDB) == "table" and MytikasDB.trackSharing == true
end

local function OwnPosition()
	if type(UnitPosition) == "function" then
		local ok, x, y, m = pcall(UnitPosition, "player")
		if ok and type(x) == "number" and type(y) == "number" and type(m) == "number" then return x, y, m end
	end
	if type(C_Map) == "table" and type(C_Map.GetBestMapForUnit) == "function" and type(C_Map.GetPlayerMapPosition) == "function" then
		local map = C_Map.GetBestMapForUnit("player")
		local pos = map and C_Map.GetPlayerMapPosition(map, "player")
		local px = pos and (pos.x or (pos.GetXY and select(1, pos:GetXY())))
		local py = pos and (pos.y or (pos.GetXY and select(2, pos:GetXY())))
		if type(px) == "number" and type(py) == "number" and type(map) == "number" then return px, py, map end
	end
	return nil
end

local function TrackTick()
	if not OM.HasGuildAccess() then return end
	if not TrackEnabled() then return end
	if type(IsInInstance) == "function" and IsInInstance() then
		-- indoors the position API gives instance coords: tell the
		-- OneForAll side we are gone instead of pinning the wrong place
		if lastSentPos and not OneForAllLoaded() then SendOFA("X") end
		lastSentPos = nil
		return
	end
	local x, y, mapID = OwnPosition()
	if not x then return end
	local now = VerNow()
	local moved = not lastSentPos or lastSentPos.map ~= mapID
		or math.abs(x - lastSentPos.x) > 0.02 or math.abs(y - lastSentPos.y) > 0.02
	if moved or now - lastSentAt >= 60 then
		SendVersion(string.format("P\t%d\t%.3f\t%.3f", mapID, x, y), "GUILD")
		if not OneForAllLoaded() then
			local cls, lvl = "", 0
			if type(UnitClass) == "function" then
				local ok, c = pcall(UnitClass, "player")
				if ok and type(c) == "string" then cls = c end
			end
			if type(UnitLevel) == "function" then
				local ok, l = pcall(UnitLevel, "player")
				if ok and type(l) == "number" then lvl = l end
			end
			SendOFA(string.format("P\t%d\t%d\t%d\t%s\t%d\t%s", mapID,
				math.floor(x * 10000 + 0.5), math.floor(y * 10000 + 0.5), cls, lvl, TRACK_TOKEN))
		end
		lastSentPos = { x = x, y = y, map = mapID }
		lastSentAt = now
	end
end

local function TrackCommand(arg)
	if not OM.HasGuildAccess() then return end
	arg = tostring(arg or ""):lower()
	MytikasDB = MytikasDB or {}
	if arg == "on" then
		MytikasDB.trackSharing = true
		lastSentPos, lastSentAt = nil, -9999
		TrackTick()
		OM.Say("live locations ON - guildmates with the addon can see you on the map")
	elseif arg == "off" then
		if TrackEnabled() and not OneForAllLoaded() then SendOFA("X") end
		MytikasDB.trackSharing = false
		OM.Say("live locations OFF")
	else
		local n = 0
		local now = VerNow()
		for _, t in pairs(tracked) do if now - (t.at or 0) < 90 then n = n + 1 end end
		OM.Say("live locations " .. (TrackEnabled() and "ON" or "OFF") .. " - tracking " .. n .. " guildmate(s) nearby now; /mytikas track on|off")
	end
end

local function RecordTracked(sender, mapID, x, y, src, cls, lvl)
	if not OM.HasGuildAccess() then return end
	local key = SweepKey(sender)
	if not key then return end
	-- Forever can echo our own position as First-Realm or First Surname.
	-- Keep distinct full names even when two members share a first name.
	for _, api in ipairs({ "UnitFullName", "UnitName" }) do
		local ok, first, last = pcall(_G[api], "player")
		local mine = ok and SweepKey(first)
		if mine then
			if mine == key or mine:match("^%S+") == key then return end
			if not mine:find(" ") and mine == key:match("^%S+") then
				local surname = SweepKey(last)
				if not surname or mine .. " " .. surname == key then return end
			end
			break
		end
	end
	local t = tracked[key] or {}
	local moved = not (t.map == mapID and t.x == x and t.y == y)
	t.name = tostring(sender):gsub("%-.*$", "")
	t.map, t.x, t.y, t.at, t.src, t.cls, t.lvl = mapID, x, y, VerNow(), src, cls, lvl
	tracked[key] = t
	if moved then trackDirty = true end
end

local function RecordPosition(sender, rest)
	local mapS, xS, yS = rest:match("^([^\t]+)\t([^\t]+)\t([^\t]+)$")
	local mapID, x, y = tonumber(mapS), tonumber(xS), tonumber(yS)
	if not mapID or not x or not y then return end
	RecordTracked(sender, mapID, x, y, "omver")
end

-- OneForAll MapGuild wire format (their prefix, our code): P = position
-- (x/y are 0..10000), I = inside an instance, X = gone/stopped.
local function OnOFAPosition(msg, sender)
	if type(msg) ~= "string" then return end
	local kind = msg:sub(1, 1)
	local rest = msg:sub(3)
	if kind == "X" then
		local key = SweepKey(sender)
		if key then tracked[key] = nil trackDirty = true end
		return
	end
	if kind == "P" then
		local mapS, xS, yS, cls, lvlS, token = rest:match("^([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]*)\t([^\t]+)\t([^\t]+)$")
		if token == TRACK_TOKEN then return end
		local mapID, x, y = tonumber(mapS), tonumber(xS), tonumber(yS)
		if not mapID or not x or not y then return end
		RecordTracked(sender, mapID, x / 10000, y / 10000, "ofa", cls, tonumber(lvlS))
	elseif kind == "I" then
		-- inside a dungeon/raid: drop any stale outdoor pin for them
		local key = SweepKey(sender)
		if key then tracked[key] = nil trackDirty = true end
	end
end

-- OpenMap wire format: L1 = sharing (map, x, y 0..1, class, level), L0 = stopped.
local function OnOpenMapPosition(msg, sender)
	if type(msg) ~= "string" then return end
	if msg:sub(1, 2) == "L0" then
		local key = SweepKey(sender)
		if key then tracked[key] = nil trackDirty = true end
		return
	end
	local mapS, xS, yS, cls, lvlS = msg:sub(4):match("^([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]*)\t([^\t]+)$")
	local mapID, x, y = tonumber(mapS), tonumber(xS), tonumber(yS)
	if not mapID or not x or not y then return end
	RecordTracked(sender, mapID, x, y, "openmap", cls, tonumber(lvlS))
end

local TrackPins = { frames = {} }
local function TrackPinsLib()
	if type(LibStub) ~= "function" then return nil end
	local ok, pins = pcall(LibStub, "HereBeDragons-Pins-2.0", true)
	if not ok or type(pins) ~= "table" then return nil end
	if type(pins.AddWorldMapIconMap) ~= "function" or type(pins.AddMinimapIconMap) ~= "function"
		or type(pins.RemoveAllWorldMapIcons) ~= "function" or type(pins.RemoveAllMinimapIcons) ~= "function" then return nil end
	return pins
end

local function MakeTrackPin()
	local function one(size)
		local f = CreateFrame("Frame", nil, UIParent)
		f:SetSize(size, size)
		if f.EnableMouse then pcall(f.EnableMouse, f, true) end
		local icon = f:CreateTexture(nil, "OVERLAY")
		icon:SetAllPoints(f)
		icon:SetTexture("Interface\\AddOns\\Mytikas\\Media\\bounty")
		icon:SetVertexColor(0.35, 0.8, 1, 1)
		f.icon = icon
		f:SetScript("OnEnter", function(self)
			local t = self.entry
			if not t or type(GameTooltip) ~= "table" then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(t.name or "?", 1, 1, 1)
			GameTooltip:AddLine("live location - shared by their addon", 0.85, 0.88, 0.92, true)
			GameTooltip:Show()
		end)
		f:SetScript("OnLeave", function() if type(GameTooltip) == "table" then GameTooltip:Hide() end end)
		return f
	end
	return { world = one(24), mini = one(18) }
end

-- A stable description of what is currently drawn: the tracked set's keys
-- sorted, each entry's map/x/y and whether it is skipped right now (its
-- owner's own addon draws instead of us), plus the earliest moment any
-- entry expires. The 15s refresh only releases and re-adds the pins when
-- this changes - a guildmate appeared/moved/gone, a visibility change, or
-- an expiry coming due - instead of rebuilding every pin every tick.
local function TrackDrawSig()
	local ofaOn = OneForAllLoaded()
	local omOn = AddonLoaded("OpenMap")
	local keys, parts = {}, {}
	local nextExpire = math.huge
	for k in pairs(tracked) do keys[#keys + 1] = k end
	table.sort(keys)
	for i = 1, #keys do
		local k = keys[i]
		local t = tracked[k]
		local ttl = t.src == "ofa" and 180 or t.src == "openmap" and 150 or 90
		local expire = (t.at or 0) + ttl
		if expire < nextExpire then nextExpire = expire end
		local skip = (t.src == "ofa" and ofaOn) or (t.src == "openmap" and omOn)
		parts[#parts + 1] = k .. "|" .. tostring(t.map) .. "|" .. tostring(t.x)
			.. "|" .. tostring(t.y) .. "|" .. (skip and "s" or "d")
	end
	return table.concat(parts, ";"), nextExpire
end

local function RefreshTrackPins()
	local pins = TrackPinsLib()
	if not pins then return end
	local sigAt, expireAt = TrackDrawSig()
	local nowS = VerNow()
	if not trackDirty and sigAt == trackDrawnSig and nowS < expireAt then return end
	trackDirty = false
	trackDrawnSig = sigAt
	pcall(pins.RemoveAllWorldMapIcons, pins, TrackPins)
	pcall(pins.RemoveAllMinimapIcons, pins, TrackPins)
	for _, pair in ipairs(TrackPins.frames) do
		pair.world:Hide() pair.mini:Hide()
		pair.world.entry, pair.mini.entry = nil, nil
	end
	local now = nowS
	local idx = 0
	for key, t in pairs(tracked) do
		local ttl = t.src == "ofa" and 180 or t.src == "openmap" and 150 or 90
		local skipDraw = (t.src == "ofa" and OneForAllLoaded()) or (t.src == "openmap" and AddonLoaded("OpenMap"))
		if now - (t.at or 0) >= ttl or not t.map or not t.x or not t.y or t.x < 0 or t.x > 1 or t.y < 0 or t.y > 1 then
			tracked[key] = nil
		elseif not skipDraw then
			idx = idx + 1
			local pair = TrackPins.frames[idx]
			if not pair then
				pair = MakeTrackPin()
				TrackPins.frames[idx] = pair
			end
			pair.world.entry, pair.mini.entry = t, t
			pair.world:Show() pair.mini:Show()
			pcall(pins.AddWorldMapIconMap, pins, TrackPins, pair.world, t.map, t.x, t.y, true)
			pcall(pins.AddMinimapIconMap, pins, TrackPins, pair.mini, t.map, t.x, t.y, false, false)
		end
	end
end

local function OnVersionMessage(prefix, msg, dist, sender)
	if prefix ~= VER_PREFIX or type(msg) ~= "string" then return end
	if dist ~= "GUILD" and dist ~= "PARTY" and dist ~= "RAID" then return end
	local kind = msg:sub(1, 1)
	local rest = msg:sub(3)
	local v = rest:match("^([^\t]+)") or ""
	local sweepAsk = rest:sub(-2) == "\tS"
	if kind ~= "Q" and kind ~= "V" and kind ~= "I" and kind ~= "P" then return end
	if kind == "I" then
		if dist ~= "GUILD" or not IsOfficer() then return end
		-- a recruit credit from another officer: v is the member key, the
		-- rest after the tab is who invited them
		local by = rest:match("\t(.+)$") or sender
		RecordCredit(v, by)
		OfficersRefreshSoon()
		return
	end
	if kind == "P" then
		RecordPosition(sender, rest)
		return
	end
	OnVersionReport(v, sender, dist)
	if kind == "V" then
		RecordSweepReply(sender, v)
	elseif kind == "Q" then
		if sweepAsk then
			AnswerVersion(dist, true)
		else
			local t = ParseVersion(v)
			if t and NewerVersion(myNums, t) then AnswerVersion(dist) end
		end
	end
end

local function RegisterVersionPrefix()
	if type(C_ChatInfo) == "table" and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function" then
		pcall(C_ChatInfo.RegisterAddonMessagePrefix, VER_PREFIX)
		pcall(C_ChatInfo.RegisterAddonMessagePrefix, OFA_PREFIX)
		pcall(C_ChatInfo.RegisterAddonMessagePrefix, OPENMAP_PREFIX)
	end
end

local function StartVersionCheck()
	verLoginAt = VerNow()
	RegisterVersionPrefix()
	if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then return end
	pcall(C_Timer.After, 8, function()
		if VersionEnabled() then
			OM.SayDirect("|cffffffffMytikas " .. myVersion .. " loaded.|r")
		end
		local p = MytikasDB.pendingNewVersion
		MytikasDB.pendingNewVersion = nil
		local t = ParseVersion(p)
		if t and NewerVersion(t, myNums) and VersionEnabled() then AnnounceVersion(p) end
	end)
	pcall(C_Timer.After, VER_ASK_AFTER, AskVersion)
end

local function VersionCommand(arg)
	arg = tostring(arg or ""):lower()
	if arg == "off" then
		MytikasDB.versionNotice = false
		OM.Say("new-version notice OFF")
	elseif arg == "on" then
		MytikasDB.versionNotice = true
		OM.Say("new-version notice ON")
	elseif arg == "sweep" or arg == "check" then
		StartSweep()
	else
		OM.Say("version " .. myVersion .. "; newest seen: " .. (verLastSeen or "none")
			.. "; notice " .. (VersionEnabled() and "ON" or "OFF"))
		AskVersion()
	end
end

MytikasVersion = {
	prefix = VER_PREFIX,
	mine = myVersion,
	ask = AskVersion,
	onMessage = OnVersionMessage,
	announce = AnnounceVersion,
	command = VersionCommand,
	sweep = StartSweep,
	finish = FinishSweep,
	report = function() if IsOfficer() then return installReport end end,
	isOfficer = IsOfficer,
	creditInvite = CreditInvite,
	trackTick = TrackTick,
	trackCommand = TrackCommand,
	tracked = function() return tracked end,
	ofa = OnOFAPosition,
	openmap = OnOpenMapPosition,
	readLog = ReadGuildLog,
	onLogUpdate = OnGuildLogUpdate,
	credits = function() return IsOfficer() and RecruitDB().credits or {} end,
	recruitStats = function() return IsOfficer() and RecruitDB().stats or {} end,
}

-- ---- the officers' page (guild master and Valar only) -----------------------
OM.RegisterPage("officers", function(p)
	local ink, sub = OM.INK, OM.SUB

	local title = OM.Label(p, 16, "Leadership", ink[1], ink[2], ink[3], "LEFT", nil, true)
	title:SetPoint("TOPLEFT", p, "TOPLEFT", 16, -16)

	local intro = OM.Label(p, 11,
		"The check lists online guildmates who haven’t replied after 10 seconds. " ..
		"They may still be loading or have the addon disabled.",
		sub[1], sub[2], sub[3], "LEFT")
	intro:SetPoint("TOPLEFT", p, "TOPLEFT", 16, -44)
	intro:SetWidth(512)
	intro:SetWordWrap(true)

	local runBtn = OM.Button(p, "Run install check", 196, 28, "primary")
	runBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 16, -100)
	runBtn:SetScript("OnClick", function() StartSweep() end)
	OM.Tip(runBtn, "Run install check", "Pings every online guildmate's addon. The list only ever shows on this screen.")

	local status = OM.Label(p, 11, "", ink[1], ink[2], ink[3])
	status:SetPoint("TOPLEFT", p, "TOPLEFT", 16, -140)


	-- like the Recruit poster: a small pool of ready-made guild messages;
	-- click the poster (or Previous/Next) to look through them, then post
	local MSG_POOL = {
		"From the summit we watch the lower camps — and we can see exactly who hasn't installed Mytikas. The King gave one signal. Yours hasn't arrived. Ascend or be known as a lower-slope lurker.",
		"They called us the ones who never came back down. Then there are three members still standing in the lower camp without Mytikas, telling everyone they'll 'ascend later'. The mountain is waiting. It is not patient.",
		"Mytikas leaves no banner behind. Curious, then, that every non-installer leaves a huge one: no addon, full tabard, announcing themselves to the summit watch. Subtlety was never your speciality.",
		"Our old order removed what must be removed, and certain names were no longer spoken. The install check uses a kinder method: it simply lists yours until you install. Progress.",
		"We learned the exact hours the crowds would be loudest. The install check has learned yours: the exact minute you logged in without Mytikas. The summit keeps records. Ascend.",
		"The King's signal has been given. The work begins again. Unfortunately three agents missed it, being asleep in the lower camp without Mytikas. The mountain is high enough. You are not on it yet.",
		"We were ordered to let our old names die. Our non-installers took it literally — new excuses every week, same missing addon. The summit remembers. Install and let the excuses die instead.",
		"A record was found in the ashes of a burned camp above the ridge. It lists three members without Mytikas. Tonight the world opens. Only the ones meant to see the peak will look up — and find you down there. Ascend.",
	}
	local msgIndex = 1
	local msgLabel = OM.Label(p, 11, "", sub[1], sub[2], sub[3])
	msgLabel:SetPoint("TOPLEFT", p, "TOPLEFT", 560, -16)

	local msgCard = OM.CardButton(p, 560, -40, -16, -120)
	local msgCardLabel = OM.Label(msgCard, 11, MSG_POOL[1], ink[1], ink[2], ink[3], "LEFT")
	msgCardLabel:SetPoint("TOPLEFT", msgCard, "TOPLEFT", 10, -8)
	msgCardLabel:SetPoint("TOPRIGHT", msgCard, "TOPRIGHT", -10, -8)
	msgCardLabel:SetWordWrap(true)
	local function refreshMsg()
		msgCardLabel:SetText(MSG_POOL[msgIndex])
		msgLabel:SetText(string.format("Guild message (%d of %d) - click the poster for the next one:", msgIndex, #MSG_POOL))
	end
	msgCard:SetScript("OnClick", function() msgIndex = msgIndex % #MSG_POOL + 1 refreshMsg() end)
	OM.Tip(msgCard, "Guild messages", "Click to look at the next message. Post to guild chat sends the one showing.")

	local prevBtn = OM.Button(p, "Previous", 90, 24, "ghost")
	prevBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 560, -132)
	prevBtn:SetScript("OnClick", function() msgIndex = (msgIndex - 2) % #MSG_POOL + 1 refreshMsg() end)

	local nextBtn = OM.Button(p, "Next message", 110, 24, "ghost")
	nextBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 658, -132)
	nextBtn:SetScript("OnClick", function() msgIndex = msgIndex % #MSG_POOL + 1 refreshMsg() end)

	local postBtn = OM.Button(p, "Post to guild chat", 170, 24, "primary")
	postBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 776, -132)
	postBtn:SetScript("OnClick", function()
		if not IsOfficer() then return end
		local msg = MSG_POOL[msgIndex]
		if type(SendChatMessage) == "function" then pcall(SendChatMessage, msg, "GUILD") end
	end)
	OM.Tip(postBtn, "Post to guild chat", "Sends the message above to /g.")

	-- Align the last button with the poster's right edge.
	local recPostBtn = OM.Button(p, "Post recruiters", 118, 24, "ghost")
	recPostBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 954, -132)
	recPostBtn:SetScript("OnClick", function()
		if not IsOfficer() then return end
		local rdb = RecruitDB()
		local counts, board = {}, {}
		for _, by in pairs(rdb.credits) do counts[by] = (counts[by] or 0) + 1 end
		for by, n in pairs(counts) do board[#board + 1] = { name = by, n = n } end
		table.sort(board, function(a, b)
			if a.n ~= b.n then return a.n > b.n end
			return tostring(a.name) < tostring(b.name)
		end)
		if #board == 0 then return end
		local stats = type(rdb.stats) == "table" and type(rdb.stats.people) == "table"
			and rdb.stats.people or {}
		local msg, parts = "Top recruiters this month: ", {}
		for i = 1, math.min(#board, 5) do
			local e = board[i]
			local p = stats[SweepKey(e.name) or ""]
			local s
			if type(p) == "table" and (p.sent or 0) > 0 then
				local invCount = math.max(e.n, p.sent)
				local pct = math.min(100, math.floor((p.joined or 0) * 100 / invCount + 0.5))
				s = string.format("%s (%d invited - %d joined (%d%%))",
					tostring(e.name), invCount, p.joined or 0, pct)
			else
				s = string.format("%s (%d invited)", tostring(e.name), e.n)
			end
			if #msg + #s + 3 > 255 then break end
			parts[#parts + 1] = s
		end
		msg = msg .. table.concat(parts, " · ")
		if type(SendChatMessage) == "function" then pcall(SendChatMessage, msg, "GUILD") end
	end)
	OM.Tip(recPostBtn, "Post recruiters", "Posts the top recruiters this month to /g as one message.")
	refreshMsg()

	local missHeader = OM.Label(p, 11, "Install check (scroll for more):", sub[1], sub[2], sub[3])
	missHeader:SetPoint("TOPLEFT", p, "TOPLEFT", 16, -164)

	local function MakeScrollBox(x)
		local back = CreateFrame("Frame", nil, p)
		back:SetPoint("TOPLEFT", p, "TOPLEFT", x, -184)
		back:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", x - 576, 16)
		local fill = back:CreateTexture(nil, "BACKGROUND", nil, 0)
		fill:SetAllPoints(back)
		fill:SetColorTexture(OM.CARD[1], OM.CARD[2], OM.CARD[3], 1)
		OM.HairEdges(back, OM.HAIR, 2)
		local sf = CreateFrame("ScrollFrame", nil, back)
		sf:SetPoint("TOPLEFT", back, "TOPLEFT", 6, -6)
		sf:SetPoint("BOTTOMRIGHT", back, "BOTTOMRIGHT", -6, 6)
		if sf.EnableMouseWheel then sf:EnableMouseWheel(true) end
		if sf.EnableMouse then pcall(sf.EnableMouse, sf, true) end
		local child = CreateFrame("Frame", nil, sf)
		if child.SetWidth then pcall(child.SetWidth, child, 480) end
		if child.SetHeight then pcall(child.SetHeight, child, 100) end
		if sf.SetScrollChild then pcall(sf.SetScrollChild, sf, child) end
		sf:SetScript("OnMouseWheel", function(self, delta)
			local hh = (child.GetHeight and child:GetHeight()) or 100
			local fh = (self.GetHeight and self:GetHeight()) or 100
			local maxScroll = math.max(0, hh - fh)
			local cur = (self.GetVerticalScroll and self:GetVerticalScroll()) or 0
			if self.SetVerticalScroll then pcall(self.SetVerticalScroll, self, math.max(0, math.min(maxScroll, cur - delta * 30))) end
		end)
		return sf, child
	end

	local recruiterTitle = OM.Label(p, 11, "Recruiter credits this month", sub[1], sub[2], sub[3])
	recruiterTitle:SetPoint("TOPLEFT", p, "TOPLEFT", 560, -164)
	local missScroll, missChild = MakeScrollBox(16)
	local recScroll, recChild = MakeScrollBox(560)
	local listFrame = missChild
	local rows = {}
	local recRows = {}


	officersRefresh = function()
		if not IsOfficer() or (p.IsVisible and not p:IsVisible()) then return end
		pcall(ReadGuildLog)
		for _, r in ipairs(rows) do r:Hide() r:SetParent(nil) end
		rows = {}
		for _, r in ipairs(recRows) do r:Hide() r:SetParent(nil) end
		recRows = {}
		local rdb = RecruitDB()
		local credits = rdb.credits
		local stats = type(rdb.stats) == "table" and type(rdb.stats.people) == "table"
			and rdb.stats.people or {}
		local counts, board, seenName = {}, {}, {}
		for _, by in pairs(credits) do counts[by] = (counts[by] or 0) + 1 end
		for by, n in pairs(counts) do
			board[#board + 1] = { name = by, n = n, sent = 0, joined = 0 }
			seenName[by] = true
		end
		for _, p in pairs(stats) do
			if type(p) == "table" and p.by and not seenName[p.by] then
				board[#board + 1] = { name = p.by, n = counts[p.by] or 0,
					sent = p.sent or 0, joined = p.joined or 0 }
				seenName[p.by] = true
			end
		end
		for _, e in ipairs(board) do
			local p = stats[SweepKey(e.name) or ""]
			if type(p) == "table" then
				e.sent = p.sent or 0
				e.joined = p.joined or 0
				if p.by then e.name = p.by end
			end
		end
		table.sort(board, function(a, b)
			if a.n ~= b.n then return a.n > b.n end
			if a.joined ~= b.joined then return a.joined > b.joined end
			if a.sent ~= b.sent then return a.sent > b.sent end
			return tostring(a.name) < tostring(b.name)
		end)
		local recY = 0
		local function addRecRow(text, colour)
			local line = OM.Label(recChild, 11, text, colour[1], colour[2], colour[3])
			line:SetPoint("TOPLEFT", recChild, "TOPLEFT", 0, -recY)
			recRows[#recRows + 1] = line
			recY = recY + 18
		end
		if #board == 0 then
			addRecRow("none credited yet - run a check to read the guild log", sub)
		else
			for i = 1, math.min(#board, 10) do
				local e = board[i]
				if e.sent and e.sent > 0 then
					local invCount = math.max(e.n, e.sent)
					local pct = math.min(100, math.floor((e.joined or 0) * 100 / invCount + 0.5))
					addRecRow(string.format("%s - %d invited - %d joined (%d%%)",
						tostring(e.name), invCount, e.joined or 0, pct), ink)
				else
					addRecRow(string.format("%s - %d invited", tostring(e.name), e.n), ink)
				end
			end
		end
		if recChild and recChild.SetHeight then pcall(recChild.SetHeight, recChild, math.max(92, recY + 8)) end
		if recScroll and recScroll.SetVerticalScroll then pcall(recScroll.SetVerticalScroll, recScroll, 0) end
		if sweepActive then
			status:SetText("check running - waiting for answers...")
			return
		end
		if not installReport then
			status:SetText("no check run yet - press the button above")
			return
		end
		local rep = installReport
		local when = (type(date) == "function") and date("%H:%M", rep.at) or ""
		local outdated = 0
		for _, a in ipairs(rep.answered or {}) do
			if type(a) == "table" and a.version then
				local tv = ParseVersion(a.version)
				if tv and NewerVersion(myNums, tv) then outdated = outdated + 1 end
			end
		end
		status:SetText(string.format("%d not answering - %d outdated of %d online checked at %s (you v%s)",
			#rep.missing, outdated, rep.checked, when, myVersion))
		local y = 0
		local function addRow(text, colour)
			local line = OM.Label(listFrame, 11, text, colour[1], colour[2], colour[3])
			line:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 0, -y)
			rows[#rows + 1] = line
			y = y + 18
		end
		addRow("Installed:", sub)
		for _, a in ipairs(rep.answered or {}) do
			if type(a) == "table" then
				local ver = a.version or "?"
				local tv = ParseVersion(ver)
				local old = tv and NewerVersion(myNums, tv)
				addRow(string.format("%s  -  v%s%s", tostring(a.name), ver, old and "  (outdated)" or ""), ink)
			else
				addRow(tostring(a), ink)
			end
		end
		addRow("No addon installed:", sub)
		for i = 1, #rep.missing do
			local m = rep.missing[i]
			local lvl = type(m.level) == "number" and m.level or "?"
			addRow(string.format("%s  -  %s, level %s", tostring(m.name), tostring(m.rank or "?"), tostring(lvl)), ink)
		end
		if #rep.missing == 0 then
			addRow("every online guildmate answered - nothing to chase", sub)
		end
		if missChild and missChild.SetHeight then pcall(missChild.SetHeight, missChild, math.max(100, y + 8)) end
		if missScroll and missScroll.SetVerticalScroll then pcall(missScroll.SetVerticalScroll, missScroll, 0) end
	end
end)

-- ---- the /mytikas and /omg shortcuts --------------------------------------
do
	SLASH_MYTIKAS1 = "/mytikas"
	SLASH_MYTIKAS2 = "/omg"
	SlashCmdList["MYTIKAS"] = function(msg)
		local full = tostring(msg or ""):lower()
		local cmd = full:match("^%s*(%S*)") or ""
		if cmd == "recruit" or cmd == "om" then
			OM.Show("recruit")
		elseif cmd == "kos" or cmd == "board" then
			OM.Show("kos")
		elseif cmd == "guide" then
			OM.Show("guide")
		elseif cmd == "book" or cmd == "bog" or cmd == "dickheads" then
			OM.Show("book")
		elseif cmd == "stats" or cmd == "bank" then
			OM.Show(cmd)
		elseif cmd == "officers" or cmd == "installcheck" then
			if IsOfficer() then OM.Show("officers") else OM.Say("the Leadership tab is for the guild master and Valar only") end
		elseif cmd == "track" then
			TrackCommand(full:match("^%s*%S+%s+(%S*)") or "")
		elseif cmd == "version" or cmd == "ver" then
			VersionCommand(full:match("^%s*%S+%s+(%S*)") or "")
		elseif cmd == "dragons" then
			if type(OM.RankDragons) == "table" and type(OM.RankDragons.Command) == "function" then
				OM.RankDragons.Command(full:match("^%s*%S+%s+(.*)$") or "")
			else
				OM.Say("rank dragons are not loaded - restart the game")
			end
		elseif cmd == "hidden" or cmd == "chat" then
			OM.Say("hidden Mytikas addon messages (oldest first):")
			if #hiddenChat == 0 then
				OM.Say("(none)")
			else
				for i = 1, #hiddenChat do OM.Say(hiddenChat[i]) end
			end
		else
			OM.Show(MytikasDB and MytikasDB.lastTab or "guide")
		end
	end
end

-- Recruit and KoS register their slash commands after this file loads, so wrap
-- them again once PLAYER_LOGIN has seen every addon in the folder.
WrapCommands()

local parityFrame = CreateFrame("Frame")
MytikasEventFrame = parityFrame
parityFrame:RegisterEvent("ADDON_LOADED")
parityFrame:RegisterEvent("PLAYER_LOGIN")
parityFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
parityFrame:RegisterEvent("CHAT_MSG_ADDON")
parityFrame:RegisterEvent("GUILD_EVENT_LOG_UPDATE")
parityFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
parityFrame:RegisterEvent("PLAYER_GUILD_UPDATE")
parityFrame:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
	if event == "ADDON_LOADED" and a1 ~= "Mytikas" then return end
	-- Saved variables are restored before our own ADDON_LOADED event.
	-- A fresh install (including a renamed folder) has no settings yet.
	if event == "ADDON_LOADED" or event == "PLAYER_LOGIN" then
		MytikasDB = MytikasDB or {}
	end
	if event == "PLAYER_GUILD_UPDATE" or event == "GUILD_ROSTER_UPDATE" or event == "PLAYER_ENTERING_WORLD" then
		local member = OM.HasGuildAccess()
		if minimapBtn then
			if member and (not MytikasDB or MytikasDB.minimap ~= false) then minimapBtn:Show() else minimapBtn:Hide() end
		end
		if not member and next(tracked) then
			for key in pairs(tracked) do tracked[key] = nil end
			trackDirty = true
			pcall(RefreshTrackPins)
		end
		if shell then
			if not member then shell:Hide()
			elseif active == "officers" and not IsOfficer() then Render("guide")
			else Navigation(active) end
		end
		if OM.UI and OM.UI.CheckMembership then OM.UI.CheckMembership() end
	end
	if event == "CHAT_MSG_ADDON" then
		if not OM.HasGuildAccess() then return end
		if a1 == OFA_PREFIX then
			pcall(OnOFAPosition, a2, a4)
		elseif a1 == OPENMAP_PREFIX then
			pcall(OnOpenMapPosition, a2, a4)
		else
			pcall(OnVersionMessage, a1, a2, a3, a4)
		end
		return
	end
	if event == "GUILD_EVENT_LOG_UPDATE" then
		pcall(OnGuildLogUpdate)
		return
	end
	if event == "GUILD_ROSTER_UPDATE" then
		pcall(ReadGuildLog)
		return
	end
	if event == "PLAYER_LOGIN" then
		pcall(StartVersionCheck)
		if not recruitTicker and type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
			recruitTicker = true
			-- the log only reaches back ~2 days: keep reading it while an
			-- officer is online so no invite ages out uncredited
			pcall(C_Timer.NewTicker, 30, function() pcall(ReadGuildLog) end)
		end
		if not trackTicker and type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
			trackTicker = true
			pcall(C_Timer.NewTicker, 15, function() pcall(TrackTick) pcall(RefreshTrackPins) end)
		end
	end
	if event == "ADDON_LOADED" or event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
		WrapCommands()
		RegisterVersionPrefix()
		pcall(ReadGuildLog)
	end
end)
