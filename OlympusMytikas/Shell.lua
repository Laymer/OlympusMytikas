-- ===========================================================================
-- Olympus Mytikas 2.0 - Shell.lua
-- The one window. Header, the tab strip with the ink underline (the Guild
-- tab is a launcher: it opens the guild window), the textured KoS pill, and
-- the page container. Pages register themselves and are built
-- lazily on first view, exactly like the approved mockup.
-- ===========================================================================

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
-- Order, left to right: Start here, Recruit, Kill on Sight, Dickheads - and
-- the KoS pill sits at the end of the bar as a button, not a tab. Guild is
-- NOT an OM.Show page: it is the door to the guild window, so its click
-- closes our window and opens the frame the client ships (OpenGuildFrame).
-- Fixed slots so nothing can ever run into the KoS pill:
--   Start here 24-110 · Recruit 114-178 · Kill on Sight 182-282 · Dickheads 286-366 · Guild 370-426 · pill 432-536
local TABS = {
	{ key = "guide",   label = "Start here",    x = 24,  w = 86 },
	{ key = "recruit", label = "Recruit",       x = 114, w = 64 },
	{ key = "kos",     label = "Kill on Sight", x = 182, w = 100 },
	{ key = "book",    label = "Dickheads",     x = 286, w = 80 },
	{ key = "guild",   label = "Guild",         x = 370, w = 56 },
}

local function KosEnabled()
	return OlympusMytikasDB ~= nil and OlympusMytikasDB.kosEnabled ~= false
end

local function SetKosEnabled(on)
	on = on and true or false
	OlympusMytikasDB = OlympusMytikasDB or {}
	OlympusMytikasDB.kosEnabled = on
	-- let the engine release its pins and stop its timers too
	if type(OM.SetEnabled) == "function" then pcall(OM.SetEnabled, on) end
	if shell and shell.kosPill then
		shell.kosPill:SetText(on and "KoS ON" or "KoS OFF")
		shell.kosPill:SetStyle(on and "pill-on" or "pill-off")
	end
	if shell and shell.tabButtons and shell.tabButtons.kos then
		if on then shell.tabButtons.kos:Show() else shell.tabButtons.kos:Hide() end
	end
	if not on and active == "kos" then OM.Show("recruit") end
	OM.Say("Kill on Sight is now " .. (on and "ON" or "OFF") .. ".")
end
OM.SetKosEnabled = SetKosEnabled

-- ---------------------------------------------------------------- guild
-- The Guild tab is a door, not a page: the rebranded Guild window replaces
-- Blizzard's own guild UI, so the tab closes OUR window and toggles the
-- guild frame the client ships - the folded Guild window lives there, and
-- the J keybind lands on the same frame. Every step is pcall-wrapped: a
-- client that hides the function or the frame must never error a tab click.
local function GuildFrameUp()
	local gf = rawget(_G, "GuildFrame")
	if type(gf) == "table" and type(gf.IsShown) == "function" then
		local ok, up = pcall(gf.IsShown, gf)
		return ok and up == true
	end
	return false
end

local function OpenGuildFrame()
	if GuildFrameUp() then
		-- already on screen: the second click closes it again
		if type(ToggleGuildFrame) == "function" then
			pcall(ToggleGuildFrame)
		elseif type(GuildFrame_Toggle) == "function" then
			pcall(GuildFrame_Toggle)
		else
			local gf = rawget(_G, "GuildFrame")
			if type(gf) == "table" and type(gf.Hide) == "function" then pcall(gf.Hide, gf) end
		end
		return
	end
	local opened = false
	if type(ToggleGuildFrame) == "function" then
		opened = pcall(ToggleGuildFrame) and true or false
	end
	if not opened and type(GuildFrame_Toggle) == "function" then
		opened = pcall(GuildFrame_Toggle) and true or false
	end
	if not opened then
		local gf = rawget(_G, "GuildFrame")
		if type(gf) == "table" and type(gf.Show) == "function" then
			pcall(gf.Show, gf)
			opened = GuildFrameUp()
		end
	end
	if opened then
		-- launcher chip pattern: our window steps aside for the guild frame
		-- (the minimap badge or /mytikas brings ours back)
		if shell then shell:Hide() end
	else
		OM.Say("The guild frame is not available on this client right now.")
	end
end

-- The guild master (rank 0, whatever it is called) and the Valar officers:
-- the only ranks who ever see the officers' install check.
local function IsOfficer()
	local ok, res = pcall(function()
		if type(GetGuildInfo) ~= "function" then return false end
		local _, rankName, rankIndex = GetGuildInfo("player")
		if rankIndex == 0 then return true end
		if type(rankName) ~= "string" then return false end
		local key
		if type(OM.RankDragons) == "table" and type(OM.RankDragons.RankKey) == "function" then
			key = OM.RankDragons.RankKey(rankName)
		else
			key = rankName:lower():gsub("[^%a%s]", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
		end
		return key == "valar" or key == "eru iluvatar" or key == "guild master"
	end)
	return ok and res == true
end

local function BuildShell()
	if shell then return shell end
	local okS, errS = pcall(function()
		local f = OM.Window("OlympusMytikasFrame", 560, 920, "DIALOG")
		OM.Header(f, "Olympus Mytikas", "GUILD OPERATIONS", OM.LOGO_ART, OM.DARK and OM.WORDMARK_ART_DARK or OM.WORDMARK_ART)

	-- the tab bar: text tabs + the textured KoS pill, exactly like the mockup
	local bar = CreateFrame("Frame", nil, f)
	bar:SetSize(560, 34)
	bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -92)

	f.tabButtons = {}
	tabButtons = f.tabButtons
	for i = 1, #TABS do
		local t = TABS[i]
		local b = OM.Button(bar, t.label, t.w, 24, "tab")
		b:SetPoint("TOPLEFT", bar, "TOPLEFT", t.x, -4)
		b.tabLine = b:CreateTexture(nil, "OVERLAY", nil, 2)
		b.tabLine:SetColorTexture(OM.INK[1], OM.INK[2], OM.INK[3])
		b.tabLine:SetHeight(3)
		b.tabLine:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 1)
		b.tabLine:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 1)
		b.tabLine:Hide()
		if t.key == "guild" then
			-- the door, not a page: close our window, open the guild frame
			b:SetScript("OnClick", function() OpenGuildFrame() end)
			OM.Tip(b, t.label, "Olympus Guild - our guild window (also keybind J).")
		else
			b:SetScript("OnClick", function() OM.Show(t.key) end)
			OM.Tip(b, t.label, t.key == "guide" and "How the guild works, in plain words."
				or t.key == "recruit" and "Choose an ad and post it to /1 General and /2 Trade."
				or t.key == "book" and "The Big Book of Dickheads: outsiders the guild will not group with."
				or t.key == "stats" and "Guild numbers at a glance: roster levels and classes, kill board and top hunters."
				or "Enemies who killed guild members, and the bounties on them.")
		end
		tabButtons[t.key] = b
	end

	local pill = OM.Button(bar, KosEnabled() and "KoS ON" or "KoS OFF", 104, 28,
		KosEnabled() and "pill-on" or "pill-off")
	pill:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -24, -3)
	pill:SetScript("OnClick", function() SetKosEnabled(not KosEnabled()) end)
	OM.Tip(pill, "Kill on Sight: " .. (KosEnabled() and "ON" or "OFF"),
		"Click to turn it " .. (KosEnabled() and "off" or "on") .. ".",
		"Off = no kill notices, no board sync, no badges or pins. Recruit keeps working.")
	f.kosPill = pill

	-- Leadership only (guild master and Valar): the install-check page
	if IsOfficer() then
	local ob = OM.Button(f, "Leadership Only", 130, 24, "tab")
	ob:SetPoint("TOPRIGHT", f, "TOPRIGHT", -24, -58)
	ob.tabLine = ob:CreateTexture(nil, "OVERLAY", nil, 2)
	ob.tabLine:SetColorTexture(OM.INK[1], OM.INK[2], OM.INK[3])
	ob.tabLine:SetHeight(3)
	ob.tabLine:SetPoint("BOTTOMLEFT", ob, "BOTTOMLEFT", 0, 1)
	ob.tabLine:SetPoint("BOTTOMRIGHT", ob, "BOTTOMRIGHT", 0, 1)
	ob.tabLine:Hide()
	ob:SetScript("OnClick", function() OM.Show("officers") end)
	OM.Tip(ob, "Leadership", "Who has and hasn't installed the addon. Guild master and Valar.")
	tabButtons.officers = ob
	end

	-- the page container
	content = CreateFrame("Frame", nil, f)
	content:SetSize(560, 770)
	content:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -135)
	f.content = content

	-- dark mode toggle: owned by the shell (not a page), so it is on every
	-- tab. Top-right, just left of the close X (which spans -46..-20 from
	-- the right edge at y -24..-46); above the page content, never covered.
	local darkBtn = OM.Button(f, "Dark mode: " .. (OM.DARK and "ON" or "OFF"), 124, 20, "ghost")
	darkBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -54, -25)
	darkBtn:SetScript("OnClick", function() OM.ToggleDarkMode() end)
	OM.Tip(darkBtn, "Dark mode", "Dark window, cards and text. Applies instantly everywhere, no reload.")
	f.darkBtn = darkBtn

	shell = f
	end)
	if not okS then
		OM.Say("|cffff3333window error: " .. tostring(errS) .. "|r")
		return nil
	end
	if not shell then return shell end
	return shell
end

-- Live theme switch: repaint the window/header from the (already flipped)
-- theme tables and rebuild every page frame, so dark mode applies
-- instantly with no /reload. Registered for OM.ToggleDarkMode to call.
local function RebuildForTheme()
	if not shell then return end
	if shell.koFill then
		pcall(shell.koFill.SetColorTexture, shell.koFill, OM.PAPER[1], OM.PAPER[2], OM.PAPER[3])
	end
	if shell.koPage then
		pcall(shell.koPage.SetTexture, shell.koPage,
			OM.DARK and OM.PAPER_ART_DARK or OM.PAPER_ART)
	end
	if shell.omTitle then
		pcall(shell.omTitle.SetTextColor, shell.omTitle, OM.INK[1], OM.INK[2], OM.INK[3])
	end
	if shell.omSubtitle then
		pcall(shell.omSubtitle.SetTextColor, shell.omSubtitle, OM.SUB[1], OM.SUB[2], OM.SUB[3])
	end
	if shell.omLogo then
		pcall(shell.omLogo.SetTexture, shell.omLogo,
			OM.DARK and OM.WORDMARK_ART_DARK or OM.WORDMARK_ART)
	end
	if shell.CloseButton and shell.CloseButton.Paint then
		pcall(shell.CloseButton.Paint, false)
	end
	for _, b in pairs(tabButtons) do
		if b.Paint then pcall(b.Paint, false) end
		if b.tabLine then
			pcall(b.tabLine.SetColorTexture, b.tabLine, OM.INK[1], OM.INK[2], OM.INK[3])
		end
	end
	if shell.darkBtn then
		if shell.darkBtn.Paint then pcall(shell.darkBtn.Paint, false) end
		pcall(shell.darkBtn.SetText, shell.darkBtn, "Dark mode: " .. (OM.DARK and "ON" or "OFF"))
	end
	for _, p in pairs(pages) do
		if p.frame then p.frame:Hide() p.frame:SetParent(nil) p.frame = nil end
	end
	OM.Show(active or (OlympusMytikasDB and OlympusMytikasDB.lastTab) or "guide")
end
OM.OnThemeChanged = RebuildForTheme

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

function OM.Show(key)
	if key == "officers" and not IsOfficer() then key = "guide" end
	if key == "stats" and not IsOfficer() then key = "guide" end
	if key == "bank" and not IsOfficer() then key = "guide" end
	if key ~= "guide" and key ~= "recruit" and key ~= "kos" and key ~= "officers" and key ~= "book" and key ~= "stats" and key ~= "bank" then
		key = "guide"
	end
	if key == "kos" and not KosEnabled() then key = "recruit" end
	BuildShell()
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
	if tabButtons.guide then
		if key == "guide" then tabButtons.guide.tabLine:Show() else tabButtons.guide.tabLine:Hide() end
		if key == "recruit" then tabButtons.recruit.tabLine:Show() else tabButtons.recruit.tabLine:Hide() end
		if key == "kos" then tabButtons.kos.tabLine:Show() else tabButtons.kos.tabLine:Hide() end
		if key == "book" then tabButtons.book.tabLine:Show() else tabButtons.book.tabLine:Hide() end
		if tabButtons.officers then
			if key == "officers" then tabButtons.officers.tabLine:Show() else tabButtons.officers.tabLine:Hide() end
		end
	end
	active = key
	if OlympusMytikasDB == nil then OlympusMytikasDB = {} end
	OlympusMytikasDB.lastTab = key
	if key == "officers" then OfficersRefreshSoon() end
	shell:Show()
	return shell
end
OM.Show = OM.Show

-- ---------------------------------------------------------------- guide page
-- A real guide: every tab, every button, one short line each, plain words.
-- Written for people who do not like reading.
OM.RegisterPage("guide", function(p)
	local ink, sub = OM.INK, OM.SUB

	local title = OM.Label(p, 16, "Start here - what every button does", ink[1], ink[2], ink[3], "LEFT", nil, true)
	title:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -30)
	-- the dark mode button now lives on the shell itself (bottom-right,
	-- every tab); see BuildShell.

	-- live numbers + the money rules, so nobody has to ask
	local dataCard = OM.Card(p, 24, -48, -24, -(48 + 62))
	local dataLine = OM.Label(dataCard, 12, "", ink[1], ink[2], ink[3])
	dataLine:SetPoint("TOPLEFT", dataCard, "TOPLEFT", 16, -8)
	dataLine:SetWidth(480)
	dataLine:SetWordWrap(true)
	local dataNote = OM.Label(dataCard, 9, "", sub[1], sub[2], sub[3])
	dataNote:SetPoint("TOPLEFT", dataCard, "TOPLEFT", 16, -30)
	dataNote:SetWidth(470)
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
		dataNote:SetText("A 1g bounty goes LIVE the moment you ask. On a kill the bank keeps 30%, the hunter's 70% joins the pool, and the top hunter wins it at month end.")
	end
	local okData = pcall(UpdateData)
	p:SetScript("OnShow", function()
		pcall(UpdateData)
	end)

	-- one numbered card per section; every line = one button, name first
	local function Section(top, num, heading, lines)
		local rh = 26 + #lines * 14 + 4
		local card = OM.Card(p, 24, -top, -24, -(top + rh))
		local sq = card:CreateTexture(nil, "BACKGROUND", nil, 2)
		sq:SetColorTexture(OM.BADGE[1], OM.BADGE[2], OM.BADGE[3])
		sq:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
		sq:SetPoint("BOTTOMRIGHT", card, "TOPLEFT", 42, -(rh - 10))
		local numL = OM.Label(card, 14, tostring(num), 0.95, 0.96, 0.97, "CENTER")
		numL:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
		numL:SetPoint("BOTTOMRIGHT", card, "TOPLEFT", 42, -(rh - 10))
		local h = OM.Label(card, 12, heading, ink[1], ink[2], ink[3], "LEFT", nil, true)
		h:SetPoint("TOPLEFT", card, "TOPLEFT", 54, -8)
		local y = 26
		for i = 1, #lines do
			local L = OM.Label(card, 10, lines[i], ink[1], ink[2], ink[3], "LEFT", nil, false)
			L:SetPoint("TOPLEFT", card, "TOPLEFT", 54, -y)
			y = y + 14
		end
		return rh
	end

	local y = 114
	y = y + Section(y, 1, "RECRUIT - the ads", {
		"Today's ad - click the card to flip through the ads",
		"Post this ad - sends it to /1 General and /2 Trade",
		"Post a random ad - picks a different one and posts it",
		"Raid ad ON/OFF - the serious raid ad has its own switch",
		"Your own ad - type it, press Add ad; Del removes the one shown",
		"Nothing posts by itself - only a click by you posts",
	}) + 3
	y = y + Section(y, 2, "THE BOARD - kill on sight", {
		"Left-click a name - select him; his info shows underneath",
		"Right-click a name - a 1g bounty goes LIVE at once",
		"Shift + right-click - put him on the Permanent list instead",
		"< and > - page through the names",
		"LAST KNOWN LOCATION - where he was last seen; pins fade in 30 min",
		"Ask layer invite - hidden-requests an invite from the person who set the bounty onto their layer",
	}) + 3
	y = y + Section(y, 3, "THE OTHER TABS", {
		"Hunter Board - this month's prize pool and the top hunters",
		"Ledger - who owes the bank; paid-up rows stay listed",
		"Permanent KoS - standing kill orders; type a name, Add name",
		"Post list to guild - posts the whole permanent list at once",
		"Leadership - top-right button: who has installed, and on what version",
		"Dickheads - the Big Book of outsiders; /bog add <name> <1-5> <reason>",
		"Guild - the tab opens the guild window itself (keybind J does too)",
		"Guild statistics & bank - Leadership tab: numbers, tenure, bank items",
	}) + 3
	y = y + Section(y, 4, "THE BOTTOM BUTTONS - what they do", {
		"Put up 1g - the selected enemy gets a live bounty",
		"Announce - posts him to guild chat: level, layer, place",
		"Mark paid - the requester handed the gold; GM or Valar clears it",
		"Start refund - 7 days unclaimed and the 1g goes back",
		"Post owed - shows the officers exactly who owes",
		"Sync - pulls every guildmate's board into one list",
		"Delete - gone for everyone; GM or Valar only, never undo",
	}) + 3
	y = y + Section(y, 5, "SMALL PRINT", {
		"Commands: /kos opens the board · /om recruitment · /kos owed who owes",
		"Minimap badge: left click opens · right click posts an ad · drag moves it",
		"The KoS ON pill top-right turns the whole kill-on-sight half off",
		"Rank dragons: gold Eru Iluvatar, silver Valar, bronze Maiar, red Eonwe",
		"Chode wears none. Chat, nameplates, portraits - /mytikas dragons on|off",
		"Live locations - /mytikas track on shares your pin (off by default)",
		"Dark mode: button top-right next to the X, on every tab, or /mytikas dark on|off",
		"Recruiters - guild-log invites credited on the Install check page, monthly",
	})
end)

-- ---------------------------------------------------------------- minimap
-- The guild's badge around (or outside) the minimap: left click opens the
-- window, drag moves it anywhere - rim, inside or well past the minimap -
-- the angle AND radius are saved per account.
local minimapBtn
local function UpdateMapPosition(btn)
	local db = OlympusMytikasDB or {}
	local angle = db.minimapAngle or 200
	local radius = db.minimapRadius or 78
	if radius < 0 then radius = 0 elseif radius > 700 then radius = 700 end
	local x = math.cos(math.rad(angle)) * radius
	local y = math.sin(math.rad(angle)) * radius
	btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end
local function BuildMinimap()
	if minimapBtn or type(Minimap) ~= "table" then return minimapBtn end
	local b = CreateFrame("Button", "OlympusMytikasMinimap", Minimap)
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
	iconTex:SetTexture("Interface\\AddOns\\OlympusMytikas\\Media\\minimap-mountain")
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
			OM.Show(OlympusMytikasDB and OlympusMytikasDB.lastTab or "guide")
		end
	end)
	OM.Tip(b, "Olympus Mytikas",
		"Left click: the window. Right click: post a random ad.",
		"Drag: move me anywhere - on the minimap or out past it.")
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function(self2)
			local mx, my = Minimap:GetCenter()
			local px, py = GetCursorPosition()
			local scale = Minimap:GetEffectiveScale() or 1
			px, py = px / scale, py / scale
			local dx, dy = px - mx, py - my
			OlympusMytikasDB = OlympusMytikasDB or {}
			OlympusMytikasDB.minimapAngle = math.deg(math.atan2(dy, dx))
			local r = math.sqrt(dx * dx + dy * dy)
			-- anywhere from the centre out to well past the minimap
			if r < 0 then r = 0 elseif r > 700 then r = 700 end
			OlympusMytikasDB.minimapRadius = r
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
function OlympusMytikas_Minimap(on)
	OlympusMytikasDB = OlympusMytikasDB or {}
	OlympusMytikasDB.minimap = on and true or false
	local b = BuildMinimap()
	if b then if on then b:Show() else b:Hide() end end
end
local mapFrame = CreateFrame("Frame")
mapFrame:RegisterEvent("PLAYER_LOGIN")
mapFrame:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_LOGIN" then
		BuildMinimap()
		if OlympusMytikasDB and OlympusMytikasDB.minimap == false and minimapBtn then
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

local function IsOlympusLocal(text)
	local s = StripColors(text):gsub("^%s+", "")
	return s:match("^Olympus:") ~= nil
		or s:match("^Olympus%s") ~= nil
		or s:match("^%[Olympus") ~= nil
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
	if key:find("OLYMPUS", 1, true) or key:find("KOS", 1, true) then return true end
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
		if text and commandDepth == 0 and IsOlympusLocal(text) then RecordHidden(text) return end
		return realPrint(...)
	end
end

local realAddMessage = DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage or nil
if realAddMessage then
	DEFAULT_CHAT_FRAME.AddMessage = function(self, text, ...)
		local line = LocalText(text, ...)
		if line and commandDepth == 0 and IsOlympusLocal(line) then RecordHidden(line) return end
		return realAddMessage(self, text, ...)
	end
end

-- OM.SayDirect: skip the hiding filter. Used only for the newer-version
-- notice and the loaded line, which must be seen even though every other
-- Olympus line is held for /mytikas hidden.
function OM.SayDirect(msg)
	local text = "|cffffffffOlympus|r: " .. tostring(msg)
	if DEFAULT_CHAT_FRAME then
		if realAddMessage then
			pcall(realAddMessage, DEFAULT_CHAT_FRAME, text)
		else
			pcall(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME, text)
		end
	end
end

OlympusMytikasChat = { hidden = hiddenChat, wrap = WrapCommands, isOlympus = IsOlympusLocal }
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
		v = C_AddOns.GetAddOnMetadata("OlympusMytikas", "Version")
	end
	if (type(v) ~= "string" or v == "") and type(GetAddOnMetadata) == "function" then
		v = GetAddOnMetadata("OlympusMytikas", "Version")
	end
	if type(v) ~= "string" or v == "" then v = "2.2.0" end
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
	return OlympusMytikasDB.versionNotice ~= false
end

local function AnnounceVersion(v)
	if verTold[v] then return end
	verTold[v] = true
	OM.SayDirect("|cffffffffA newer version of Olympus Mytikas is available: " .. tostring(v)
		.. " (you have " .. myVersion .. ").|r")
end

local function ConfirmVersion(v)
	if not VersionEnabled() then return end
	if verLoginAt and VerNow() - verLoginAt <= VER_LOGIN_WINDOW then
		AnnounceVersion(v)
		return
	end
	local old = ParseVersion(OlympusMytikasDB.pendingNewVersion)
	local t = ParseVersion(v)
	if t and (not old or NewerVersion(t, old)) then
		OlympusMytikasDB.pendingNewVersion = v
	end
end

local function SendVersion(msg, dist)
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
	OlympusMytikasDB = OlympusMytikasDB or {}
	local r = OlympusMytikasDB.recruit
	if type(r) ~= "table" then
		r = { seen = {}, credits = {} }
		OlympusMytikasDB.recruit = r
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
-- every 30s while an officer is online, plus Stats tab opens). Timestamps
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
	OlympusMytikasDB = OlympusMytikasDB or {}
	local gs = OlympusMytikasDB.guildStats
	if type(gs) ~= "table" then gs = { members = {} } OlympusMytikasDB.guildStats = gs end
	if type(gs.members) ~= "table" then gs.members = {} end
	local ok, total = pcall(GetNumGuildMembers)
	if not ok or type(total) ~= "number" or total <= 0 then return false end
	rosterBankActive = true
	rosterBankAt = now0
	local now = now0
	local present = {}
	local onlineNow = 0
	local idx = 1
	local function FinishRosterBank()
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
		for k, m in pairs(gs.members) do
			if not present[k] and not m.leftAt then m.leftAt = now end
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

-- Guild bank snapshot + sync (officers only, shown on the bank page):
-- gold is one small OMVER "B" message; item snapshots travel as chunked
-- "J" messages when an officer opens the bank and contents changed.
-- Receivers keep the newest snapshot and can view it without the bank.
local function GStats()
	OlympusMytikasDB = OlympusMytikasDB or {}
	local gs = OlympusMytikasDB.guildStats
	if type(gs) ~= "table" then gs = { members = {} } OlympusMytikasDB.guildStats = gs end
	if type(gs.members) ~= "table" then gs.members = {} end
	return gs
end

local function BankMoneyNow()
	if type(GetGuildBankMoney) ~= "function" then return nil end
	local ok, v = pcall(GetGuildBankMoney)
	local n = tonumber(v)
	if ok and n then return math.floor(n) end
	return nil
end

local function BankTabCount()
	if type(GetNumGuildBankTabs) ~= "function" then return 0 end
	local ok, v = pcall(GetNumGuildBankTabs)
	local n = tonumber(v)
	if ok and n then return math.floor(n) end
	return 0
end

local lastBankSent = -1
local bankOpen = false
local bankVisit = 0
local bankQueried = {}
local bankSettlePending = false
local bankFirstChange, bankLastChange = 0, 0
local bankOpenedAt = -math.huge
local BankSettle

-- Capture model (the proven Olympus Bank.lua pattern, working on this
-- client): on bank open, query every viewable tab once; read 1.5s after
-- the last slot change (6s max); keep ONLY rows whose item link gives an
-- item ID (icon/name/quality are resolved from the ID at display time);
-- an off-screen tab reading empty keeps its old rows this visit.
local function BankQueryAll()
	bankQueried = {}
	local n = BankTabCount()
	for tab = 1, n do
		local viewable = false
		if type(GetGuildBankTabInfo) == "function" then
			local okT, _nm, _ic, v3 = pcall(GetGuildBankTabInfo, tab)
			if okT then viewable = (v3 == true) or (type(v3) == "number" and v3 > 0) end
		else
			viewable = true
		end
		if viewable then
			bankQueried[tab] = true
			if type(QueryGuildBankTab) == "function" then pcall(QueryGuildBankTab, tab) end
		end
	end
end

local function BankShownTab()
	local shown = 0
	if type(GetCurrentGuildBankTab) == "function" then
		local okC, vC = pcall(GetCurrentGuildBankTab)
		if okC then shown = tonumber(vC) or 0 end
	end
	if shown == 0 and GuildBankFrame ~= nil then
		local okS, vS = pcall(function() return GuildBankFrame.selectedTab end)
		if okS then shown = tonumber(vS) or 0 end
	end
	return shown
end

-- One shared per-slot reader: the capture used to build a fresh pcall
-- closure for every one of the 98 slots on every queried tab of every
-- settle pass (and every RefreshBank while an officer sat at the bank).
local function BankSlotRaw(tab, slot)
	local a = { GetGuildBankItemInfo(tab, slot) }
	return a[1], a[2], a[5]
end
local function ReadBankSlot(tab, slot)
	local ok, texture, count, quality = pcall(BankSlotRaw, tab, slot)
	if not ok then return nil, nil, nil end
	return texture, count, quality
end

local function BankSnapshotNow(fromSettle)
	-- anyone at the bank may snapshot+send; only leadership stores/views
	-- (receivers and the bank page gate on IsOfficer)
	local gs = GStats()
	local nowE = EpochNow()
	local myName = "officer"
	if type(UnitName) == "function" then
		local okN, vN = pcall(UnitName, "player")
		if okN and type(vN) == "string" and vN ~= "" then myName = vN:gsub("%-.*$", "") end
	end
	local tabs = BankTabCount()
	local dbg = { at = nowE, tabs = tabs, frame = bankOpen, stage = "capture" }
	-- gold: readable only via the bank APIs; sync when it changes
	local money = BankMoneyNow()
	if money ~= nil and tabs > 0 then
		local cur = type(gs.bankMoney) == "table" and gs.bankMoney.amount or nil
		gs.bankMoney = { amount = money, at = nowE, by = myName }
		if money ~= lastBankSent and money ~= cur then
			lastBankSent = money
			SendVersion("B\t" .. nowE .. "\t" .. money, "GUILD")
		end
	end
	if tabs <= 0 or type(GetGuildBankItemInfo) ~= "function" then return money ~= nil end
	if not next(bankQueried) then
		if bankOpen then
			BankQueryAll()
			BankSettle()
		end
		return true
	end
	gs.bankDebug = dbg
	local shown = BankShownTab()
	dbg.current = shown
	if type(gs.bankKept) ~= "table" then gs.bankKept = {} end
	local oldByTab = {}
	if type(gs.bankItems) == "table" and type(gs.bankItems.items) == "table" then
		for _, it in ipairs(gs.bankItems.items) do
			if it.tab then
				oldByTab[it.tab] = oldByTab[it.tab] or {}
				oldByTab[it.tab][#oldByTab[it.tab] + 1] = it
			end
		end
	end
	local foundItems, capturedTabs = {}, {}
	for tab = 1, tabs do
		if bankQueried[tab] then
			local tabItems = {}
			for slot = 1, 98 do
				local texture, count, quality = ReadBankSlot(tab, slot)
				count = tonumber(count) or 0
				if texture and count > 0 then
					local link = nil
					if type(GetGuildBankItemLink) == "function" then
						local okL, vL = pcall(GetGuildBankItemLink, tab, slot)
						if okL and vL then link = vL end
					end
					local iid = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
					-- rows without an item ID can never be drawn remotely:
					-- dropped, exactly like the proven addon does
					if iid and iid > 0 then
						tabItems[#tabItems + 1] = {
							tab = tab, slot = slot, count = count,
							quality = tonumber(quality) or 0,
							itemId = iid, tex = texture, link = link,
						}
					end
				end
			end
			if #tabItems > 0 or tab == shown then
				capturedTabs[tab] = true
				gs.bankKept[tab] = nil
				for _, it in ipairs(tabItems) do foundItems[#foundItems + 1] = it end
			elseif oldByTab[tab] and #oldByTab[tab] > 0 then
				if gs.bankKept[tab] and gs.bankKept[tab] < bankVisit then
					-- empty read off-screen again in a later visit: it is empty
					capturedTabs[tab] = true
					gs.bankKept[tab] = nil
				else
					-- first empty off-screen read this visit: keep its items
					gs.bankKept[tab] = bankVisit
				end
			end
			-- (no earlier rows and read empty off-screen: unread, left out)
		end
	end
	dbg.found = #foundItems
	dbg.ids = 0
	for _, fit in ipairs(foundItems) do
		if (tonumber(fit.itemId) or 0) > 0 then dbg.ids = dbg.ids + 1 end
	end
	if not next(capturedTabs) then return money ~= nil end
	local items = {}
	for _, it in ipairs(foundItems) do items[#items + 1] = it end
	for t, list in pairs(oldByTab) do
		if not capturedTabs[t] then
			for _, it in ipairs(list) do items[#items + 1] = it end
		end
	end
	-- sync compactly: tab.slot:count:quality:itemId (receivers resolve
	-- icon/name from the ID; the old full form is still parsed)
	local enc = {}
	for _, it in ipairs(items) do
		if (tonumber(it.itemId) or 0) > 0 then
			enc[#enc + 1] = it.tab .. "." .. it.slot .. ":" .. it.count .. ":"
				.. (it.quality or 0) .. ":" .. (tonumber(it.itemId) or 0)
		end
	end
	local joined = table.concat(enc, ";")
	local hashSum = 0
	for i = 1, #joined do hashSum = (hashSum + joined:byte(i)) % 100000000 end
	local hash = #joined .. ":" .. hashSum
	local caps = {}
	for tab = 1, tabs do if capturedTabs[tab] then caps[#caps + 1] = tab end end
	dbg.captured = table.concat(caps, ",")
	dbg.items = #items
	-- unchanged contents still re-push when the bank is opened again
	-- (someone may have missed the earlier pushes), but not more often
	-- than every two minutes from this client
	if gs.bankHash == hash and nowE - (tonumber(gs.bankSentAt) or 0) < 120 then return true end
	gs.bankHash = hash
	gs.bankSentAt = nowE
	gs.bankItems = { at = nowE, by = myName, items = items }
	if type(OM.OnBankUpdated) == "function" then pcall(OM.OnBankUpdated) end
	-- one snapshot per tab (a big tab cannot block a small one), chunks
	-- staggered, one repeat pass so dropped chunks fill in
	local canTimer = type(C_Timer) == "table" and type(C_Timer.After) == "function"
	local snapAt = nowE
	local SendTabSnapshot
	SendTabSnapshot = function(tabNo, pass)
		local tEnc = {}
		for _, s in ipairs(enc) do
			if tonumber(s:match("^(%d+)%.")) == tabNo then tEnc[#tEnc + 1] = s end
		end
		if #tEnc == 0 then return end
		local chunks, cur = {}, ""
		for _, s in ipairs(tEnc) do
			if #cur + #s + 1 > 190 and #cur > 0 then
				chunks[#chunks + 1] = cur
				cur = s
			else
				cur = (#cur > 0 and (cur .. ";" .. s) or s)
			end
		end
		if #cur > 0 then chunks[#chunks + 1] = cur end
		local snapId = tostring(snapAt) .. "-" .. tabNo
		for idx, ch in ipairs(chunks) do
			local m = "J\t" .. snapId .. "\t" .. idx .. "\t" .. #chunks .. "\t"
				.. snapAt .. "\t" .. tabNo .. "\t" .. ch
			if idx > 1 and canTimer then
				local mm = m
				C_Timer.After((idx - 1) * 0.4, function() SendVersion(mm, "GUILD") end)
			else
				SendVersion(m, "GUILD")
			end
		end
		if pass < 2 and canTimer then
			C_Timer.After(12, function() SendTabSnapshot(tabNo, pass + 1) end)
		end
	end
	for _, t in ipairs(caps) do SendTabSnapshot(t, 1) end
	local sayFn = OM.SayDirect or OM.Say
	if sayFn then
		pcall(sayFn, string.format("bank snapshot synced: %d items", #items))
	end
	return true
end

-- Settle: read 1.5s after the last slot change (6s after the first at
-- most), so a burst of tab queries has landed before anything is read.
BankSettle = function()
	bankLastChange = GetTime and GetTime() or 0
	if bankSettlePending then return end
	bankSettlePending = true
	local firstChange = bankLastChange
	local function Check()
		local wait = math.min(bankLastChange + 1.5, firstChange + 6) - (GetTime and GetTime() or 0)
		if wait > 0.05 then
			C_Timer.After(wait, Check)
		else
			bankSettlePending = false
			BankSnapshotNow(true)
		end
	end
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(1.5, Check)
	else
		bankSettlePending = false
		BankSnapshotNow(true)
	end
end

local function BankOpened()
	if BankTabCount() <= 0 then return end
	bankOpen = true
	bankVisit = math.max(EpochNow(), bankVisit + 1)
	BankQueryAll()
	BankSettle()
end

local function BankOpenedOnce()
	local now = GetTime and GetTime() or 0
	if bankOpen and now - bankOpenedAt < 1 then return end
	bankOpenedAt = now
	BankOpened()
end

local function BankChanged()
	if bankOpen then BankSettle() end
end

local function BankClosed()
	if not bankOpen then return end
	BankSettle()
	bankOpen = false
end

local guildBankerType = 10
if type(Enum) == "table" and type(Enum.PlayerInteractionType) == "table" then
	guildBankerType = tonumber(Enum.PlayerInteractionType.GuildBanker) or 10
end

local function ReceiveBankGold(rest, sender)
	if not IsOfficer() then return end
	local atS, amtS = rest:match("^([^\t]+)\t([^\t]+)")
	local at, amt = tonumber(atS), tonumber(amtS)
	if not at or not amt then return end
	local gs = GStats()
	local cur = gs.bankMoney
	if type(cur) ~= "table" or at >= (cur.at or 0) then
		gs.bankMoney = { amount = amt, at = at,
			by = tostring(sender or "?"):gsub("%-.*$", "") }
	end
end

local function ReceiveBankItems(rest, sender)
	if not IsOfficer() then return end
	local idS, partS, totalS, atS, tabsS, chunk =
		rest:match("^([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]+)\t([^\t]*)\t(.*)$")
	local part, total, at = tonumber(partS), tonumber(totalS), tonumber(atS)
	if not idS or not part or not total or not at or total < 1 or total > 500 then return end
	local gs = GStats()
	-- drop half-finished snapshots older than 3 minutes (their sender's
	-- repeat passes have long stopped, so they will never complete)
	if type(gs.bankIn) == "table" then
		for k, v in pairs(gs.bankIn) do
			if type(v) ~= "table" or at - (tonumber(v.at) or 0) > 180 then
				gs.bankIn[k] = nil
			end
		end
	end
	if type(gs.bankIn) ~= "table" then gs.bankIn = {} end
	local by = tostring(sender or "?"):gsub("%-.*$", "")
	local key = (SweepKey(sender) or by:lower()) .. "|" .. idS
	local inc = gs.bankIn[key]
	if type(inc) ~= "table" or inc.at ~= at then
		inc = { at = at, by = by, total = total, parts = {}, tabs = tabsS }
		gs.bankIn[key] = inc
	end
	inc.parts[part] = chunk
	local got = 0
	for _ in pairs(inc.parts) do got = got + 1 end
	if got < total then return end
	local ordered = {}
	for i = 1, total do ordered[#ordered + 1] = inc.parts[i] or "" end
	gs.bankIn[key] = nil
	local full = table.concat(ordered, ";")
	local items = {}
	for entry in full:gmatch("[^;]+") do
		local tabS, slotS, cntS, qS, iidS =
			entry:match("^(%d+)%.(%d+):(%d+):(%d+):(%d+)$")
		if tabS then
			-- compact form: icon/name/quality resolve from the item ID
			items[#items + 1] = {
				tab = tonumber(tabS), slot = tonumber(slotS),
				count = tonumber(cntS) or 1, quality = tonumber(qS) or 0,
				itemId = tonumber(iidS) or 0, tex = "", name = "",
			}
		else
			-- old full form (still sent by clients not yet updated)
			local t2, s2, c2, q2, i2, texB, nmE =
				entry:match("^(%d+)%.(%d+):(%d+):(%d+):(%d+):([^:]+):(.+)$")
			if t2 then
				items[#items + 1] = {
					tab = tonumber(t2), slot = tonumber(s2),
					count = tonumber(c2) or 1, quality = tonumber(q2) or 0,
					itemId = tonumber(i2) or 0,
					tex = texB, name = nmE:gsub("_", " "),
				}
			end
		end
	end
	local cur = gs.bankItems
	-- per-tab merge: tabs this snapshot did not carry keep their items
	local presentTabs = {}
	for tn in tostring(inc.tabs or ""):gmatch("%d+") do presentTabs[tonumber(tn)] = true end
	-- a weak incoming tab (no item IDs at all: an old capture whose links
	-- never loaded) must not replace a tab that holds resolvable rows
	if type(cur) == "table" and type(cur.items) == "table" then
		local storedOk, incomingOk = {}, {}
		for _, it in ipairs(cur.items) do
			if it.tab and (tonumber(it.itemId) or 0) > 0 then storedOk[it.tab] = true end
		end
		for _, it in ipairs(items) do
			if it.tab and (tonumber(it.itemId) or 0) > 0 then incomingOk[it.tab] = true end
		end
		local drop = {}
		for t in pairs(presentTabs) do
			if storedOk[t] and not incomingOk[t] then drop[t] = true end
		end
		if next(drop) then
			local kept = {}
			for _, it in ipairs(items) do
				if not drop[it.tab] then kept[#kept + 1] = it end
			end
			items = kept
			for t in pairs(drop) do presentTabs[t] = nil end
		end
	end
	if type(cur) == "table" and type(cur.items) == "table" then
		local merged = {}
		for _, it in ipairs(cur.items) do
			if it.tab and not presentTabs[it.tab] then merged[#merged + 1] = it end
		end
		for _, it in ipairs(items) do merged[#merged + 1] = it end
		items = merged
	end
	if #items == 0 and type(cur) == "table" and type(cur.items) == "table"
		and #cur.items > 0 then
		return -- an empty capture never wipes a good snapshot
	end
	-- a stored EMPTY snapshot (e.g. stamped ahead by a skewed clock) must
	-- not block a real one arriving with an earlier timestamp
	local curEmpty = not (type(cur) == "table" and type(cur.items) == "table" and #cur.items > 0)
	if type(cur) ~= "table" or curEmpty or at >= (cur.at or 0) then
		gs.bankItems = { at = at, by = inc.by, items = items }
		if type(OM.OnBankUpdated) == "function" then pcall(OM.OnBankUpdated) end
	end
end

-- Re-send the stored snapshot (late logins pull it with an "R" ask, so a
-- capture broadcast missed while offline still reaches everyone).
local lastBankAnswerAt = -9999
local SendStoredBankSnapshot
local bankPushStarted = false
local function StartBankPushTicker()
	if bankPushStarted then return end
	bankPushStarted = true
	if type(C_Timer) ~= "table" or type(C_Timer.NewTicker) ~= "function" then return end
	-- keep refreshing: holders re-push their stored snapshot every 5
	-- minutes (staggered per character so the guild channel is not hit
	-- all at once), so anyone who was offline catches up automatically
	C_Timer.NewTicker(300, function()
		if not IsOfficer() then return end
		local gs = GStats()
		local snap = gs.bankItems
		if type(snap) ~= "table" or type(snap.items) ~= "table" or #snap.items == 0 then return end
		local me = "officer"
		if type(UnitName) == "function" then
			local okN, vN = pcall(UnitName, "player")
			if okN and type(vN) == "string" and vN ~= "" then me = vN:gsub("%-.*$", "") end
		end
		local h = 0
		for i = 1, #me do h = (h + me:byte(i)) % 120 end
		C_Timer.After(h, function()
			if IsOfficer() then SendStoredBankSnapshot(true) end
		end)
	end)
end
SendStoredBankSnapshot = function(singlePass)
	local gs = GStats()
	local snap = gs.bankItems
	if type(snap) ~= "table" or type(snap.items) ~= "table" or #snap.items == 0 then
		return false
	end
	local at = math.floor(tonumber(snap.at) or EpochNow())
	if type(gs.bankMoney) == "table" and type(gs.bankMoney.amount) == "number" then
		SendVersion("B\t" .. at .. "\t" .. gs.bankMoney.amount, "GUILD")
	end
	local caps, present = {}, {}
	for _, it in ipairs(snap.items) do
		local tabN = tonumber(it.tab) or 1
		if not present[tabN] then
			present[tabN] = true
			caps[#caps + 1] = tabN
		end
	end
	table.sort(caps)
	local canTimer = type(C_Timer) == "table" and type(C_Timer.After) == "function"
	local SendStoredTab
	SendStoredTab = function(tabNo, pass)
		local enc = {}
		for _, it in ipairs(snap.items) do
			if (tonumber(it.tab) or 1) == tabNo and (tonumber(it.itemId) or 0) > 0 then
				enc[#enc + 1] = tabNo .. "." .. (tonumber(it.slot) or 1) .. ":"
					.. (tonumber(it.count) or 1) .. ":" .. (tonumber(it.quality) or 0)
					.. ":" .. (tonumber(it.itemId) or 0)
			end
		end
		if #enc == 0 then return end
		local chunks, cur = {}, ""
		for _, s in ipairs(enc) do
			if #cur + #s + 1 > 190 and #cur > 0 then
				chunks[#chunks + 1] = cur
				cur = s
			else
				cur = (#cur > 0 and (cur .. ";" .. s) or s)
			end
		end
		if #cur > 0 then chunks[#chunks + 1] = cur end
		local snapId = tostring(at) .. "-" .. tabNo
		for idx, ch in ipairs(chunks) do
			local m = "J\t" .. snapId .. "\t" .. idx .. "\t" .. #chunks .. "\t"
				.. at .. "\t" .. tabNo .. "\t" .. ch
			if idx > 1 and canTimer then
				local mm = m
				C_Timer.After((idx - 1) * 0.4, function() SendVersion(mm, "GUILD") end)
			else
				SendVersion(m, "GUILD")
			end
		end
		if pass < (singlePass and 1 or 2) and canTimer then
			C_Timer.After(12, function() SendStoredTab(tabNo, pass + 1) end)
		end
	end
	for _, t in ipairs(caps) do SendStoredTab(t, 1) end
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
	OlympusMytikasDB = OlympusMytikasDB or {}
	local gsA = OlympusMytikasDB.guildStats
	if type(gsA) ~= "table" then gsA = { members = {} } OlympusMytikasDB.guildStats = gsA end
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
	return type(OlympusMytikasDB) == "table" and OlympusMytikasDB.trackSharing == true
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
	arg = tostring(arg or ""):lower()
	OlympusMytikasDB = OlympusMytikasDB or {}
	if arg == "on" then
		OlympusMytikasDB.trackSharing = true
		lastSentPos, lastSentAt = nil, -9999
		TrackTick()
		OM.Say("live locations ON - guildmates with the addon can see you on the map")
	elseif arg == "off" then
		if TrackEnabled() and not OneForAllLoaded() then SendOFA("X") end
		OlympusMytikasDB.trackSharing = false
		OM.Say("live locations OFF")
	else
		local n = 0
		local now = VerNow()
		for _, t in pairs(tracked) do if now - (t.at or 0) < 90 then n = n + 1 end end
		OM.Say("live locations " .. (TrackEnabled() and "ON" or "OFF") .. " - tracking " .. n .. " guildmate(s) nearby now; /mytikas track on|off")
	end
end

local function RecordTracked(sender, mapID, x, y, src, cls, lvl)
	local key = SweepKey(sender)
	if not key then return end
	if type(UnitName) == "function" then
		local ok, myName = pcall(UnitName, "player")
		if ok and SweepKey(myName) == key then return end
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
		icon:SetTexture("Interface\\AddOns\\OlympusMytikas\\Media\\bounty")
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
			pcall(pins.AddMinimapIconMap, pins, TrackPins, pair.mini, t.map, t.x, t.y, false, true)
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
	if kind ~= "Q" and kind ~= "V" and kind ~= "I" and kind ~= "P" and kind ~= "B" and kind ~= "J" and kind ~= "R" then return end
	if kind == "I" then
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
	if kind == "B" then
		ReceiveBankGold(rest, sender)
		return
	end
	if kind == "J" then
		ReceiveBankItems(rest, sender)
		return
	end
	if kind == "R" then
		-- a late login pulling the stored snapshot: answer at most
		-- once a minute per client so a guild of askers cannot stampede
		local nowS = VerNow()
		if nowS - lastBankAnswerAt >= 60 then
			lastBankAnswerAt = nowS
			SendStoredBankSnapshot()
		end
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
			OM.SayDirect("|cffffffffOlympus Mytikas " .. myVersion .. " loaded.|r")
		end
		local p = OlympusMytikasDB.pendingNewVersion
		OlympusMytikasDB.pendingNewVersion = nil
		local t = ParseVersion(p)
		if t and NewerVersion(t, myNums) and VersionEnabled() then AnnounceVersion(p) end
	end)
	pcall(C_Timer.After, VER_ASK_AFTER, AskVersion)
end

local function VersionCommand(arg)
	arg = tostring(arg or ""):lower()
	if arg == "off" then
		OlympusMytikasDB.versionNotice = false
		OM.Say("new-version notice OFF")
	elseif arg == "on" then
		OlympusMytikasDB.versionNotice = true
		OM.Say("new-version notice ON")
	elseif arg == "sweep" or arg == "check" then
		StartSweep()
	else
		OM.Say("version " .. myVersion .. "; newest seen: " .. (verLastSeen or "none")
			.. "; notice " .. (VersionEnabled() and "ON" or "OFF"))
		AskVersion()
	end
end

OlympusMytikasVersion = {
	prefix = VER_PREFIX,
	mine = myVersion,
	ask = AskVersion,
	onMessage = OnVersionMessage,
	announce = AnnounceVersion,
	command = VersionCommand,
	sweep = StartSweep,
	finish = FinishSweep,
	report = function() return installReport end,
	isOfficer = IsOfficer,
	creditInvite = CreditInvite,
	trackTick = TrackTick,
	trackCommand = TrackCommand,
	tracked = function() return tracked end,
	ofa = OnOFAPosition,
	openmap = OnOpenMapPosition,
	readLog = ReadGuildLog,
	onLogUpdate = OnGuildLogUpdate,
	credits = function() return RecruitDB().credits end,
	recruitStats = function() return RecruitDB().stats end,
}

-- ---- the officers' page (guild master and Valar only) -----------------------
OM.RegisterPage("officers", function(p)
	local ink, sub = OM.INK, OM.SUB

	local title = OM.Label(p, 16, "Leadership - who has the addon", ink[1], ink[2], ink[3], "LEFT", nil, true)
	title:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -30)

	local intro = OM.Label(p, 11,
		"Run the check: online guildmates who do not answer within 10 seconds are listed here. " ..
		"That means no addon, the addon off, not updated yet, or just loading - check with them before disciplining.",
		sub[1], sub[2], sub[3], "LEFT")
	intro:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -56)
	intro:SetPoint("TOPRIGHT", p, "TOPRIGHT", -24, -56)
	intro:SetWordWrap(true)

	local runBtn = OM.Button(p, "Run install check", 180, 28, "primary")
	runBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -104)
	runBtn:SetScript("OnClick", function() StartSweep() end)
	OM.Tip(runBtn, "Run install check", "Pings every online guildmate's addon. The list only ever shows on this screen.")

	local statsBtn = OM.Button(p, "Guild statistics", 150, 28, "ghost")
	statsBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 212, -104)
	statsBtn:SetScript("OnClick", function() OM.Show("stats") end)
	OM.Tip(statsBtn, "Guild statistics", "Leadership only: roster levels, classes and last-online activity, banked tenure and movement, and kill-board numbers as graphs.")

	local bankBtn = OM.Button(p, "Guild bank", 150, 28, "ghost")
	bankBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 370, -104)
	bankBtn:SetScript("OnClick", function() OM.Show("bank") end)
	OM.Tip(bankBtn, "Guild bank", "Leadership only: the latest bank snapshot synced from an officer who opened the guild bank - gold and items, viewable from anywhere.")




	local status = OM.Label(p, 11, "", ink[1], ink[2], ink[3])
	status:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -146)


	-- like the Recruit poster: a small pool of ready-made guild messages;
	-- click the poster (or Previous/Next) to look through them, then post
	local MSG_POOL = {
		"From the summit we watch the lower camps — and we can see exactly who hasn't installed Olympus Mytikas. The King gave one signal. Yours hasn't arrived. Ascend or be known as a lower-slope lurker.",
		"They called us the ones who never came back down. Then there are three members still standing in the lower camp without Olympus Mytikas, telling everyone they'll 'ascend later'. The mountain is waiting. It is not patient.",
		"Mytikas leaves no banner behind. Curious, then, that every non-installer leaves a huge one: no addon, full tabard, announcing themselves to the summit watch. Subtlety was never your speciality.",
		"Our old order removed what must be removed, and certain names were no longer spoken. The install check uses a kinder method: it simply lists yours until you install. Progress.",
		"We learned the exact hours the crowds would be loudest. The install check has learned yours: the exact minute you logged in without Olympus Mytikas. The summit keeps records. Ascend.",
		"The King's signal has been given. The work begins again. Unfortunately three agents missed it, being asleep in the lower camp without Olympus Mytikas. The mountain is high enough. You are not on it yet.",
		"We were ordered to let our old names die. Our non-installers took it literally — new excuses every week, same missing addon. The summit remembers. Install and let the excuses die instead.",
		"A record was found in the ashes of a burned camp above the ridge. It lists three members without Olympus Mytikas. Tonight the world opens. Only the ones meant to see the peak will look up — and find you down there. Ascend.",
	}
	local msgIndex = 1
	local msgLabel = OM.Label(p, 11, "", sub[1], sub[2], sub[3])
	msgLabel:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -168)

	local msgCard = OM.CardButton(p, 24, -188, -24, -244)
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
	prevBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -252)
	prevBtn:SetScript("OnClick", function() msgIndex = (msgIndex - 2) % #MSG_POOL + 1 refreshMsg() end)

	local nextBtn = OM.Button(p, "Next message", 110, 24, "ghost")
	nextBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 122, -252)
	nextBtn:SetScript("OnClick", function() msgIndex = msgIndex % #MSG_POOL + 1 refreshMsg() end)

	local postBtn = OM.Button(p, "Post to guild chat", 170, 24, "primary")
	postBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 240, -252)
	postBtn:SetScript("OnClick", function()
		local msg = MSG_POOL[msgIndex]
		if type(SendChatMessage) == "function" then pcall(SendChatMessage, msg, "GUILD") end
	end)
	OM.Tip(postBtn, "Post to guild chat", "Sends the message above to /g.")

	-- 118 wide so the row ends at x=536: flush with the poster card's and
	-- the scroll boxes' right edge (24..536 on the 560-wide page)
	local recPostBtn = OM.Button(p, "Post recruiters", 118, 24, "ghost")
	recPostBtn:SetPoint("TOPLEFT", p, "TOPLEFT", 418, -252)
	recPostBtn:SetScript("OnClick", function()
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
	missHeader:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -288)

	local function MakeScrollBox(topY, bottomOff)
		local back = CreateFrame("Frame", nil, p)
		back:SetPoint("TOPLEFT", p, "TOPLEFT", 24, topY)
		back:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -24, bottomOff)
		local fill = back:CreateTexture(nil, "BACKGROUND", nil, 0)
		fill:SetAllPoints(back)
		fill:SetColorTexture(OM.CARD[1], OM.CARD[2], OM.CARD[3], 1)
		OM.HairEdges(back, OM.HAIR, 2)
		local sf = CreateFrame("ScrollFrame", nil, back)
		sf:SetPoint("TOPLEFT", back, "TOPLEFT", 6, -6)
		sf:SetPoint("BOTTOMRIGHT", back, "BOTTOMRIGHT", -6, 6)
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

	local missScroll, missChild = MakeScrollBox(-306, 206)
	local recScroll, recChild = MakeScrollBox(-574, 104)
	local listFrame = missChild
	local rows = {}
	local recRows = {}


	officersRefresh = function()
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
		addRecRow("Top recruiters:", sub)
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

-- ---- guild statistics page --------------------------------------------------
-- Roster snapshot (WoW guild APIs) and kill-board totals (already banked in
-- KillOnSightDB), drawn as theme-aware bars: label | track+fill | value.
-- Invite/install numbers stay on the Leadership tab; this page is for all.
OM.RegisterPage("stats", function(p)
	local ink, sub = OM.INK, OM.SUB
	local sf = CreateFrame("ScrollFrame", nil, p)
	sf:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
	sf:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
	local child = CreateFrame("Frame", nil, sf)
	child:SetSize(560, 3260)
	child:SetPoint("TOPLEFT", sf, "TOPLEFT", 0, 0)

	local title = OM.Label(child, 16, "Guild statistics", ink[1], ink[2], ink[3], "LEFT", nil, true)
	title:SetPoint("TOPLEFT", child, "TOPLEFT", 24, -30)
	local note = OM.Label(child, 10, "scroll for more - snapshot refreshes when you reopen (at most every 15s)", sub[1], sub[2], sub[3])
	note:SetPoint("TOPLEFT", child, "TOPLEFT", 24, -52)
	if sf.SetScrollChild then pcall(sf.SetScrollChild, sf, child) end
	sf:SetScript("OnMouseWheel", function(self, delta)
		local hh = (child.GetHeight and child:GetHeight()) or 3260
		local fh = (self.GetHeight and self:GetHeight()) or 700
		local maxScroll = math.max(0, hh - fh)
		local cur = (self.GetVerticalScroll and self:GetVerticalScroll()) or 0
		if self.SetVerticalScroll then
			pcall(self.SetVerticalScroll, self, math.max(0, math.min(maxScroll, cur - delta * 30)))
		end
	end)

	local function Bar(card, y, labelText)
		local lab = OM.Label(card, 11, labelText, ink[1], ink[2], ink[3], "LEFT")
		lab:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -y)
		lab:SetWidth(150)
		local track = card:CreateTexture(nil, "BORDER", nil, 1)
		if OM.DARK then
			track:SetColorTexture(OM.BADGE[1], OM.BADGE[2], OM.BADGE[3])
		else
			track:SetColorTexture(OM.HAIR[1], OM.HAIR[2], OM.HAIR[3])
		end
		track:SetPoint("TOPLEFT", card, "TOPLEFT", 176, -y - 2)
		track:SetSize(210, 10)
		local fill = card:CreateTexture(nil, "ARTWORK", nil, 2)
		fill:SetColorTexture(OM.BARFILL[1], OM.BARFILL[2], OM.BARFILL[3])
		fill:SetPoint("TOPLEFT", card, "TOPLEFT", 176, -y - 2)
		fill:SetSize(1, 10)
		local val = OM.Label(card, 11, "", ink[1], ink[2], ink[3], "RIGHT")
		val:SetPoint("TOPRIGHT", card, "TOPRIGHT", -16, -y)
		val:SetWidth(110)
		return { lab = lab, fill = fill, val = val }
	end
	local function SetBar(b, value, max, text)
		local frac = 0
		if max and max > 0 then frac = math.min(1, (value or 0) / max) end
		if b.fill then
			if frac <= 0 then
				pcall(b.fill.Hide, b.fill)
			else
				pcall(b.fill.Show, b.fill)
				pcall(b.fill.SetWidth, b.fill, math.max(1, math.floor(210 * frac)))
			end
		end
		if b.val then b.val:SetText(text or "") end
	end

	local rosterCard = OM.Card(child, 24, -72, -24, -(72 + 196))
	local rosterTitle = OM.Label(rosterCard, 12, "Roster", ink[1], ink[2], ink[3], "LEFT", nil, true)
	rosterTitle:SetPoint("TOPLEFT", rosterCard, "TOPLEFT", 16, -10)
	local rosterTotal = OM.Label(rosterCard, 11, "", sub[1], sub[2], sub[3])
	rosterTotal:SetPoint("TOPLEFT", rosterCard, "TOPLEFT", 92, -11)
	local levelBars = {}
	for i, bname in ipairs({ "1-9", "10-19", "20-29", "30-39", "40-49", "50-59", "60" }) do
		levelBars[i] = Bar(rosterCard, 34 + (i - 1) * 22, "Level " .. bname)
	end

	local classCard = OM.Card(child, 24, -496, -24, -(496 + 196))
	local classTitle = OM.Label(classCard, 12, "Classes", ink[1], ink[2], ink[3], "LEFT", nil, true)
	classTitle:SetPoint("TOPLEFT", classCard, "TOPLEFT", 16, -10)
	local classHint = OM.Label(classCard, 11, "online of total per class", sub[1], sub[2], sub[3])
	classHint:SetPoint("TOPLEFT", classCard, "TOPLEFT", 92, -11)
	local classBars = {}
	for i = 1, 7 do classBars[i] = Bar(classCard, 34 + (i - 1) * 22, "") end

	local actCard = OM.Card(child, 24, -284, -24, -(284 + 196))
	local actTitle = OM.Label(actCard, 12, "Activity (last online)", ink[1], ink[2], ink[3], "LEFT", nil, true)
	actTitle:SetPoint("TOPLEFT", actCard, "TOPLEFT", 16, -10)
	local actTotal = OM.Label(actCard, 11, "", sub[1], sub[2], sub[3])
	actTotal:SetPoint("TOPLEFT", actCard, "TOPLEFT", 206, -11)
	local actBars = {}
	for i, bname in ipairs({ "Online now", "< 1 day ago", "1-7 days ago", "7-30 days ago", "30+ days ago" }) do
		actBars[i] = Bar(actCard, 40 + (i - 1) * 22, bname)
	end
	local actHint = OM.Label(actCard, 10, "bars show online share of each group", sub[1], sub[2], sub[3])
	actHint:SetPoint("TOPLEFT", actCard, "TOPLEFT", 16, -160)

	local tenCard = OM.Card(child, 24, -708, -24, -(708 + 232))
	local tenTitle = OM.Label(tenCard, 12, "Tenure & movement", ink[1], ink[2], ink[3], "LEFT", nil, true)
	tenTitle:SetPoint("TOPLEFT", tenCard, "TOPLEFT", 16, -10)
	local tenTotal = OM.Label(tenCard, 11, "", sub[1], sub[2], sub[3])
	tenTotal:SetPoint("TOPLEFT", tenCard, "TOPLEFT", 196, -11)
	local auditLab = OM.Label(tenCard, 10, "", sub[1], sub[2], sub[3])
	auditLab:SetPoint("TOPLEFT", tenCard, "TOPLEFT", 16, -34)
	local tenBars = {}
	for i, bname in ipairs({ "< 30 days", "30-90 days", "90-180 days", "180+ days", "Not tracked yet" }) do
		tenBars[i] = Bar(tenCard, 58 + (i - 1) * 22, bname)
	end
	local tenHint = OM.Label(tenCard, 10, "tenure banked from roster reads (first seen by this addon)", sub[1], sub[2], sub[3])
	tenHint:SetPoint("TOPLEFT", tenCard, "TOPLEFT", 16, -196)

	local combatCard = OM.Card(child, 24, -956, -24, -(956 + 196))
	local combatTitle = OM.Label(combatCard, 12, "Kill board", ink[1], ink[2], ink[3], "LEFT", nil, true)
	combatTitle:SetPoint("TOPLEFT", combatCard, "TOPLEFT", 16, -10)
	local combatTotal = OM.Label(combatCard, 11, "", sub[1], sub[2], sub[3])
	combatTotal:SetPoint("TOPLEFT", combatCard, "TOPLEFT", 118, -11)
	local hunterBars = {}
	for i = 1, 5 do hunterBars[i] = Bar(combatCard, 44 + (i - 1) * 22, "") end
	local huntHint = OM.Label(combatCard, 10, "top hunters by kills on the current board", sub[1], sub[2], sub[3])
	huntHint:SetPoint("TOPLEFT", combatCard, "TOPLEFT", 16, -160)

	local function DynBars(card, count, startY)
		local bars = {}
		for i = 1, count do bars[i] = Bar(card, startY + (i - 1) * 22, "") end
		return bars
	end
	local function FillDyn(bars, list, maxVal, fmtText)
		for i = 1, #bars do
			local e = list[i]
			if e then
				bars[i].lab:SetText(e.label)
				SetBar(bars[i], e.value, maxVal, fmtText(e))
			else
				bars[i].lab:SetText("")
				SetBar(bars[i], 0, 0, "")
			end
		end
	end
	local function CardTitle(card, text)
		local t = OM.Label(card, 12, text, ink[1], ink[2], ink[3], "LEFT", nil, true)
		t:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -10)
		return t
	end

	local ranksCard = OM.Card(child, 24, -1168, -24, -(1168 + 196))
	CardTitle(ranksCard, "Ranks")
	local rankBars = DynBars(ranksCard, 6, 34)

	local wealthCard = OM.Card(child, 24, -1380, -24, -(1380 + 232))
	CardTitle(wealthCard, "Guild bank & achievements")
	local bankLab = OM.Label(wealthCard, 11, "", ink[1], ink[2], ink[3])
	bankLab:SetPoint("TOPLEFT", wealthCard, "TOPLEFT", 16, -36)
	local achLab = OM.Label(wealthCard, 11, "", sub[1], sub[2], sub[3])
	achLab:SetPoint("TOPLEFT", wealthCard, "TOPLEFT", 16, -58)
	local achBars = DynBars(wealthCard, 5, 86)

	local altCard = OM.Card(child, 24, -1628, -24, -(1628 + 196))
	CardTitle(altCard, "Alt families (same surname)")
	local altLab = OM.Label(altCard, 11, "", sub[1], sub[2], sub[3])
	altLab:SetPoint("TOPLEFT", altCard, "TOPLEFT", 16, -36)
	local altBars = DynBars(altCard, 5, 62)

	local dangerCard = OM.Card(child, 24, -1840, -24, -(1840 + 348))
	CardTitle(dangerCard, "Danger zones")
	local zoneBars = DynBars(dangerCard, 6, 40)
	local kcTitle = OM.Label(dangerCard, 12, "Killer classes", ink[1], ink[2], ink[3], "LEFT", nil, true)
	kcTitle:SetPoint("TOPLEFT", dangerCard, "TOPLEFT", 16, -190)
	local kcBars = DynBars(dangerCard, 5, 214)

	local layerCard = OM.Card(child, 24, -2204, -24, -(2204 + 196))
	CardTitle(layerCard, "Kill layers")
	local layerBars = DynBars(layerCard, 5, 40)
	local layerHint = OM.Label(layerCard, 10, "", sub[1], sub[2], sub[3])
	layerHint:SetPoint("TOPLEFT", layerCard, "TOPLEFT", 16, -152)

	local gainsCard = OM.Card(child, 24, -2416, -24, -(2416 + 196))
	CardTitle(gainsCard, "Level gains (since tracked)")
	local gainBars = DynBars(gainsCard, 5, 40)

	local peaksCard = OM.Card(child, 24, -2628, -24, -(2628 + 232))
	CardTitle(peaksCard, "Online peaks (avg by 3h block)")
	local peakBars = {}
	for i = 0, 7 do
		peakBars[i + 1] = Bar(peaksCard, 40 + i * 20, string.format("%02d-%02d", i * 3, i * 3 + 2))
	end
	local peakHint = OM.Label(peaksCard, 10, "sampled on officer log reads - builds up over days", sub[1], sub[2], sub[3])
	peakHint:SetPoint("TOPLEFT", peaksCard, "TOPLEFT", 16, -204)

	local cohortCard = OM.Card(child, 24, -2876, -24, -(2876 + 150))
	CardTitle(cohortCard, "Retention cohorts (still here)")
	local cohBars = DynBars(cohortCard, 4, 40)

	local poolCard = OM.Card(child, 24, -3042, -24, -(3042 + 196))
	CardTitle(poolCard, "Monthly prize pool")
	local poolBars = DynBars(poolCard, 6, 40)

	local statsLastDraw = -9999
	local function RefreshStats()
		pcall(BankGuildRoster)
		local total, online = 0, 0
		local lvlTot, lvlOn = {}, {}
		for i = 1, 7 do lvlTot[i] = 0 lvlOn[i] = 0 end
		local presentKeys, actB = {}, { 0, 0, 0, 0, 0 }
		local sumLvl, maxLvlCount = 0, 0
		local rankCounts, rankIdxOf, surCounts, surNames = {}, {}, {}, {}
		local achSum, achList = 0, {}
		local clsTot, clsOn = {}, {}
		local n = 0
		if type(GetNumGuildMembers) == "function" then
			local ok, v = pcall(GetNumGuildMembers)
			if ok and type(v) == "number" then n = v end
		end
		-- one shared row reader instead of a fresh pcall closure per member
		local function ReadRosterRow(i)
			local _nm, _rk, _ri, _lvl, _cls, _zone, _note, _off, _on, _st, _cf, _ap, _dk, _last =
				GetGuildRosterInfo(i)
			return _nm, _lvl, _cls, _on, _last, _rk, _ri, _ap
		end
		for i = 1, n do
			local okR, nm, lvl, cls, isOn, lastSec, rankNm, rankIdx, achPts =
				pcall(ReadRosterRow, i)
			if not okR then nm = nil end
			if nm then
				total = total + 1
				local onNow = isOn == true
				if onNow then online = online + 1 end
				local pk = SweepKey(nm)
				if pk then presentKeys[pk] = true end
				local rn = (type(rankNm) == "string" and rankNm ~= "") and rankNm
					or ("Rank " .. tostring(rankIdx or "?"))
				rankCounts[rn] = (rankCounts[rn] or 0) + 1
				if rankIdxOf[rn] == nil then rankIdxOf[rn] = tonumber(rankIdx) or 99 end
				local ap = tonumber(achPts) or 0
				achSum = achSum + ap
				if ap > 0 then achList[#achList + 1] = { label = nm, value = ap, text = tostring(ap) } end
				local sur = nm:match("%s(%S+)$")
				if sur then
					local sk = sur:lower()
					surCounts[sk] = (surCounts[sk] or 0) + 1
					surNames[sk] = sur
				end
				local ls = tonumber(lastSec)
				local ab = 5
				if onNow then
					ab = 1
				elseif ls then
					ab = (ls < 86400 and 2) or (ls < 7 * 86400 and 3) or (ls < 30 * 86400 and 4) or 5
				end
				actB[ab] = (actB[ab] or 0) + 1
				sumLvl = sumLvl + (tonumber(lvl) or 0)
				if (tonumber(lvl) or 0) >= 60 then maxLvlCount = maxLvlCount + 1 end
				local L = tonumber(lvl) or 0
				local bi = (L <= 9 and 1) or (L <= 19 and 2) or (L <= 29 and 3)
					or (L <= 39 and 4) or (L <= 49 and 5) or (L <= 59 and 6) or 7
				lvlTot[bi] = lvlTot[bi] + 1
				if onNow then lvlOn[bi] = lvlOn[bi] + 1 end
				if type(cls) == "string" and cls ~= "" then
					clsTot[cls] = (clsTot[cls] or 0) + 1
					if onNow then clsOn[cls] = (clsOn[cls] or 0) + 1 end
				end
			end
		end
		rosterTotal:SetText(total > 0
			and string.format("%d members - %d online now", total, online) or "no roster data")
		for i = 1, 7 do
			SetBar(levelBars[i], lvlOn[i], lvlTot[i], (lvlOn[i] or 0) .. "/" .. (lvlTot[i] or 0))
		end
		actTotal:SetText(total > 0
			and string.format("avg level %d - %d at max level", math.floor(sumLvl / total), maxLvlCount) or "")
		for i = 1, 5 do
			SetBar(actBars[i], actB[i], total, tostring(actB[i] or 0))
		end
		local classes = {}
		for c, ct in pairs(clsTot) do
			classes[#classes + 1] = { name = c, tot = ct, on = clsOn[c] or 0 }
		end
		table.sort(classes, function(a, b)
			if a.tot ~= b.tot then return a.tot > b.tot end
			return a.name < b.name
		end)
		for i = 1, 7 do
			local c = classes[i]
			if c then
				classBars[i].lab:SetText(c.name)
				SetBar(classBars[i], c.on, c.tot, c.on .. "/" .. c.tot)
			else
				classBars[i].lab:SetText("")
				SetBar(classBars[i], 0, 0, "")
			end
		end

		local rankList = {}
		for rn, ct in pairs(rankCounts) do
			rankList[#rankList + 1] = { label = rn, value = ct, text = tostring(ct), idx = rankIdxOf[rn] or 99 }
		end
		table.sort(rankList, function(a, b)
			if a.idx ~= b.idx then return a.idx < b.idx end
			return a.label < b.label
		end)
		FillDyn(rankBars, rankList, total, function(e) return e.text end)

		local bankText = "Guild bank: unavailable"
		if type(GetGuildBankMoney) == "function" then
			local okB, vB = pcall(GetGuildBankMoney)
			local bv = tonumber(vB)
			if okB and bv then
				bankText = string.format("Guild bank: %dg %ds",
					math.floor(bv / 10000), math.floor((bv % 10000) / 100))
			end
		end
		bankLab:SetText(bankText)
		achLab:SetText(total > 0
			and string.format("Achievements: %d total - %d average", achSum, math.floor(achSum / total))
			or "Achievements: no data")
		table.sort(achList, function(a, b)
			if a.value ~= b.value then return a.value > b.value end
			return a.label < b.label
		end)
		FillDyn(achBars, achList, achList[1] and achList[1].value or 0, function(e) return e.text end)

		local surList, famCount, famMembers = {}, 0, 0
		for sk, ct in pairs(surCounts) do
			if ct >= 2 then
				famCount = famCount + 1
				famMembers = famMembers + ct
				surList[#surList + 1] = { label = surNames[sk] or sk, value = ct, text = tostring(ct) }
			end
		end
		table.sort(surList, function(a, b)
			if a.value ~= b.value then return a.value > b.value end
			return a.label < b.label
		end)
		altLab:SetText(string.format("%d surnames with multiple members - %d members in alt families",
			famCount, famMembers))
		FillDyn(altBars, surList, surList[1] and surList[1].value or 0, function(e) return e.text end)

		local gs = type(OlympusMytikasDB) == "table" and OlympusMytikasDB.guildStats or nil
		local members = type(gs) == "table" and type(gs.members) == "table" and gs.members or {}
		local nowE = EpochNow()
		local trackedBank, leftCount = 0, 0
		local tenB = { 0, 0, 0, 0, 0 }
		for k, m in pairs(members) do
			if type(m) == "table" then
				trackedBank = trackedBank + 1
				if m.leftAt then leftCount = leftCount + 1 end
				if presentKeys[k] then
					local age = m.first and (nowE - m.first) or nil
					if not age then
						tenB[5] = tenB[5] + 1
					elseif age < 30 * 86400 then
						tenB[1] = tenB[1] + 1
					elseif age < 90 * 86400 then
						tenB[2] = tenB[2] + 1
					elseif age < 180 * 86400 then
						tenB[3] = tenB[3] + 1
					else
						tenB[4] = tenB[4] + 1
					end
				end
			end
		end
		tenTotal:SetText(string.format("%d tracked - %d left (banked)", trackedBank, leftCount))
		local ac = type(gs) == "table" and type(gs.auditCounts) == "table" and gs.auditCounts or lastLogAudit
		auditLab:SetText(string.format("guild log audit this month: %d joins - %d leaves - %d promotions",
			ac.join or 0, ac.leave or 0, ac.promote or 0))
		for i = 1, 5 do
			SetBar(tenBars[i], tenB[i], math.max(1, total), tostring(tenB[i] or 0))
		end

		local gainList = {}
		for k, m in pairs(members) do
			if type(m) == "table" and presentKeys[k] and m.firstLevel and m.level then
				local g = m.level - m.firstLevel
				if g > 0 then
					gainList[#gainList + 1] = { label = m.name or k, value = g, text = "+" .. g }
				end
			end
		end
		table.sort(gainList, function(a, b)
			if a.value ~= b.value then return a.value > b.value end
			return a.label < b.label
		end)
		FillDyn(gainBars, gainList, gainList[1] and gainList[1].value or 0, function(e) return e.text end)

		local hours = type(gs) == "table" and type(gs.hours) == "table" and gs.hours or {}
		local peakList, peakMax = {}, 0
		for b = 0, 7 do
			local hb = hours[b]
			local avg = 0
			if type(hb) == "table" and (hb.n or 0) > 0 then
				avg = math.floor((hb.sum or 0) / hb.n + 0.5)
			end
			if avg > peakMax then peakMax = avg end
			peakList[#peakList + 1] = { label = string.format("%02d-%02d", b * 3, b * 3 + 2),
				value = avg, text = tostring(avg) }
		end
		for i = 1, #peakBars do
			local e = peakList[i]
			if e then SetBar(peakBars[i], e.value, peakMax, e.text) end
		end

		local cohTot, cohPres = { 0, 0, 0, 0 }, { 0, 0, 0, 0 }
		for k, m in pairs(members) do
			if type(m) == "table" and m.first then
				local age = nowE - m.first
				local ci = (age < 30 * 86400 and 1) or (age < 90 * 86400 and 2)
					or (age < 180 * 86400 and 3) or 4
				cohTot[ci] = cohTot[ci] + 1
				if presentKeys[k] then cohPres[ci] = cohPres[ci] + 1 end
			end
		end
		local cohLabels = { "< 30 days", "30-90 days", "90-180 days", "180+ days" }
		for i = 1, 4 do
			cohBars[i].lab:SetText(cohLabels[i])
			if cohTot[i] > 0 then
				local pct = math.floor(cohPres[i] * 100 / cohTot[i] + 0.5)
				SetBar(cohBars[i], cohPres[i], cohTot[i],
					string.format("%d/%d (%d%%)", cohPres[i], cohTot[i], pct))
			else
				SetBar(cohBars[i], 0, 0, "")
			end
		end

		local tracked, live, perm, funded = 0, 0, 0, 0
		local zoneCounts, zoneNames, classCounts, layerCounts = {}, {}, {}, {}
		local unknownLayers = 0
		local hunters = {}
		local db = rawget(_G, "KillOnSightDB")
		local scopes = type(db) == "table" and db.scopes or nil
		if type(scopes) == "table" then
			for _, sc in pairs(scopes) do
				local entries = type(sc) == "table" and sc.entries or nil
				if type(entries) == "table" then
					for _, e in pairs(entries) do
						if type(e) == "table" then
							tracked = tracked + 1
							local f = tonumber(e.funded) or 0
							funded = funded + f
							if f > 0 and not e.paid and not e.refunded and not e.refundDue then
								live = live + 1
							end
							if e.kos then perm = perm + 1 end
							for _, who in ipairs(e.claims or {}) do
								hunters[who] = (hunters[who] or 0) + 1
							end
							if type(e.spot) == "table" and e.spot.map then
								local zid = tostring(e.spot.map)
								zoneCounts[zid] = (zoneCounts[zid] or 0) + 1
								if not zoneNames[zid] then
									local zn = nil
									if type(C_Map) == "table" and type(C_Map.GetMapInfo) == "function" then
										local okZ, info = pcall(C_Map.GetMapInfo, e.spot.map)
										if okZ and type(info) == "table" then zn = info.name end
									end
									zoneNames[zid] = zn or ("Map " .. zid)
								end
							end
							if type(e.class) == "string" and e.class ~= "" then
								classCounts[e.class] = (classCounts[e.class] or 0) + 1
							end
						end
					end
				end
			end
		end
		-- Kill layers belong to the death feed, never to the board rows: every guild death carries
		-- the layer its victim's client could read at that moment, so every member running the
		-- addon feeds this chart. A board row only gains a layer when a bounty is started from that
		-- fresh kill, which is why counting board rows marked the whole history as unknown.
		local seenDeaths = {}
		for _, sc in pairs(type(scopes) == "table" and scopes or {}) do
			local list = type(sc) == "table" and sc.deaths or nil
			if type(list) == "table" then
				for _, d in ipairs(list) do
					if type(d) == "table" then
						local key = tostring(d.at or "") .. "|" .. tostring(d.kguid or "") .. "|" .. tostring(d.vname or "")
						if not seenDeaths[key] then
							seenDeaths[key] = true
							local lay = type(OM.LayerPart) == "function" and OM.LayerPart(d.klayer) or nil
							if lay == "UNKNOWN" or lay == "0" then lay = nil end
							if lay then
								layerCounts[lay] = (layerCounts[lay] or 0) + 1
							else
								unknownLayers = unknownLayers + 1
							end
						end
					end
				end
			end
		end
		combatTotal:SetText(string.format("%d tracked - %d live - %d permanent - %dg funded",
			tracked, live, perm, math.floor(funded / 10000)))
		local board = {}
		for who, ct in pairs(hunters) do board[#board + 1] = { name = who, n = ct } end
		table.sort(board, function(a, b)
			if a.n ~= b.n then return a.n > b.n end
			return tostring(a.name) < tostring(b.name)
		end)
		for i = 1, 5 do
			local e = board[i]
			if e then
				hunterBars[i].lab:SetText(type(OM.ShortName) == "function" and OM.ShortName(tostring(e.name)) or tostring(e.name))
				SetBar(hunterBars[i], e.n, board[1].n,
					tostring(e.n) .. (e.n == 1 and " kill" or " kills"))
			else
				hunterBars[i].lab:SetText("")
				SetBar(hunterBars[i], 0, 0, "")
			end
		end
		local zoneList = {}
		for zid, ct in pairs(zoneCounts) do
			zoneList[#zoneList + 1] = { label = zoneNames[zid] or ("Map " .. zid),
				value = ct, text = tostring(ct) }
		end
		table.sort(zoneList, function(a, b)
			if a.value ~= b.value then return a.value > b.value end
			return a.label < b.label
		end)
		FillDyn(zoneBars, zoneList, zoneList[1] and zoneList[1].value or 0, function(e) return e.text end)

		local kcList = {}
		for c, ct in pairs(classCounts) do
			kcList[#kcList + 1] = { label = c, value = ct, text = tostring(ct) }
		end
		table.sort(kcList, function(a, b)
			if a.value ~= b.value then return a.value > b.value end
			return a.label < b.label
		end)
		FillDyn(kcBars, kcList, kcList[1] and kcList[1].value or 0, function(e) return e.text end)

		local layList = {}
		for lk, ct in pairs(layerCounts) do
			layList[#layList + 1] = { label = "Layer " .. lk, value = ct, text = tostring(ct) }
		end
		table.sort(layList, function(a, b)
			if a.value ~= b.value then return a.value > b.value end
			return a.label < b.label
		end)
		if layList[1] == nil and unknownLayers > 0 then
			-- nothing readable yet: the chart says so instead of staying blank
			layList[1] = { label = "Unknown layer", value = unknownLayers, text = tostring(unknownLayers) }
		end
		FillDyn(layerBars, layList, layList[1] and layList[1].value or 0, function(e) return e.text end)
		local knownLayers = 0
		for _, ct in pairs(layerCounts) do knownLayers = knownLayers + ct end
		layerHint:SetText(string.format("%d guild deaths - %d with a layer - %d unknown",
			knownLayers + unknownLayers, knownLayers, unknownLayers))

		local poolList, poolMax = {}, 0
		local mkNow = MonthKey()
		local yy = tonumber(tostring(mkNow):sub(1, 4)) or 0
		local mm = tonumber(tostring(mkNow):sub(6, 7)) or 0
		if yy > 0 and mm > 0 then
			for back = 5, 0, -1 do
				local tm, ty = mm - back, yy
				while tm <= 0 do tm = tm + 12 ty = ty - 1 end
				local key = string.format("%04d-%02d", ty, tm)
				local pv = 0
				if type(OM.FundForMonth) == "function" then
					local okP, vP = pcall(OM.FundForMonth, key)
					if okP then pv = math.floor((tonumber(vP) or 0) / 10000) end
				end
				if pv > poolMax then poolMax = pv end
				poolList[#poolList + 1] = { label = key, value = pv, text = pv .. "g" }
			end
		end
		FillDyn(poolBars, poolList, poolMax, function(e) return e.text end)
		statsLastDraw = VerNow()
	end
	-- Reopening the tab (or the window) re-fires OnShow: a full rebuild of
	-- the snapshot (roster walk, every sort, board + death-feed scans) inside
	-- 15s of the last one is wasted work, so the drawn numbers stand. And the
	-- rebuild runs 0.1s later, so the page paints before the heavy loop.
	local statsRefreshPending = false
	local function RefreshStatsSoon(force)
		local nowS = VerNow()
		if not force and nowS - statsLastDraw < 15 then return end
		if statsRefreshPending then return end
		statsRefreshPending = true
		if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			C_Timer.After(0.1, function()
				statsRefreshPending = false
				pcall(RefreshStats)
			end)
		else
			statsRefreshPending = false
			pcall(RefreshStats)
		end
	end
	p:SetScript("OnShow", function() RefreshStatsSoon() end)
	RefreshStatsSoon(true)
end)

-- ---- guild bank snapshot page (officers only) --------------------------------
OM.RegisterPage("bank", function(p)
	local ink, sub = OM.INK, OM.SUB
	local sf = CreateFrame("ScrollFrame", nil, p)
	sf:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
	sf:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
	local child = CreateFrame("Frame", nil, sf)
	child:SetSize(560, 3000)
	child:SetPoint("TOPLEFT", sf, "TOPLEFT", 0, 0)
	if sf.SetScrollChild then pcall(sf.SetScrollChild, sf, child) end
	sf:SetScript("OnMouseWheel", function(self, delta)
		local hh = (child.GetHeight and child:GetHeight()) or 3000
		local fh = (self.GetHeight and self:GetHeight()) or 700
		local maxScroll = math.max(0, hh - fh)
		local cur = (self.GetVerticalScroll and self:GetVerticalScroll()) or 0
		if self.SetVerticalScroll then
			pcall(self.SetVerticalScroll, self, math.max(0, math.min(maxScroll, cur - delta * 30)))
		end
	end)

	local title = OM.Label(child, 16, "Guild bank", ink[1], ink[2], ink[3], "LEFT", nil, true)
	title:SetPoint("TOPLEFT", child, "TOPLEFT", 24, -30)
	local note = OM.Label(child, 10, "snapshot synced by officers who open the guild bank", sub[1], sub[2], sub[3])
	note:SetPoint("TOPLEFT", child, "TOPLEFT", 24, -52)
	local infoLab = OM.Label(child, 11, "", sub[1], sub[2], sub[3])
	infoLab:SetPoint("TOPLEFT", child, "TOPLEFT", 24, -76)
	local goldLab = OM.Label(child, 11, "", ink[1], ink[2], ink[3], "LEFT", nil, true)
	goldLab:SetPoint("TOPLEFT", child, "TOPLEFT", 24, -98)
	local diagLab = OM.Label(child, 10, "", sub[1], sub[2], sub[3])
	diagLab:SetPoint("TOPLEFT", child, "TOPLEFT", 24, -120)

	local RefreshBank
	local selectedTab = 1
	local QUALITY = {
		[0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 },
		[2] = { 0.12, 0.85, 0.35 }, [3] = { 0.25, 0.55, 1 },
		[4] = { 0.75, 0.45, 1 }, [5] = { 1, 0.55, 0.15 },
	}
	local SLOT_GREY = { 0.38, 0.40, 0.44 }
	local iconAsked = {}
	local slots = {}
	for i = 1, 98 do
		local f = CreateFrame("Frame", nil, child)
		f:SetSize(34, 34)
		local bg = f:CreateTexture(nil, "BACKGROUND", nil, 1)
		bg:SetAllPoints(f)
		bg:SetColorTexture(0.10, 0.10, 0.11, 1)
		local edges = {}
		local edgeDefs = {
			{ "TOPLEFT", "TOPRIGHT", 0, 0, 0, -1 },
			{ "BOTTOMLEFT", "BOTTOMRIGHT", 0, 1, 0, 0 },
			{ "TOPLEFT", "BOTTOMLEFT", 0, 0, 1, 0 },
			{ "TOPRIGHT", "BOTTOMRIGHT", -1, 0, 0, 0 },
		}
		for ei, e in ipairs(edgeDefs) do
			local line = f:CreateTexture(nil, "OVERLAY", nil, 3)
			line:SetColorTexture(SLOT_GREY[1], SLOT_GREY[2], SLOT_GREY[3])
			line:SetPoint("TOPLEFT", f, e[1], e[3], e[4])
			line:SetPoint("BOTTOMRIGHT", f, e[2], e[5], e[6])
			edges[ei] = line
		end
		local icon = f:CreateTexture(nil, "ARTWORK", nil, 2)
		icon:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -2)
		icon:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
		local cnt = OM.Label(f, 10, "", 1, 1, 1, "RIGHT")
		cnt:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 1)
		cnt:SetWidth(30)
		slots[i] = { frame = f, icon = icon, cnt = cnt, edges = edges }
	end
	local tabButtons = {}
	for i = 1, 8 do
		local b = OM.Button(child, tostring(i), 40, 26, i == 1 and "chip-on" or "chip")
		b:SetPoint("TOPLEFT", child, "TOPLEFT", 24 + (i - 1) * 44, -146)
		local tabNo = i
		b:SetScript("OnClick", function()
			selectedTab = tabNo
			if RefreshBank then pcall(RefreshBank) end
		end)
		tabButtons[i] = b
	end

	local function ClockStr(at)
		if type(date) == "function" and type(at) == "number" then
			local ok, v = pcall(date, "%H:%M", at)
			if ok and type(v) == "string" and v ~= "" then return v end
		end
		return "?"
	end

	-- Icon/name/quality resolution, the proven Olympus chain for this
	-- client: the capture's own icon first when it is a string path
	-- (Views.lua ItemIcon), then GetItemInfoInstant, then GetItemInfo's
	-- texture (string form), then C_Item.GetItemIconByID; names from
	-- C_Item.GetItemNameByID, then GetItemInfo. Synced rows carry only
	-- the item ID, so this runs on every draw and items whose data
	-- arrives later pop in via GET_ITEM_INFO_RECEIVED.
	local function BankItemIcon(it)
		local raw = it.tex
		if type(raw) == "string" and raw ~= "" and not raw:match("^%d+$") then
			return raw:find("\\", 1, true) and raw or ("Interface\\Icons\\" .. raw)
		end
		local iid = tonumber(it.itemId) or 0
		if iid > 0 then
			if type(GetItemInfoInstant) == "function" then
				local ok, _, _, _, _, icon = pcall(GetItemInfoInstant, iid)
				if ok and icon ~= nil and icon ~= "" then return icon end
			end
			if type(GetItemInfo) == "function" then
				local okG, g1, g2, g3, g4, g5, g6, g7, g8, g9, g10 = pcall(GetItemInfo, iid)
				if okG and type(g10) == "string" and g10 ~= "" then return g10 end
			end
			if type(C_Item) == "table" and type(C_Item.GetItemIconByID) == "function" then
				local ok, icon = pcall(C_Item.GetItemIconByID, iid)
				if ok and icon ~= nil and icon ~= "" then return icon end
				if type(C_Item.RequestLoadItemDataByID) == "function"
					and not iconAsked[iid] then
					iconAsked[iid] = true
					pcall(C_Item.RequestLoadItemDataByID, iid)
				end
			end
		end
		if type(raw) == "number" then return raw end
		if type(raw) == "string" and raw:match("^%d+$") then return tonumber(raw) end
		return "Interface\\Icons\\INV_Misc_QuestionMark"
	end
	local function BankItemName(it)
		local iid = tonumber(it.itemId) or 0
		if iid > 0 then
			if type(C_Item) == "table" and type(C_Item.GetItemNameByID) == "function" then
				local ok, n = pcall(C_Item.GetItemNameByID, iid)
				if ok and type(n) == "string" and n ~= "" then return n end
			end
			if type(GetItemInfo) == "function" then
				local ok, n = pcall(GetItemInfo, iid)
				if ok and type(n) == "string" and n ~= "" then return n end
			end
			if type(it.name) == "string" and it.name ~= ""
				and not it.name:match("^Item %d+$") then
				return it.name
			end
			return "#" .. iid
		end
		local nm = tostring(it.name or "")
		if nm ~= "" and not nm:match("^Item %d+$") then return nm end
		return "Item"
	end
	local function BankItemQuality(it)
		local q = tonumber(it.quality)
		if q and q > 0 then return q end
		local iid = tonumber(it.itemId) or 0
		if iid > 0 and type(GetItemInfo) == "function" then
			local ok, _, _, qq = pcall(GetItemInfo, iid)
			if ok then q = tonumber(qq) end
		end
		if q and q > 0 then return q end
		return 1
	end

	RefreshBank = function()
		-- capture only while the real bank is open: the settle path (which
		-- runs on close too) reaches BankSnapshotNow directly, but icon/name
		-- resolutions and received "J" chunks used to re-run the full
		-- 98-slot capture scan here against a closed bank, every burst
		if bankOpen then pcall(BankSnapshotNow) end
		local gs = GStats()
		local snap = gs.bankItems
		local money = gs.bankMoney
		if type(snap) == "table" and type(snap.items) == "table" then
			infoLab:SetText(string.format("snapshot as of %s by %s - %d items",
				ClockStr(snap.at), tostring(snap.by or "?"), #snap.items))
		else
			infoLab:SetText("no snapshot yet - an officer must open the guild bank once")
		end
		if type(money) == "table" and type(money.amount) == "number" then
			goldLab:SetText(string.format("Guild bank gold: %dg %ds (as of %s by %s)",
				math.floor(money.amount / 10000), math.floor((money.amount % 10000) / 100),
				ClockStr(money.at), tostring(money.by or "?")))
		else
			goldLab:SetText("Guild bank gold: unavailable yet")
		end
		local dbg2 = gs.bankDebug
		if type(dbg2) == "table" then
			diagLab:SetText(string.format(
				"try here %s: tabs %d, bank %s, tab %d, captured [%s], %d items, %d ids",
				ClockStr(dbg2.at), dbg2.tabs or 0, dbg2.frame and "open" or "closed",
				dbg2.current or 0, tostring(dbg2.captured or dbg2.stage or "-"),
				dbg2.items or dbg2.found or 0, dbg2.ids or 0))
		else
			diagLab:SetText("no capture attempt yet - open the real guild bank")
		end
		local tabList, bySlot = {}, {}
		local effTabs = BankTabCount()
		if type(snap) == "table" and type(snap.items) == "table" then
			for _, it in ipairs(snap.items) do
				if it.tab and it.tab > effTabs then effTabs = it.tab end
			end
		end
		if selectedTab > effTabs then effTabs = selectedTab end
		if effTabs < 1 then effTabs = 1 end
		for t = 1, effTabs do tabList[t] = t end
		if selectedTab < 1 or selectedTab > effTabs then selectedTab = tabList[1] or 1 end
		for i = 1, #tabButtons do
			local b = tabButtons[i]
			if tabList[i] then
				if b.Show then pcall(b.Show, b) end
				pcall(b.SetText, b, tostring(tabList[i]))
				if b.SetStyle then
					pcall(b.SetStyle, b, tabList[i] == selectedTab and "chip-on" or "chip")
				end
			else
				if b.Hide then pcall(b.Hide, b) end
			end
		end
		if type(snap) == "table" and type(snap.items) == "table" then
			for _, it in ipairs(snap.items) do
				if it.tab == selectedTab and tonumber(it.slot) then
					local si = math.floor(tonumber(it.slot))
					if si >= 1 and si <= 98 then bySlot[si] = it end
				end
			end
		end
		for i = 1, 98 do
			local s = slots[i]
			local col = (i - 1) % 14
			local row = math.floor((i - 1) / 14)
			s.frame:SetPoint("TOPLEFT", child, "TOPLEFT", 24 + col * 36, -(184 + row * 36))
			local it = bySlot[i]
			local qc = (it and QUALITY[BankItemQuality(it)]) or SLOT_GREY
			for _, line in ipairs(s.edges) do
				pcall(line.SetColorTexture, line, qc[1], qc[2], qc[3])
			end
			if it then
				local texArg = BankItemIcon(it)
				pcall(s.icon.Show, s.icon)
				if texArg and texArg ~= "" then pcall(s.icon.SetTexture, s.icon, texArg) end
				local cntN = tonumber(it.count) or 1
				s.cnt:SetText(cntN > 1 and tostring(cntN) or "")
				local dispName = BankItemName(it)
				if OM.Tip then
					pcall(OM.Tip, s.frame, dispName,
						string.format("%dx in the guild bank", cntN))
				end
			else
				pcall(s.icon.Hide, s.icon)
				s.cnt:SetText("")
			end
		end
		if child.SetHeight then
			pcall(child.SetHeight, child, 504)
		end
	end
	local lastBankAskAt = -9999
	p:SetScript("OnShow", function()
		pcall(RefreshBank)
		-- ask the guild for the freshest snapshot when the page opens, so a
		-- late login (or a bad local capture) repairs itself on the spot
		if IsOfficer() and type(C_Timer) == "table" then
			local nowS = VerNow()
			if nowS - lastBankAskAt >= 30 then
				lastBankAskAt = nowS
				SendVersion("R\t" .. EpochNow(), "GUILD")
			end
		end
	end)
	-- The wire can fire this many times in a burst: one "J" per finished tab
	-- (twice per tab with the repeat pass) and GET_ITEM_INFO_RECEIVED once per
	-- resolved icon. A full 98-slot repaint per call was a visible hitch, so
	-- callers land on one redraw 0.1s later.
	local bankRefreshDirty = false
	OM.OnBankUpdated = function()
		if bankRefreshDirty then return end
		bankRefreshDirty = true
		if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			C_Timer.After(0.1, function()
				bankRefreshDirty = false
				pcall(RefreshBank)
			end)
		else
			bankRefreshDirty = false
			pcall(RefreshBank)
		end
	end
	pcall(RefreshBank)
end)

-- ---- the /mytikas and /omg shortcuts --------------------------------------
do
	SLASH_OLYMPUSMYTIKAS1 = "/mytikas"
	SLASH_OLYMPUSMYTIKAS2 = "/omg"
	SlashCmdList["OLYMPUSMYTIKAS"] = function(msg)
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
		elseif cmd == "stats" then
			if IsOfficer() then OM.Show("stats") else OM.Say("guild statistics are on the Leadership tab (guild master and Valar only)") end
		elseif cmd == "bank" then
			if IsOfficer() then OM.Show("bank") else OM.Say("the guild bank snapshot is on the Leadership tab (guild master and Valar only)") end
		elseif cmd == "bankicon" then
			local sayI = OM.SayDirect or OM.Say
			local function Q(s) if sayI then pcall(sayI, s) end end
			Q("bankicon: GetItemInfo=" .. type(GetItemInfo)
				.. " GetItemIcon=" .. type(GetItemIcon)
				.. " C_Item=" .. type(C_Item)
				.. " C_Item.GetItemInfo=" .. (type(C_Item) == "table" and type(C_Item.GetItemInfo) or "nil")
				.. " GetGuildBankItemLink=" .. type(GetGuildBankItemLink))
			local gsI = GStats()
			local its = type(gsI.bankItems) == "table" and gsI.bankItems.items or nil
			if type(its) ~= "table" or #its == 0 then
				Q("bankicon: no stored items")
			else
				for i = 1, math.min(3, #its) do
					local it = its[i]
					local iid = tonumber(it.itemId) or 0
					local a = { pcall(GetItemInfo, iid) }
					local b = { pcall(GetItemInfo, tostring(iid)) }
					local c = { pcall(GetItemInfo, tostring(it.name or "")) }
					local d = { pcall(GetItemInfo, "|Hitem:" .. iid .. "|h") }
					local e = { pcall(GetItemIcon, iid) }
					Q(string.format("bankicon %d: name=%s tex=%s (%s) iid=%d link=%s",
						i, tostring(it.name or "?"), tostring(it.tex or ""), type(it.tex), iid,
						type(it.link) == "string" and "yes" or "no"))
					Q(string.format("bankicon %d: id->%s icon=%s | strid->%s icon=%s | name->%s icon=%s | link->%s icon=%s | GI->%s",
						i, tostring(a[2]), tostring(a[11]),
						tostring(b[2]), tostring(b[11]),
						tostring(c[2]), tostring(c[11]),
						tostring(d[2]), tostring(d[11]),
						tostring(e[2])))
				end
			end
		elseif cmd == "bankdebug" then
			local sayD = OM.SayDirect or OM.Say
			local function P(s) if sayD then pcall(sayD, s) end end
			P("bankdebug: GetNumGuildBankTabs=" .. type(GetNumGuildBankTabs)
				.. " count=" .. BankTabCount())
			P("bankdebug: GetGuildBankItemInfo=" .. type(GetGuildBankItemInfo)
				.. " GetCurrentGuildBankTab=" .. type(GetCurrentGuildBankTab)
				.. " GuildBankFrame=" .. type(GuildBankFrame))
			if type(GetGuildBankItemInfo) == "function" and BankTabCount() > 0 then
				local okP, t1, c1 = pcall(GetGuildBankItemInfo, 1, 1)
				P("bankdebug tab1 slot1: ok=" .. tostring(okP)
					.. " tex=" .. tostring(t1) .. " count=" .. tostring(c1))
			end
			local gsD = GStats()
			local snapD = gsD.bankItems
			P("bankdebug: snapshot="
				.. (type(snapD) == "table" and type(snapD.items) == "table"
					and (#snapD.items .. " items by " .. tostring(snapD.by)) or "none"))
			local dD = gsD.bankDebug
			if type(dD) == "table" then
				P(string.format("bankdebug: last try tabs=%d frame=%s current=%d captured=[%s] items=%d",
					dD.tabs or 0, dD.frame and "open" or "closed", dD.current or 0,
					tostring(dD.captured or dD.stage or "-"), dD.items or 0))
			end
		elseif cmd == "officers" or cmd == "installcheck" then
			if IsOfficer() then OM.Show("officers") else OM.Say("the Leadership tab is for the guild master and Valar only") end
		elseif cmd == "track" then
			TrackCommand(full:match("^%s*%S+%s+(%S*)") or "")
		elseif cmd == "version" or cmd == "ver" then
			VersionCommand(full:match("^%s*%S+%s+(%S*)") or "")
		elseif cmd == "dark" then
			if type(OM.ToggleDarkMode) == "function" then
				OM.ToggleDarkMode(full:match("^%s*%S+%s+(%S*)") or "")
			else
				OM.Say("dark mode is not loaded - restart the game")
			end
		elseif cmd == "dragons" then
			if type(OM.RankDragons) == "table" and type(OM.RankDragons.Command) == "function" then
				OM.RankDragons.Command(full:match("^%s*%S+%s+(.*)$") or "")
			else
				OM.Say("rank dragons are not loaded - restart the game")
			end
		elseif cmd == "hidden" or cmd == "chat" then
			OM.Say("hidden Olympus addon messages (oldest first):")
			if #hiddenChat == 0 then
				OM.Say("(none)")
			else
				for i = 1, #hiddenChat do OM.Say(hiddenChat[i]) end
			end
		else
			OM.Show(OlympusMytikasDB and OlympusMytikasDB.lastTab or "guide")
		end
	end
end

-- Recruit and KoS register their slash commands after this file loads, so wrap
-- them again once PLAYER_LOGIN has seen every addon in the folder.
WrapCommands()

local parityFrame = CreateFrame("Frame")
OlympusMytikasEventFrame = parityFrame
parityFrame:RegisterEvent("ADDON_LOADED")
parityFrame:RegisterEvent("PLAYER_LOGIN")
parityFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
parityFrame:RegisterEvent("CHAT_MSG_ADDON")
parityFrame:RegisterEvent("GUILD_EVENT_LOG_UPDATE")
parityFrame:RegisterEvent("GUILD_ROSTER_UPDATE")
pcall(function() parityFrame:RegisterEvent("GUILD_BANK_UPDATE") end)
pcall(function() parityFrame:RegisterEvent("GUILDBAGSLOTS_CHANGED") end)
	pcall(function() parityFrame:RegisterEvent("GUILDBANKBAGSLOTS_CHANGED") end)
pcall(function() parityFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED") end)
pcall(function() parityFrame:RegisterEvent("GUILDBANKFRAME_OPENED") end)
pcall(function() parityFrame:RegisterEvent("GUILDBANKFRAME_CLOSED") end)
pcall(function() parityFrame:RegisterEvent("GUILDBANK_UPDATE_TABS") end)
pcall(function() parityFrame:RegisterEvent("GUILDBANK_UPDATE_MONEY") end)
pcall(function() parityFrame:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW") end)
pcall(function() parityFrame:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE") end)
parityFrame:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
	if event == "ADDON_LOADED" and a1 ~= "OlympusMytikas" then return end
	if event == "CHAT_MSG_ADDON" then
		if a1 == OFA_PREFIX then
			pcall(OnOFAPosition, a2, a4)
		elseif a1 == OPENMAP_PREFIX then
			pcall(OnOpenMapPosition, a2, a4)
		else
			pcall(OnVersionMessage, a1, a2, a3, a4)
		end
		return
	end
	if event == "GET_ITEM_INFO_RECEIVED" then
		if type(OM.OnBankUpdated) == "function" then pcall(OM.OnBankUpdated) end
		return
	end
	if event == "GUILDBANKFRAME_OPENED" then
		BankOpenedOnce()
		return
	end
	if event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and tonumber(a1) == guildBankerType then
		BankOpenedOnce()
		return
	end
	if event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and tonumber(a1) == guildBankerType then
		BankClosed()
		return
	end
	if event == "GUILDBANKFRAME_CLOSED" then
		BankClosed()
		return
	end
	if event == "GUILDBAGSLOTS_CHANGED" or event == "GUILDBANKBAGSLOTS_CHANGED" or event == "GUILDBANK_UPDATE_TABS"
		or event == "GUILDBANK_UPDATE_MONEY" or event == "GUILD_BANK_UPDATE" then
		BankChanged()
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
		if IsOfficer() and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			-- pull the latest bank snapshot on login (we may have been
			-- offline when it was broadcast)
			C_Timer.After(10, function()
				if IsOfficer() then SendVersion("R\t" .. EpochNow(), "GUILD") end
			end)
		end
		pcall(StartBankPushTicker)
		if IsOfficer() and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			-- push our stored snapshot shortly after login, so anyone who
			-- logged in earlier (and missed the last capture) catches up
			C_Timer.After(15, function()
				if IsOfficer() then SendStoredBankSnapshot(true) end
			end)
		end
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
		-- bank capture is event/settle driven (see BankOpened/BankChanged)
	end
	if event == "ADDON_LOADED" or event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
		WrapCommands()
		RegisterVersionPrefix()
		pcall(ReadGuildLog)
	end
end)
