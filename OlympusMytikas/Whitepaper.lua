-- ===========================================================================
-- Olympus Mytikas 2.0 - Whitepaper.lua
-- The UI framework, written first-class for this addon. Every visible piece
-- is drawn by us on PLAIN frames: flat paper, the guild mountain's contour
-- lines, hairline edges and ink text. No game template is used for anything
-- visible, so there is no chrome to fight and nothing to strip.
--
-- Lessons from 1.x baked in here:
--   * every button calls RegisterForClicks (this client drops clicks otherwise)
--   * a button's label is our own FontString wired with SetFontString
--   * textures have no SetThickness - a hairline is four 1px strips
--   * one flat texture per surface, never sliced, never texcoord'd
-- ===========================================================================

local ADDON, OM = ...
_G.OlympusMytikas = OM
-- KoS.lua reads this flag: the window owns the KoS on/off switch
-- (OlympusMytikasDB.kosEnabled) and the one minimap button.
OlympusMytikasLoaded = true

-- ---------------------------------------------------------------- theme
OM.PAPER = { 0.949, 0.953, 0.961 }   -- the panel
OM.HAIR  = { 0.835, 0.845, 0.855 }   -- card edges
OM.INK   = { 0.078, 0.082, 0.090 }   -- primary text / filled buttons
OM.SUB   = { 0.450, 0.470, 0.500 }   -- secondary text
OM.SOFT  = { 0.50, 0.52, 0.55 }   -- hints (dark enough to read on paper)
OM.LIVE  = { 0.05, 0.45, 0.12 }      -- the one colour accent (dark green)
OM.CARD  = { 1, 1, 1 }              -- card and ghost-button faces (dark grey in dark mode)
OM.ONINK = { 0.98, 0.98, 0.99 }     -- text on INK-filled buttons
OM.BADGE = { 0.078, 0.082, 0.090 }   -- number-badge fill (slate in dark mode, never blinding white)
OM.BARFILL = { 0.078, 0.082, 0.090 } -- graph bar fill (mid-slate in dark mode, not near-white)
OM.PAPER_ART = "Interface\\AddOns\\OlympusMytikas\\Media\\paper-topo"
OM.PAPER_ART_DARK = "Interface\\AddOns\\OlympusMytikas\\Media\\paper-topo-dark"
OM.LOGO_ART  = "Interface\\AddOns\\OlympusMytikas\\Media\\olympus-logo"
OM.WORDMARK_ART = "Interface\\AddOns\\OlympusMytikas\\Media\\olympus-wordmark"   -- wide lockup: wordmark over the mountains
OM.WORDMARK_ART_DARK = "Interface\\AddOns\\OlympusMytikas\\Media\\olympus-wordmark-dark"
OM.PILL_ON   = "Interface\\AddOns\\OlympusMytikas\\Media\\pill-on"
OM.PILL_OFF  = "Interface\\AddOns\\OlympusMytikas\\Media\\pill-off"
OM.PILL_ON_DARK = "Interface\\AddOns\\OlympusMytikas\\Media\\pill-on-dark"
OM.PILL_OFF_DARK = "Interface\\AddOns\\OlympusMytikas\\Media\\pill-off-dark"
OM.BODY_FONT = "Interface\\AddOns\\OlympusMytikas\\Media\\Fonts\\selawik.ttf"
OM.BOLD_FONT = "Interface\\AddOns\\OlympusMytikas\\Media\\Fonts\\selawikb.ttf"

OM.DARK = false

local function ThemeSet(t, r, g, b) t[1], t[2], t[3] = r, g, b end

-- Dark mode flips the theme tables in place (pages hold references to
-- them, so everything built afterwards follows). Saved account-wide in
-- OlympusMytikasDB; applied on the next UI reload (the toggle reloads).
function OM.ApplyTheme()
	local db = _G.OlympusMytikasDB
	OM.DARK = type(db) == "table" and db.darkMode == true
	if OM.DARK then
		ThemeSet(OM.PAPER, 0.100, 0.105, 0.120)
		ThemeSet(OM.INK,   0.840, 0.850, 0.870)
		ThemeSet(OM.BADGE, 0.320, 0.340, 0.380)
		ThemeSet(OM.SUB,   0.620, 0.650, 0.690)
		ThemeSet(OM.SOFT,  0.580, 0.600, 0.640)
		ThemeSet(OM.HAIR,  0.420, 0.440, 0.480)
		ThemeSet(OM.BARFILL, 0.550, 0.580, 0.640)
		ThemeSet(OM.CARD,  0.160, 0.170, 0.200)
		ThemeSet(OM.ONINK, 0.080, 0.080, 0.100)
		ThemeSet(OM.LIVE,  0.250, 0.650, 0.300)
	else
		ThemeSet(OM.PAPER, 0.949, 0.953, 0.961)
		ThemeSet(OM.INK,   0.078, 0.082, 0.090)
		ThemeSet(OM.BADGE, 0.078, 0.082, 0.090)
		ThemeSet(OM.SUB,   0.450, 0.470, 0.500)
		ThemeSet(OM.SOFT,  0.500, 0.520, 0.550)
		ThemeSet(OM.HAIR,  0.835, 0.845, 0.855)
		ThemeSet(OM.BARFILL, 0.078, 0.082, 0.090)
		ThemeSet(OM.CARD,  1, 1, 1)
		ThemeSet(OM.ONINK, 0.98, 0.98, 0.99)
		ThemeSet(OM.LIVE,  0.05, 0.45, 0.12)
	end
	return OM.DARK
end

function OM.SetDarkMode(on)
	_G.OlympusMytikasDB = _G.OlympusMytikasDB or {}
	_G.OlympusMytikasDB.darkMode = on and true or false
	OM.ApplyTheme()
	return OM.DARK
end

function OM.ToggleDarkMode(force)
	local cur = type(_G.OlympusMytikasDB) == "table" and _G.OlympusMytikasDB.darkMode == true
	local nxt
	if force == "on" or force == "true" or force == true then nxt = true
	elseif force == "off" or force == "false" or force == false then nxt = false
	else nxt = not cur end
	OM.SetDarkMode(nxt)
	OM.Say("dark mode " .. (nxt and "ON" or "OFF"))
	if type(OM.OnThemeChanged) == "function" and pcall(OM.OnThemeChanged) then
		-- the shell rebuilt live; no reload needed
	elseif type(_G.ReloadUI) == "function" then
		_G.ReloadUI()
	else
		OM.Say("type /reload to apply it everywhere")
	end
	return nxt
end

-- ---------------------------------------------------------------- fonts
-- A font file this client refuses must never kill the window build. Probe
-- each candidate ONCE on a throwaway FontString: SetFont must succeed AND
-- GetFont must echo the path back. First winner wins; client faces are the
-- fallback. This is also the diagnostic for "the font did not load".
OM.fontUsed = nil
do
	local probeHost = CreateFrame("Frame", nil, UIParent)
	probeHost:Hide()
	local probe = probeHost:CreateFontString(nil, "OVERLAY")
	local function normPath(s)
		s = tostring(s or ""):lower():gsub("/", "\\")
		return (s:gsub("%.ttf$", ""))
	end
	local function fontWorks(path)
		if not probe or not probe.SetFont then return false end
		local ok, loaded, width = pcall(function()
			probe:SetFont(path, 12)
			probe:SetText("Ag")
			local w = probe.GetStringWidth and probe:GetStringWidth() or nil
			return probe:GetFont(), w
		end)
		if not ok or type(loaded) ~= "string" or loaded == "" then return false end
		local lowPath = path:lower()
		local want = lowPath:match("([%w_]+)%.ttf$") or lowPath:match("([%w_]+)$")
		if not want then return false end
		if normPath(loaded):find(want, 1, true) == nil then return false end
		-- a face that measured nothing did not really load
		if type(width) == "number" and width <= 0 then return false end
		return true
	end
	local function pick(candidates)
		for i = 1, #candidates do
			if fontWorks(candidates[i]) then return candidates[i] end
		end
		return nil
	end
	local body = pick({ "Interface\\AddOns\\OlympusMytikas\\Media\\Fonts\\selawik.ttf", "Interface\\AddOns\\OlympusMytikas\\Media\\Fonts\\selawik", "Fonts\\FRIZQT__.TTF" })
	local bold = pick({ "Interface\\AddOns\\OlympusMytikas\\Media\\Fonts\\selawikb.ttf", "Interface\\AddOns\\OlympusMytikas\\Media\\Fonts\\selawikb", "Fonts\\2002B.TTF" })
	if body then OM.BODY_FONT = body end
	if bold then OM.BOLD_FONT = bold end
	OM.fontUsed = bold or body
	probeHost:SetParent(nil)
end

-- ---------------------------------------------------------------- chat
function OM.Say(msg)
	if DEFAULT_CHAT_FRAME then
		pcall(DEFAULT_CHAT_FRAME.AddMessage, DEFAULT_CHAT_FRAME,
			"|cffffffffOlympus|r: " .. tostring(msg))
	end
end

-- A tooltip helper: hover any control and it says what the click does.
function OM.Tip(b, title, ...)
	if not b then return end
	local lines = { ... }
	b:SetScript("OnEnter", function(self)
		if type(GameTooltip) ~= "table" then return end
		pcall(function()
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(title, 1, 1, 1)
			for i = 1, #lines do
				if lines[i] then GameTooltip:AddLine(lines[i], 0.92, 0.93, 0.95, true) end
			end
			GameTooltip:Show()
		end)
	end)
	b:SetScript("OnLeave", function()
		if type(GameTooltip) == "table" then pcall(GameTooltip.Hide, GameTooltip) end
	end)
end

-- ---------------------------------------------------------------- text
-- An ink-on-paper label with an exact size, so nothing depends on the game's
-- gold template faces. Bold is the DEFAULT: the mockups were drawn entirely
-- in Arial Narrow Bold, and that is the look the guild approved.
function OM.Label(parent, size, text, r, g, b, justify, layer, bold)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	if bold == nil then bold = true end
	-- small text gets a lift: the client rasterises tiny sizes thin and soft,
	-- and the guild asked for larger, easier-to-read text
	if size and size <= 10 then size = size + 2
	elseif size and size <= 12 then size = size + 1 end
	-- plain rendering: MONOCHROME aliasing read as bitmap at these sizes
	local fontPath = bold and OM.BOLD_FONT or OM.BODY_FONT
	if not pcall(fs.SetFont, fs, fontPath, size or 12) then
		-- a face this client refuses must never kill the page build
		pcall(fs.SetFont, fs, bold and "Fonts\\2002B.TTF" or "Fonts\\FRIZQT__.TTF", size or 12)
	end
	if type(fs.SetLineSpacing) == "function" then pcall(fs.SetLineSpacing, fs, 2) end
	fs:SetJustifyH(justify or "LEFT")
	if text then fs:SetText(text) end
	if r then
		fs:SetTextColor(r, g, b)
	else
		fs:SetTextColor(OM.INK[1], OM.INK[2], OM.INK[3])
	end
	return fs
end

-- ---------------------------------------------------------------- surfaces
-- Four 1px strips along a frame's edges (textures have no SetThickness).
function OM.HairEdges(f, colour, level)
	local c = colour or OM.HAIR
	local edges = {
		{ "TOPLEFT", "TOPRIGHT", 0, 0, 0, -1 },
		{ "BOTTOMLEFT", "BOTTOMRIGHT", 0, 1, 0, 0 },
		{ "TOPLEFT", "BOTTOMLEFT", 0, 0, 1, 0 },
		{ "TOPRIGHT", "BOTTOMRIGHT", -1, 0, 0, 0 },
	}
	for i = 1, #edges do
		local e = edges[i]
		local line = f:CreateTexture(nil, "OVERLAY", nil, level or 3)
		line:SetColorTexture(c[1], c[2], c[3])
		line:SetPoint("TOPLEFT", f, e[1], e[3], e[4])
		line:SetPoint("BOTTOMRIGHT", f, e[2], e[5], e[6])
	end
	return f
end

-- The one window background: a flat paper base under the contour picture.
function OM.ApplyPaper(f)
	f.koFill = f:CreateTexture(nil, "BACKGROUND", nil, 0)
	f.koFill:SetAllPoints(f)
	f.koFill:SetColorTexture(OM.PAPER[1], OM.PAPER[2], OM.PAPER[3])
	f.koPage = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	f.koPage:SetAllPoints(f)
	pcall(f.koPage.SetTexture, f.koPage, OM.DARK and OM.PAPER_ART_DARK or OM.PAPER_ART)
	return f
end

-- A white card with a hairline edge: the unit every list and box sits on.
-- l/t are offsets from the parent's TOPLEFT; r/b are offsets from the parent's
-- TOPRIGHT with b measured DOWN from the top - so a card at top t with height
-- h is Card(parent, l, t, -inset, -(t + h)). This keeps every card inside its
-- parent no matter how the parent is sized.
function OM.Card(parent, l, t, r, b)
	local box = CreateFrame("Frame", nil, parent)
	-- Explicit anchors AND an explicit size. This client drops the
	-- (point, x, y) shorthand outright and does not derive a rectangle from a
	-- TOPLEFT/TOPRIGHT pair - both left every card invisible in game.
	box:SetPoint("TOPLEFT", parent, "TOPLEFT", l, t)
	local w = (parent:GetWidth() or 0) + r - l
	local h = (-b) - (-t)
	if w > 0 then box:SetWidth(w) end
	if h > 0 then box:SetHeight(h) end
	box.card = true
	local fill = box:CreateTexture(nil, "BACKGROUND", nil, 1)
	fill:SetAllPoints(box)
	fill:SetColorTexture(OM.CARD[1], OM.CARD[2], OM.CARD[3], 1)
	OM.HairEdges(box, OM.HAIR, 3)
	return box
end

-- The same card, but clickable: on this client ONLY a Button may carry an
-- OnClick handler - a plain Frame refuses SetScript("OnClick").
function OM.CardButton(parent, l, t, r, b)
	local box = CreateFrame("Button", nil, parent)
	-- explicit anchors AND an explicit size, like OM.Card
	box:SetPoint("TOPLEFT", parent, "TOPLEFT", l, t)
	local w = (parent:GetWidth() or 0) + r - l
	local h = (-b) - (-t)
	if w > 0 then box:SetWidth(w) end
	if h > 0 then box:SetHeight(h) end
	box.card = true
	box:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local fill = box:CreateTexture(nil, "BACKGROUND", nil, 1)
	fill:SetAllPoints(box)
	fill:SetColorTexture(OM.CARD[1], OM.CARD[2], OM.CARD[3], 1)
	OM.HairEdges(box, OM.HAIR, 3)
	return box
end

-- ---------------------------------------------------------------- buttons
-- A flat button drawn by us. Styles:
--   primary  ink fill, paper text           (the one main action of a page)
--   ghost    white fill, hairline, ink text (everything secondary)
--   tab      bare ink text + underline      (page tabs)
--   pill-on / pill-off                      (the KoS switch, textured pill)
--   chip / chip-on                          (sub-tab chips)
function OM.Button(parent, text, w, h, style)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w or 120, h or 24)
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local styleNow = style or "ghost"
	b.bg = b:CreateTexture(nil, "BACKGROUND", nil, 1)
	b.bg:SetAllPoints(b)
	local fs = OM.Label(b, 12, text or "", 0.98, 0.98, 0.99, "CENTER")
	fs:SetAllPoints(b)
	fs:SetJustifyV("MIDDLE")
	b.Label = fs
	if b.SetFontString then pcall(b.SetFontString, b, fs) end
	b:SetText(text or "")

	local edges = {
		{ "TOPLEFT", "TOPRIGHT", 0, 0, 0, -1 },
		{ "BOTTOMLEFT", "BOTTOMRIGHT", 0, 1, 0, 0 },
		{ "TOPLEFT", "BOTTOMLEFT", 0, 0, 1, 0 },
		{ "TOPRIGHT", "BOTTOMRIGHT", -1, 0, 0, 0 },
	}
	local edgeTex = {}
	for i = 1, #edges do
		local e = edges[i]
		local line = b:CreateTexture(nil, "OVERLAY", nil, 2)
		line:SetColorTexture(OM.HAIR[1], OM.HAIR[2], OM.HAIR[3])
		line:SetPoint("TOPLEFT", b, e[1], e[3], e[4])
		line:SetPoint("BOTTOMRIGHT", b, e[2], e[5], e[6])
		line:Hide()
		edgeTex[i] = line
	end

	local function paint(hover)
		local ink = OM.INK
		if styleNow == "pill-on" then
			b.bg:SetTexture(OM.DARK and OM.PILL_ON_DARK or OM.PILL_ON)
			fs:SetTextColor(0.98, 0.98, 0.99)
			for i = 1, #edgeTex do edgeTex[i]:Hide() end
		elseif styleNow == "pill-off" then
			b.bg:SetTexture(OM.DARK and OM.PILL_OFF_DARK or OM.PILL_OFF)
			fs:SetTextColor(ink[1], ink[2], ink[3])
			for i = 1, #edgeTex do edgeTex[i]:Hide() end
		elseif styleNow == "primary" or styleNow == "chip-on" then
			if hover then
				b.bg:SetColorTexture(ink[1] + (1 - ink[1]) * 0.18, ink[2] + (1 - ink[2]) * 0.18,
					ink[3] + (1 - ink[3]) * 0.18)
			else
				b.bg:SetColorTexture(ink[1], ink[2], ink[3])
			end
			fs:SetTextColor(OM.ONINK[1], OM.ONINK[2], OM.ONINK[3])
			for i = 1, #edgeTex do edgeTex[i]:Hide() end
		elseif styleNow == "tab" then
			b.bg:SetColorTexture(1, 1, 1, 0)
			fs:SetTextColor(ink[1], ink[2], ink[3])
			for i = 1, #edgeTex do edgeTex[i]:Hide() end
		else
			b.bg:SetColorTexture(OM.CARD[1], OM.CARD[2], OM.CARD[3])
			fs:SetTextColor(ink[1], ink[2], ink[3])
			for i = 1, #edgeTex do edgeTex[i]:Show() end
		end
	end
	b.Paint = paint
	b.SetStyle = function(self, s)
		styleNow = s
		paint(false)
	end
	b:SetScript("OnEnter", function() paint(true) end)
	b:SetScript("OnLeave", function() paint(false) end)
	paint(false)
	return b
end

-- ---------------------------------------------------------------- windows
-- A plain, chromeless window: paper, hairline edge, drag, ESC-close.
-- The caller adds its own header row (badge + title + close button).
function OM.Window(name, w, h, strata)
	local f = CreateFrame("Frame", name, UIParent)
	f:SetSize(w, h)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
	f:SetFrameStrata(strata or "DIALOG")
	if f.SetToplevel then pcall(f.SetToplevel, f, true) end
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	f:Hide()
	OM.ApplyTheme()
	OM.ApplyPaper(f)
	OM.HairEdges(f, OM.HAIR, 2)
	if type(UISpecialFrames) == "table" then
		local exists = false
		for i = 1, #UISpecialFrames do
			if UISpecialFrames[i] == name then exists = true end
		end
		if not exists then UISpecialFrames[#UISpecialFrames + 1] = name end
	end
	return f
end

-- A standard header row inside a window: badge, ink title, grey subtitle and
-- a flat close button. Returns the close button so ESC-style hiding works.
function OM.Header(f, title, subtitle, emblemArt, wideArt)
	local close = OM.Button(f, "X", 26, 22, "ghost")
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -20, -24)
	close:SetScript("OnClick", function() f:Hide() end)
	OM.Tip(close, "Close", "Escape also closes the window.")
	f.CloseButton = close
	if wideArt then
		-- the lockup logo: the wordmark over the faded mountains, with the
		-- subtitle baked in - no separate badge or title labels
		f.omLogo = f:CreateTexture(nil, "ARTWORK", nil, 2)
		f.omLogo:SetSize(312, 78)
		f.omLogo:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -12)
		f.omLogo:SetTexture(wideArt)
	else
		if emblemArt then
			f.omLogo = f:CreateTexture(nil, "ARTWORK", nil, 2)
			f.omLogo:SetSize(48, 48)
			f.omLogo:SetPoint("CENTER", f, "TOPLEFT", 40, -42)
			f.omLogo:SetTexture(emblemArt)
		end
		f.omTitle = OM.Label(f, 24, title, OM.INK[1], OM.INK[2], OM.INK[3], "LEFT", nil, true)
		f.omTitle:SetPoint("TOPLEFT", f, "TOPLEFT", 70, -26)
		if subtitle then
			f.omSubtitle = OM.Label(f, 10, subtitle, OM.SUB[1], OM.SUB[2], OM.SUB[3])
			f.omSubtitle:SetPoint("TOPLEFT", f, "TOPLEFT", 70, -58)
		end
	end
	return close
end
