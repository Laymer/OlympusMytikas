-- ===========================================================================
-- Olympus Mytikas - BigBook.lua
-- The Dickheads tab: the Big Book of Dickheads, the guild's record of
-- outsiders we will not play with.
--
-- Presentation follows the modern Whitepaper design like every other tab
-- (cards, chips, theme colours for light/dark mode). The old leather-book
-- look belonged to the old-style addon and was retired with it.
--
-- Records are guild-synced over the BOG1 addon prefix (same idea as the KoS
-- board: changes broadcast on GUILD, last write wins by timestamp, forgive
-- tombstones are final). The book never moves gold and holds no bounty.
-- Works locally with nobody else running it.
-- ===========================================================================

local ADDON, OM = ...

if type(OM) == "table" and type(OM.RegisterPage) == "function" then

local PREFIX = "BOG1"
local MSG_MAX = 250

local INKC = { 0.22, 0.14, 0.07 }
local REDC = { 0.49, 0.14, 0.09 }
local DIMC = { 0.42, 0.32, 0.21 }
local GOLDC = { 0.55, 0.42, 0.22 }
local PARCH = { 0.92, 0.85, 0.68 }

local LEVELS = {
	[1] = { name = "Mild", desc = "keep an eye on him - one report", rgb = { 0.42, 0.32, 0.21 } },
	[2] = { name = "Watch", desc = "do not count on him in a group", rgb = { 0.48, 0.38, 0.25 } },
	[3] = { name = "Caution", desc = "do not group unless you must", rgb = { 0.55, 0.42, 0.23 } },
	[4] = { name = "Avoid", desc = "do not group - several reports", rgb = { 0.61, 0.29, 0.17 } },
	[5] = { name = "Avoid at all costs", desc = "under no circumstances - the worst of the book", rgb = { 0.49, 0.14, 0.09 } },
}

-- ------------------------------------------------------------------ helpers
local function Say(msg)
	if type(OM.Say) == "function" then pcall(OM.Say, msg) end
end

local function Trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function CleanField(s, maxlen)
	local t = tostring(s or ""):gsub("[\t\r\n]+", " ")
	t = Trim(t)
	if maxlen and #t > maxlen then t = t:sub(1, maxlen) end
	return t
end

local function NamePart(s)
	local t = CleanField(s, 32)
	t = t:match("^([^-]+)") or t
	return Trim(t)
end

-- Key() runs per message received, per sort comparison and per rendered row -
-- all on the same handful of names. Memoize the pure string work per input.
local keyMemo = {}
local function Key(name)
	local s = tostring(name or "")
	if s == "" then return "" end
	local c = keyMemo[s]
	if c == nil then
		c = NamePart(s):lower()
		keyMemo[s] = c
	end
	return c
end

local function PlayerName()
	if type(UnitName) == "function" then
		local ok, n = pcall(UnitName, "player")
		if ok and type(n) == "string" and n ~= "" then return n end
	end
	return "Your Name"
end

-- WoW sandboxes Lua: there is no global 'os' table in game. The client
-- exposes date()/time() as plain globals instead - use those, with os
-- only as a guarded fallback (the test harness has os but no globals).
local function WoWTime()
	if type(time) == "function" then
		local ok, v = pcall(time)
		if ok then local n = tonumber(v); if n then return math.floor(n) end end
	end
	if type(os) == "table" and type(os.time) == "function" then
		local ok, v = pcall(os.time)
		if ok then local n = tonumber(v); if n then return math.floor(n) end end
	end
	return 0
end

local function WoWDate(fmt)
	if type(date) == "function" then
		local ok, v = pcall(date, fmt)
		if ok and type(v) == "string" then return v end
	end
	if type(os) == "table" and type(os.date) == "function" then
		local ok, v = pcall(os.date, fmt)
		if ok and type(v) == "string" then return v end
	end
	return nil
end

local function NowTS()
	-- epoch seconds + milliseconds, fixed width so string compare = time
	-- compare. Plain seconds lost rapid same-second edits (level clicks).
	local sec = WoWTime()
	if sec == 0 then
		local s = WoWDate("%Y%m%d%H%M%S")
		if s and s ~= "" then return s .. ".000" end
	end
	local t = nil
	if type(GetTime) == "function" then
		local ok, v = pcall(GetTime)
		if ok then t = tonumber(v) end
	end
	if not t and type(os) == "table" and type(os.clock) == "function" then
		local ok, v = pcall(os.clock)
		if ok then t = tonumber(v) end
	end
	local ms = 0
	if t then
		ms = math.floor((t - math.floor(t)) * 1000 + 0.5)
		if ms > 999 then ms = 999 end
	end
	return string.format("%010d.%03d", sec, ms)
end

local function Today()
	return WoWDate("%d %b %Y") or ""
end

local function SplitTabs(msg)
	local out = {}
	for f in (tostring(msg or "") .. "\t"):gmatch("(.-)\t") do
		out[#out + 1] = f
	end
	return out
end

local function KosOn()
	local db = _G.OlympusMytikasDB
	if type(db) == "table" and db.kosEnabled == false then return false end
	return true
end

local function SendFn()
	if type(C_ChatInfo) == "table" and type(C_ChatInfo.SendAddonMessage) == "function" then
		return C_ChatInfo.SendAddonMessage
	end
	if type(SendAddonMessage) == "function" then return SendAddonMessage end
	return nil
end

local function CanSend()
	if not KosOn() then return false end
	if not SendFn() then return false end
	if type(IsInGuild) == "function" then
		local ok, res = pcall(IsInGuild)
		if ok and res ~= true then return false end
	end
	return true
end

-- ------------------------------------------------------------------- data
-- Sorted-list cache: the list render, /bog list and the sync burst all want
-- the same sorted order - build it once and drop it only when the records
-- table actually changes (apply, forgive, or an externally wiped table).
local sortedCache = nil
local function InvalidateSorted()
	sortedCache = nil
end

local function DB()
	_G.BigBookDB = _G.BigBookDB or {}
	local db = _G.BigBookDB
	if type(db.records) ~= "table" then
		db.records = {}
		InvalidateSorted()
	end
	db.removed = type(db.removed) == "table" and db.removed or {}
	return db
end

local function CleanRecord(r)
	if type(r) ~= "table" then return nil end
	local name = NamePart(r.name)
	if name == "" then return nil end
	local level = math.floor(tonumber(r.level) or 0)
	if level < 1 then level = 1 end
	if level > 5 then level = 5 end
	return {
		name = name,
		surname = CleanField(r.surname, 28),
		level = level,
		class = CleanField(r.class, 20):upper(),
		where = CleanField(r.where, 28),
		date = CleanField(r.date, 20),
		reason = CleanField(r.reason, 200),
		short = CleanField(r.short or r.reason, 60),
		by = CleanField(r.by, 24),
		ts = CleanField(r.ts, 20),
		notes = type(r.notes) == "table" and r.notes or {},
	}
end

local function ApplyRecord(rec)
	rec = CleanRecord(rec)
	if not rec then return false end
	local db = DB()
	local k = Key(rec.name)
	local gone = db.removed[k]
	if gone and gone >= rec.ts then return false end
	local old = db.records[k]
	if old then
		if rec.ts < (old.ts or "") then return false end
		if rec.ts == (old.ts or "") and rec.by < (old.by or "") then return false end
		if #rec.notes == 0 and type(old.notes) == "table" then rec.notes = old.notes end
	end
	if rec.short == "" then rec.short = rec.reason end
	db.records[k] = rec
	InvalidateSorted()
	return true
end

local function ApplyForgive(name, ts)
	local db = DB()
	local k = Key(name)
	if k == "" then return false end
	ts = CleanField(ts, 20)
	-- Only drop the sorted cache when something actually changed: a sync
	-- burst replays forgiven pages we already hold, and each of those used
	-- to invalidate the cache for nothing.
	local had = db.removed[k]
	local changed = false
	if not had or ts > had then db.removed[k] = ts; changed = true end
	if db.records[k] then db.records[k] = nil; changed = true end
	if changed then InvalidateSorted() end
	return true
end

local function AddNote(name, text, ts, by)
	local db = DB()
	local rec = db.records[Key(name)]
	text = CleanField(text, 160)
	if not rec or text == "" then return false end
	rec.notes = type(rec.notes) == "table" and rec.notes or {}
	ts = CleanField(ts, 20)
	by = CleanField(by, 24)
	for i = 1, #rec.notes do
		local n = rec.notes[i]
		if n.text == text and n.by == by and n.ts == ts then return false end
	end
	if #rec.notes >= 20 then table.remove(rec.notes, 1) end
	rec.notes[#rec.notes + 1] = { text = text, by = by, ts = ts }
	return true
end

local function SortedRecords()
	if sortedCache then return sortedCache end
	local out = {}
	for _, r in pairs(DB().records) do out[#out + 1] = r end
	table.sort(out, function(a, b)
		if a.level ~= b.level then return a.level > b.level end
		return Key(a.name) < Key(b.name)
	end)
	sortedCache = out
	return out
end

local function FindRecord(name)
	return DB().records[Key(name)]
end

-- --------------------------------------------------------------- wire format
local function MsgRecord(rec)
	local parts = { "A", rec.ts, rec.by, rec.name, rec.surname, tostring(rec.level),
		rec.class, rec.where, rec.date, rec.reason }
	for i = 1, #parts do parts[i] = CleanField(parts[i], MSG_MAX) end
	return table.concat(parts, "\t")
end

local function MsgNote(name, text, ts, by)
	return table.concat({ "N", CleanField(ts, 20), CleanField(by, 24),
		NamePart(name), CleanField(text, 160) }, "\t")
end

local sendQueue = {}
local qHead = 0      -- entries before qHead were already sent
local pumping = false -- a chained timer is already draining the queue
local function QueueLen()
	return #sendQueue - qHead
end

local function PumpQueue()
	-- One chain at a time: every Broadcast used to arm its own C_Timer
	-- chain, so a sync burst that overlapped user actions ran several
	-- chains in parallel (multiplied send rate, more timers than work).
	-- A queued item's own call still sends it at once (low latency for
	-- user actions), but only the first caller arms the chain ticker -
	-- the rest return instead of piling on more timers.
	while QueueLen() > 0 do
		local msg = sendQueue[qHead + 1]
		qHead = qHead + 1
		-- NOTE: consumed slots stay in place (never nilled): nil holes make
		-- Lua's # operator unreliable on this table, and QueueLen + the
		-- sendQueue[#sendQueue + 1] append sites both depend on # being the
		-- dense tail. The consumed prefix is released by the full-drain
		-- reset below.
		if CanSend() then pcall(SendFn(), PREFIX, msg, "GUILD") end
		if QueueLen() > 0 then
			if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
				if not pumping then
					pumping = true
					C_Timer.After(0.12, function()
						pumping = false
						PumpQueue()
					end)
				end
				return
			end
			-- no timer support: keep draining synchronously
		end
	end
	-- fully drained: release the consumed prefix so the table cannot grow
	-- across a session of bursts
	if qHead > 0 then
		sendQueue = {}
		qHead = 0
	end
end

local function Broadcast(msg)
	if not CanSend() then return false end
	sendQueue[#sendQueue + 1] = msg
	PumpQueue()
	return true
end

local function EnqueueSync()
	local recs = SortedRecords()
	for i = 1, #recs do
		sendQueue[#sendQueue + 1] = MsgRecord(recs[i])
		local notes = recs[i].notes or {}
		for j = 1, #notes do
			sendQueue[#sendQueue + 1] = MsgNote(recs[i].name, notes[j].text, notes[j].ts, notes[j].by)
		end
	end
	for k, ts in pairs(DB().removed) do
		sendQueue[#sendQueue + 1] = table.concat({ "F", ts, "", k }, "\t")
	end
	PumpQueue()
end

local function Receive(msg, sender)
	local f = SplitTabs(msg)
	local kind = f[1]
	if kind == "A" then
		-- Burst fast path: most A messages in a sync burst are copies we
		-- already hold (same or older ts). Reject those BEFORE the full
		-- CleanRecord pass - ApplyRecord still re-checks both gates after
		-- cleaning, so this is a pure pre-filter, never a replacement.
		local db = DB()
		local k = Key(f[4])
		local ts = CleanField(f[2], 20)
		local gone = db.removed[k]
		if gone and gone >= ts then return false end
		local old = db.records[k]
		if old and ts < (old.ts or "") then return false end
		return ApplyRecord({
			ts = f[2], by = f[3] ~= "" and f[3] or sender, name = f[4], surname = f[5],
			level = f[6], class = f[7], where = f[8], date = f[9], reason = f[10],
		})
	elseif kind == "F" then
		return ApplyForgive(f[4], f[2])
	elseif kind == "N" then
		return AddNote(f[4], f[5], f[2], f[3] ~= "" and f[3] or sender)
	end
	return false
end

local function Upsert(fields)
	local rec = CleanRecord({
		name = fields.name, surname = fields.surname, level = fields.level,
		class = fields.class, where = fields.where,
		date = fields.date ~= "" and fields.date or Today(),
		reason = fields.reason, short = fields.short,
		by = fields.by or PlayerName(), ts = fields.ts or NowTS(),
	})
	if not rec then return nil end
	local old = FindRecord(rec.name)
	if old then
		rec.notes = old.notes
		if fields.keepBy then rec.by = old.by end
		if rec.class == "" then rec.class = old.class end
		if rec.date == "" then rec.date = old.date end
	end
	if ApplyRecord(rec) then Broadcast(MsgRecord(rec)) end
	return DB().records[Key(rec.name)] or rec
end

local function Forgive(name)
	local rec = FindRecord(name)
	if not rec then return false end
	local ts = NowTS()
	ApplyForgive(rec.name, ts)
	Broadcast(table.concat({ "F", ts, PlayerName(), Key(rec.name) }, "\t"))
	return true
end

-- ------------------------------------------------------------------- view
-- Modern Whitepaper page, like the other tabs: title, level filter chips,
-- a scrollable record list on a card, a detail card for the selected name,
-- and a report form card. Colours come from the app theme tables, so the
-- page follows light/dark mode like everything else (Shell rebuilds the
-- page frame on toggle). This replaces the old leather-book design.
local ink, sub, soft = OM.INK, OM.SUB, OM.SOFT

for i = 1, 5 do
	local c = LEVELS[i].rgb
	LEVELS[i].rgbOrig = { c[1], c[2], c[3] }
end

-- LevelRGB runs once per list row and per detail render. The result only
-- depends on (level, light/dark), so cache the table instead of building
-- two fresh tables every call. Callers only READ the returned table.
local levelRGBCache = {}
local function LevelRGB(i)
	local mode = OM.DARK and 1 or 0
	local bucket = levelRGBCache[i]
	if not bucket then
		bucket = {}
		levelRGBCache[i] = bucket
	end
	local c = bucket[mode]
	if not c then
		local o = (LEVELS[i] and LEVELS[i].rgbOrig) or { 0.5, 0.5, 0.5 }
		if OM.DARK then
			c = { o[1] + (0.94 - o[1]) * 0.45, o[2] + (0.62 - o[2]) * 0.45, o[3] + (0.50 - o[3]) * 0.45 }
		else
			c = { o[1], o[2], o[3] }
		end
		bucket[mode] = c
	end
	return c
end

local S = {
	selected = nil, filter = 0, form = false, shown = false,
	formData = nil, strikeKey = nil, strikeAt = 0,
}
local ui = {}

local function Trunc(s, n)
	s = tostring(s or "")
	if #s > n then return s:sub(1, math.max(1, n - 3)) .. "..." end
	return s
end

local function ReleaseRows()
	for i = 1, #ui.rows do
		local r = ui.rows[i]
		-- hide FIRST: an orphaned widget (parent nil) stays visible in
		-- WoW at its old spot - that is what left text behind after close
		if r and r.Hide then pcall(r.Hide, r) end
		if r and r.SetParent then pcall(r.SetParent, r, nil) end
	end
	ui.rows = {}
end

local function RenderAll() end -- forward, replaced below (kept simple: real impl next)

local function RefreshChips()
	for k, c in pairs(ui.chips or {}) do
		if c.SetStyle then pcall(c.SetStyle, c, k == S.filter and "chip-on" or "chip") end
	end
end

local function IsSelected(key)
	return S.selected == key
end

-- Selection highlight without a list rebuild: clicking a row used to tear
-- down and recreate every row just to move one highlight bar.
local function UpdateRowHighlight()
	for i = 1, #ui.rows do
		local r = ui.rows[i]
		if r and r.bg and r.bg.SetColorTexture then
			if r.key and IsSelected(r.key) then
				pcall(r.bg.SetColorTexture, r.bg, soft[1], soft[2], soft[3], 0.35)
			else
				pcall(r.bg.SetColorTexture, r.bg, 1, 1, 1, 0)
			end
		end
	end
end

-- Coalesced refresh: a guild sync burst applies one row per message, but the
-- book only needs ONE rebuild. Queue a dirty-flag refresh 0.1s out so N rows
-- arriving together cost a single RenderAll, not N.
local refreshQueued = false
local function QueueRefresh()
	if not S.shown or S.form then return end
	if refreshQueued then return end
	refreshQueued = true
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(0.1, function()
			refreshQueued = false
			if S.shown and not S.form then RenderAll() end
		end)
	else
		refreshQueued = false
		RenderAll()
	end
end

-- Static list so RenderDetail never allocates a widget table per call -
-- it runs on every row click.
local DETAIL_WIDGETS = { "detailName", "detailLevel", "detailReason", "detailMeta", "detailNotes",
	"btnEdit", "btnDn", "btnUp", "btnStrike" }

local function RenderDetail()
	if not ui.detailName then return end
	local rec = S.selected and FindRecord(S.selected) or nil
	if S.selected and not rec then S.selected = nil end
	local has = rec ~= nil
	if ui.detailHint then if has then ui.detailHint:Hide() else ui.detailHint:Show() end end
	for _, fname in ipairs(DETAIL_WIDGETS) do
		local w = ui[fname]
		if w then if has then w:Show() else w:Hide() end end
	end
	if not rec then return end
	local lv = LEVELS[rec.level] or LEVELS[1]
	local c = LevelRGB(rec.level)
	ui.detailName:SetText(rec.name .. (rec.surname ~= "" and (" - " .. rec.surname) or ""))
	ui.detailLevel:SetText("LEVEL " .. rec.level .. " - " .. lv.name:upper())
	pcall(ui.detailLevel.SetTextColor, ui.detailLevel, c[1], c[2], c[3])
	ui.detailReason:SetText(rec.reason)
	local meta = {}
	if rec.by ~= "" then meta[#meta + 1] = "Reported by " .. rec.by end
	if rec.date ~= "" then meta[#meta + 1] = rec.date end
	if rec.where ~= "" then meta[#meta + 1] = rec.where end
	ui.detailMeta:SetText(table.concat(meta, "  ·  "))
	local notes = rec.notes or {}
	if #notes == 0 then
		ui.detailNotes:SetText("No margin notes yet - /bog note <name> <text>")
	else
		local lines = {}
		for i = 1, math.min(#notes, 4) do
			lines[#lines + 1] = "- " .. notes[i].text .. (notes[i].by ~= "" and (" (" .. notes[i].by .. ")") or "")
		end
		ui.detailNotes:SetText(table.concat(lines, "\n"))
	end
	local strikeTxt = "Strike page"
	if S.strikeKey == Key(rec.name) and (WoWTime() - S.strikeAt) < 4 then strikeTxt = "Sure? Strike" end
	if ui.btnStrike and ui.btnStrike.Label then pcall(ui.btnStrike.Label.SetText, ui.btnStrike.Label, strikeTxt) end
end

local function RenderList()
	if not ui.listChild then return end
	ReleaseRows()
	local recs = SortedRecords()
	local shown = {}
	for i = 1, #recs do
		if S.filter == 0 or recs[i].level == S.filter then shown[#shown + 1] = recs[i] end
	end
	if ui.count then
		ui.count:SetText(#recs == 0 and "No names in the book yet"
			or (#recs .. (#recs == 1 and " name" or " names") .. " in the book - worst first"))
	end
	local y = 0
	if #shown == 0 then
		local msg = OM.Label(ui.listChild, 11,
			#recs == 0 and "No names in the book yet." or "No names at this level.",
			ink[1], ink[2], ink[3], "CENTER")
		msg:SetPoint("TOPLEFT", ui.listChild, "TOPLEFT", 16, -16)
		msg:SetWidth(448)
		ui.rows[#ui.rows + 1] = msg
		local hint = OM.Label(ui.listChild, 10,
			#recs == 0 and "Use New report (top right), right-click a player,\nor /bog add <name> <1-5> <reason>"
				or "Pick All above to see every name.",
			sub[1], sub[2], sub[3], "CENTER")
		hint:SetPoint("TOPLEFT", ui.listChild, "TOPLEFT", 16, -42)
		hint:SetWidth(448)
		ui.rows[#ui.rows + 1] = hint
		y = -110
	end
	for i = 1, #shown do
		local rec = shown[i]
		local row = CreateFrame("Button", nil, ui.listChild)
		row:SetSize(480, 36)
		row:SetPoint("TOPLEFT", ui.listChild, "TOPLEFT", 0, y)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		ui.rows[#ui.rows + 1] = row
		local bg = row:CreateTexture(nil, "BACKGROUND", nil, 1)
		bg:SetAllPoints(row)
		row.bg = bg
		local rkey = Key(rec.name)
		row.key = rkey
		if IsSelected(rkey) then
			pcall(bg.SetColorTexture, bg, soft[1], soft[2], soft[3], 0.35)
		else
			pcall(bg.SetColorTexture, bg, 1, 1, 1, 0)
		end
		local c = LevelRGB(rec.level)
		local bar = row:CreateTexture(nil, "ARTWORK", nil, 1)
		bar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
		bar:SetSize(4, 36)
		pcall(bar.SetColorTexture, bar, c[1], c[2], c[3], 1)
		local nm = OM.Label(row, 12, rec.name .. (rec.surname ~= "" and (" - " .. rec.surname) or ""),
			ink[1], ink[2], ink[3])
		nm:SetPoint("LEFT", row, "LEFT", 12, 0)
		nm:SetWidth(190)
		local rs = OM.Label(row, 10, Trunc(rec.short ~= "" and rec.short or rec.reason, 34),
			sub[1], sub[2], sub[3])
		rs:SetPoint("LEFT", row, "LEFT", 210, 0)
		rs:SetWidth(185)
		local lvl = OM.Label(row, 11, rec.level .. " · " .. LEVELS[rec.level].name,
			c[1], c[2], c[3], "RIGHT", nil, true)
		lvl:SetPoint("RIGHT", row, "RIGHT", -10, 0)
		lvl:SetWidth(130)
		row:SetScript("OnClick", function()
			S.selected = row.key
			S.strikeKey = nil
			UpdateRowHighlight()
			RenderDetail()
		end)
		y = y - 38
	end
	if ui.listChild.SetHeight then pcall(ui.listChild.SetHeight, ui.listChild, math.max(80, -y + 12)) end
end

RenderAll = function()
	if not ui.listChild or S.form then return end
	RefreshChips()
	RenderList()
	RenderDetail()
end

local function Select(name)
	local rec = FindRecord(name)
	if not rec then return false end
	S.selected = Key(rec.name)
	S.strikeKey = nil
	if ui.listChild and not S.form then
		UpdateRowHighlight()
		RenderDetail()
	end
	return true
end

local function SetLevel(name, level)
	local rec = FindRecord(name)
	if not rec then return false end
	level = math.floor(tonumber(level) or rec.level)
	if level < 1 then level = 1 end
	if level > 5 then level = 5 end
	if level == rec.level then return true end
	Upsert({
		name = rec.name, surname = rec.surname, level = level, class = rec.class,
		where = rec.where, date = rec.date, reason = rec.reason, short = rec.short,
		keepBy = true,
	})
	RenderAll()
	return true
end

-- --------------------------------------------------------------------- form
local function MakeEditBox(parent, x, y, w, h, multiline, maxLetters)
	local eb = CreateFrame("EditBox", nil, parent)
	eb:SetSize(w, h)
	eb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	eb:SetAutoFocus(false)
	if multiline and eb.SetMultiLine then pcall(eb.SetMultiLine, eb, true) end
	if maxLetters and eb.SetMaxLetters then pcall(eb.SetMaxLetters, eb, maxLetters) end
	local bg = eb:CreateTexture(nil, "BACKGROUND", nil, 0)
	bg:SetAllPoints(eb)
	pcall(bg.SetColorTexture, bg, OM.CARD[1], OM.CARD[2], OM.CARD[3], 1)
	OM.HairEdges(eb, OM.HAIR, 2)
	if _G.GameFontHighlightSmall then pcall(eb.SetFontObject, eb, _G.GameFontHighlightSmall) end
	if eb.SetTextColor then pcall(eb.SetTextColor, eb, ink[1], ink[2], ink[3]) end
	if eb.SetJustifyH then pcall(eb.SetJustifyH, eb, "LEFT") end
	if eb.SetTextInsets then pcall(eb.SetTextInsets, eb, 6, 6, 5, 5) end
	return eb
end

local function RefreshLevelChips()
	local F = S.formData or {}
	for i = 1, 5 do
		local b = ui["lvlBtn" .. i]
		if b and b.SetStyle then pcall(b.SetStyle, b, F.level == i and "chip-on" or "chip") end
	end
	if ui.formLevelName then
		if F.level and F.level >= 1 then
			local c = LevelRGB(F.level)
			ui.formLevelName:SetText("Level " .. F.level .. " - " .. LEVELS[F.level].name)
			pcall(ui.formLevelName.SetTextColor, ui.formLevelName, c[1], c[2], c[3])
		else
			ui.formLevelName:SetText("Choose a level")
			pcall(ui.formLevelName.SetTextColor, ui.formLevelName, sub[1], sub[2], sub[3])
		end
	end
end

local function SetFormVisible(on)
	if ui.formCard then if on then ui.formCard:Show() else ui.formCard:Hide() end end
	for _, w in ipairs({ ui.listCard, ui.detailCard, ui.syncBtn, ui.newBtn }) do
		if w then if on then w:Hide() else w:Show() end end
	end
	for _, c in ipairs(ui.chipList or {}) do
		if on then c:Hide() else c:Show() end
	end
end

local function OpenForm(prefill)
	prefill = prefill or {}
	S.formData = {
		name = NamePart(prefill.name or ""),
		surname = CleanField(prefill.surname or "", 28),
		level = tonumber(prefill.level) or 0,
		class = CleanField(prefill.class or "", 20):upper(),
		where = CleanField(prefill.where or "", 28),
		reason = CleanField(prefill.reason or "", 200),
		date = prefill.date or Today(),
		fromUnit = prefill.fromUnit and true or false,
		editKey = prefill.editKey,
	}
	S.form = true
	if ui.formTitle then ui.formTitle:SetText(prefill.editKey and "Edit report" or "New report") end
	if ui.formName then
		ui.formName:SetText(S.formData.name)
		if prefill.editKey then pcall(ui.formName.Disable, ui.formName) else pcall(ui.formName.Enable, ui.formName) end
	end
	if ui.formSurname then ui.formSurname:SetText(S.formData.surname) end
	if ui.formWhere then ui.formWhere:SetText(S.formData.where) end
	if ui.formReason then ui.formReason:SetText(S.formData.reason) end
	if ui.formErr then ui.formErr:SetText("") end
	RefreshLevelChips()
	SetFormVisible(true)
	if ui.formName and not prefill.editKey then pcall(ui.formName.SetFocus, ui.formName) end
end

local function OpenFormEdit(rec)
	OpenForm({
		name = rec.name, surname = rec.surname, level = rec.level, class = rec.class,
		where = rec.where, reason = rec.reason, date = rec.date, editKey = Key(rec.name),
	})
end

local function CancelForm()
	S.form = false
	S.formData = nil
	SetFormVisible(false)
	RenderAll()
end

local function SaveForm()
	local F = S.formData
	if not F then return false end
	local name = F.editKey and (FindRecord(F.editKey) or {}).name or NamePart(ui.formName and ui.formName:GetText() or F.name)
	local surname = CleanField(ui.formSurname and ui.formSurname:GetText() or F.surname, 28)
	local where = CleanField(ui.formWhere and ui.formWhere:GetText() or F.where, 28)
	local reason = CleanField(ui.formReason and ui.formReason:GetText() or F.reason, 200)
	F.name, F.surname, F.where, F.reason = name, surname, where, reason
	local function fail(msg)
		if ui.formErr then
			ui.formErr:SetText(msg)
			if OM.DARK then pcall(ui.formErr.SetTextColor, ui.formErr, 0.95, 0.50, 0.42)
			else pcall(ui.formErr.SetTextColor, ui.formErr, 0.72, 0.16, 0.12) end
		end
		return false
	end
	if name == "" then return fail("A name is needed.") end
	if not F.level or F.level < 1 then return fail("Choose a level, 1 to 5.") end
	if reason == "" then return fail("Write why this outsider was reported.") end
	local wasEdit = F.editKey
	local rec = Upsert({
		name = name, surname = surname, level = F.level, class = F.class,
		where = where, date = F.date, reason = reason, keepBy = wasEdit and true or false,
	})
	if not rec then return fail("That name could not be written.") end
	if wasEdit then
		local ts = NowTS()
		if AddNote(name, "Reason edited by " .. PlayerName(), ts, PlayerName()) then
			Broadcast(MsgNote(name, "Reason edited by " .. PlayerName(), ts, PlayerName()))
		end
	end
	Say("Written in the book: " .. name .. " (level " .. F.level .. ")")
	S.form = false
	S.formData = nil
	SetFormVisible(false)
	S.selected = Key(rec.name)
	S.strikeKey = nil
	RenderAll()
	return true
end

local function ClassFromUnit(unit)
	if type(unit) ~= "string" or unit == "" then return "" end
	if type(UnitGUID) == "function" and type(GetPlayerInfoByGUID) == "function" then
		local ok, guid = pcall(UnitGUID, unit)
		if ok and guid then
			local ok2, _, _, _, _, _, classFile = pcall(GetPlayerInfoByGUID, guid)
			if ok2 and type(classFile) == "string" then return classFile:upper() end
		end
	end
	return ""
end

local function TargetNameClass()
	local name, cls = "", ""
	if type(UnitName) == "function" then
		local ok, n = pcall(UnitName, "target")
		if ok and type(n) == "string" then name = n end
	end
	if name ~= "" and type(UnitIsPlayer) == "function" then
		local ok, isP = pcall(UnitIsPlayer, "target")
		if not ok or not isP then name = "" end
	end
	if name ~= "" then cls = ClassFromUnit("target") end
	return name, cls
end

-- ------------------------------------------------------------------- build
local function BuildPage(p)
	local title = OM.Label(p, 16, "Big Book of Dickheads", ink[1], ink[2], ink[3], "LEFT", nil, true)
	title:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -28)
	ui.count = OM.Label(p, 10, "", sub[1], sub[2], sub[3])
	ui.count:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -52)
	ui.count:SetWidth(340)

	ui.newBtn = OM.Button(p, "New report", 104, 26, "primary")
	ui.newBtn:SetPoint("TOPRIGHT", p, "TOPRIGHT", -24, -24)
	ui.newBtn:SetScript("OnClick", function()
		local tName, tClass = TargetNameClass()
		OpenForm({ name = tName, class = tClass, fromUnit = tName ~= "" })
	end)
	OM.Tip(ui.newBtn, "New report", "Writes a new outsider into the Big Book: a name, a level 1-5 and the reason. Your current target is filled in if you have one.")

	-- level filter chips + sync
	ui.chips = {}
	ui.chipList = {}
	local chipDefs = { { 0, "All", 52 }, { 5, "Lvl 5", 54 }, { 4, "Lvl 4", 54 },
		{ 3, "Lvl 3", 54 }, { 2, "Lvl 2", 54 }, { 1, "Lvl 1", 54 } }
	local cx = 24
	for i = 1, #chipDefs do
		local key, label, w = chipDefs[i][1], chipDefs[i][2], chipDefs[i][3]
		local c = OM.Button(p, label, w, 26, key == S.filter and "chip-on" or "chip")
		c:SetPoint("TOPLEFT", p, "TOPLEFT", cx, -66)
		c:SetScript("OnClick", function()
			S.filter = key
			RefreshChips()
			RenderList()
		end)
		OM.Tip(c, label, key == 0 and "Every name in the book."
			or ("Only level " .. key .. " names: " .. LEVELS[key].name .. "."))
		ui.chips[key] = c
		ui.chipList[#ui.chipList + 1] = c
		cx = cx + w + 8
	end
	ui.syncBtn = OM.Button(p, "Sync book", 96, 26, "ghost")
	ui.syncBtn:SetPoint("TOPRIGHT", p, "TOPRIGHT", -24, -66)
	ui.syncBtn:SetScript("OnClick", function()
		EnqueueSync()
		Say("Sharing the book with the guild...")
	end)
	OM.Tip(ui.syncBtn, "Sync book", "Sends every page in your copy of the book to the guild. Turned off with the KoS pill.")

	-- record list card with scroll box (Leadership idiom)
	ui.listCard = OM.Card(p, 24, -102, -24, -472)
	local hdrName = OM.Label(ui.listCard, 9, "NAME", sub[1], sub[2], sub[3], "LEFT", nil, true)
	hdrName:SetPoint("TOPLEFT", ui.listCard, "TOPLEFT", 16, -10)
	local hdrReason = OM.Label(ui.listCard, 9, "REASON", sub[1], sub[2], sub[3], "LEFT", nil, true)
	hdrReason:SetPoint("TOPLEFT", ui.listCard, "TOPLEFT", 222, -10)
	local hdrLevel = OM.Label(ui.listCard, 9, "LEVEL", sub[1], sub[2], sub[3], "RIGHT", nil, true)
	hdrLevel:SetPoint("TOPRIGHT", ui.listCard, "TOPRIGHT", -16, -10)
	hdrLevel:SetWidth(120)
	local back = CreateFrame("Frame", nil, ui.listCard)
	back:SetPoint("TOPLEFT", ui.listCard, "TOPLEFT", 10, -30)
	back:SetPoint("BOTTOMRIGHT", ui.listCard, "BOTTOMRIGHT", -10, 10)
	local fill = back:CreateTexture(nil, "BACKGROUND", nil, 0)
	fill:SetAllPoints(back)
	pcall(fill.SetColorTexture, fill, OM.CARD[1], OM.CARD[2], OM.CARD[3], 1)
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
	ui.listChild = child
	ui.rows = {}

	-- detail card
	ui.detailCard = OM.Card(p, 24, -484, -24, -700)
	ui.detailHint = OM.Label(ui.detailCard, 11, "Select a name above to see the full report.", sub[1], sub[2], sub[3], "CENTER")
	ui.detailHint:SetPoint("TOPLEFT", ui.detailCard, "TOPLEFT", 16, -60)
	ui.detailHint:SetWidth(480)
	ui.detailName = OM.Label(ui.detailCard, 14, "", ink[1], ink[2], ink[3], "LEFT", nil, true)
	ui.detailName:SetPoint("TOPLEFT", ui.detailCard, "TOPLEFT", 16, -14)
	ui.detailName:SetWidth(340)
	ui.detailLevel = OM.Label(ui.detailCard, 11, "", ink[1], ink[2], ink[3], "RIGHT", nil, true)
	ui.detailLevel:SetPoint("TOPRIGHT", ui.detailCard, "TOPRIGHT", -16, -16)
	ui.detailLevel:SetWidth(220)
	ui.detailReason = OM.Label(ui.detailCard, 11, "", ink[1], ink[2], ink[3])
	ui.detailReason:SetPoint("TOPLEFT", ui.detailCard, "TOPLEFT", 16, -42)
	ui.detailReason:SetWidth(480)
	ui.detailMeta = OM.Label(ui.detailCard, 10, "", sub[1], sub[2], sub[3])
	ui.detailMeta:SetPoint("TOPLEFT", ui.detailCard, "TOPLEFT", 16, -104)
	ui.detailMeta:SetWidth(480)
	ui.detailNotes = OM.Label(ui.detailCard, 10, "", soft[1], soft[2], soft[3])
	ui.detailNotes:SetPoint("TOPLEFT", ui.detailCard, "TOPLEFT", 16, -126)
	ui.detailNotes:SetWidth(480)

	ui.btnEdit = OM.Button(ui.detailCard, "Edit reason", 104, 26, "ghost")
	ui.btnEdit:SetPoint("BOTTOMLEFT", ui.detailCard, "BOTTOMLEFT", 16, 12)
	ui.btnEdit:SetScript("OnClick", function()
		local rec = S.selected and FindRecord(S.selected)
		if rec then OpenFormEdit(rec) end
	end)
	OM.Tip(ui.btnEdit, "Edit reason", "Amends the reason, surname, where or level on this page. The original reporter stays on the record.")
	ui.btnDn = OM.Button(ui.detailCard, "- Level", 76, 26, "ghost")
	ui.btnDn:SetPoint("BOTTOMLEFT", ui.detailCard, "BOTTOMLEFT", 128, 12)
	ui.btnDn:SetScript("OnClick", function()
		local rec = S.selected and FindRecord(S.selected)
		if rec then SetLevel(rec.name, rec.level - 1) end
	end)
	OM.Tip(ui.btnDn, "- Level", "Lowers the level by one (minimum 1) and syncs it.")
	ui.btnUp = OM.Button(ui.detailCard, "+ Level", 76, 26, "ghost")
	ui.btnUp:SetPoint("BOTTOMLEFT", ui.detailCard, "BOTTOMLEFT", 212, 12)
	ui.btnUp:SetScript("OnClick", function()
		local rec = S.selected and FindRecord(S.selected)
		if rec then SetLevel(rec.name, rec.level + 1) end
	end)
	OM.Tip(ui.btnUp, "+ Level", "Raises the level by one (maximum 5) and syncs it. Anyone may mark a name 5 - use it well.")
	ui.btnStrike = OM.Button(ui.detailCard, "Strike page", 104, 26, "ghost")
	ui.btnStrike:SetPoint("BOTTOMRIGHT", ui.detailCard, "BOTTOMRIGHT", -16, 12)
	ui.btnStrike:SetScript("OnClick", function()
		local rec = S.selected and FindRecord(S.selected)
		if not rec then return end
		if S.strikeKey == Key(rec.name) and (WoWTime() - S.strikeAt) < 4 then
			S.strikeKey = nil
			if Forgive(rec.name) then
				S.selected = nil
				Say("Struck from the book: " .. rec.name)
			end
			RenderAll()
		else
			S.strikeKey = Key(rec.name)
			S.strikeAt = WoWTime()
			RenderDetail()
		end
	end)
	OM.Tip(ui.btnStrike, "Strike page", "Tears this page out for everyone in the guild. Final - a struck name cannot come back from an old sync copy.")

	-- report form card (all modes: new + edit)
	ui.formCard = OM.Card(p, 24, -102, -24, -548)
	ui.formTitle = OM.Label(ui.formCard, 13, "New report", ink[1], ink[2], ink[3], "LEFT", nil, true)
	ui.formTitle:SetPoint("TOPLEFT", ui.formCard, "TOPLEFT", 16, -14)
	local function FieldLabel(y, text)
		local l = OM.Label(ui.formCard, 10, text, sub[1], sub[2], sub[3], "LEFT", nil, true)
		l:SetPoint("TOPLEFT", ui.formCard, "TOPLEFT", 16, y)
		return l
	end
	FieldLabel(-48, "NAME")
	ui.formName = MakeEditBox(ui.formCard, 16, -66, 480, 26, false, 24)
	FieldLabel(-104, "SURNAME (THE GUILD'S MARK - OPTIONAL)")
	ui.formSurname = MakeEditBox(ui.formCard, 16, -122, 480, 26, false, 28)
	FieldLabel(-160, "LEVEL")
	for i = 1, 5 do
		local b = OM.Button(ui.formCard, tostring(i), 56, 26, "chip")
		b:SetPoint("TOPLEFT", ui.formCard, "TOPLEFT", 16 + (i - 1) * 64, -178)
		b:SetScript("OnClick", function()
			if S.formData then S.formData.level = i end
			RefreshLevelChips()
		end)
		OM.Tip(b, "Level " .. i, LEVELS[i].name .. " - " .. LEVELS[i].desc)
		ui["lvlBtn" .. i] = b
	end
	ui.formLevelName = OM.Label(ui.formCard, 11, "Choose a level", sub[1], sub[2], sub[3], "LEFT", nil, true)
	ui.formLevelName:SetPoint("TOPLEFT", ui.formCard, "TOPLEFT", 344, -182)
	ui.formLevelName:SetWidth(160)
	FieldLabel(-224, "WHERE (OPTIONAL)")
	ui.formWhere = MakeEditBox(ui.formCard, 16, -242, 480, 26, false, 28)
	FieldLabel(-280, "REASON")
	ui.formReason = MakeEditBox(ui.formCard, 16, -298, 480, 84, true, 200)
	ui.formErr = OM.Label(ui.formCard, 10, "", ink[1], ink[2], ink[3], "LEFT", nil, true)
	ui.formErr:SetPoint("TOPLEFT", ui.formCard, "TOPLEFT", 16, -392)
	ui.formErr:SetWidth(480)
	local saveBtn = OM.Button(ui.formCard, "Write it in the book", 170, 28, "primary")
	saveBtn:SetPoint("TOPLEFT", ui.formCard, "TOPLEFT", 16, -414)
	saveBtn:SetScript("OnClick", function() SaveForm() end)
	local cancelBtn = OM.Button(ui.formCard, "Cancel", 90, 28, "ghost")
	cancelBtn:SetPoint("TOPLEFT", ui.formCard, "TOPLEFT", 194, -414)
	cancelBtn:SetScript("OnClick", function() CancelForm() end)
	ui.formCard:Hide()

	local footer = OM.Label(p, 9, "5 = avoid at all costs - anyone may mark a name 5 - /bog help",
		soft[1], soft[2], soft[3])
	footer:SetPoint("TOPLEFT", p, "TOPLEFT", 24, -716)
	footer:SetWidth(512)

	p:SetScript("OnShow", function()
		S.shown = true
		if not S.form then RenderAll() end
	end)
	p:SetScript("OnHide", function() S.shown = false end)
	RefreshChips()
	RenderAll()
end

function OlympusBigBook_UI() if OM.Show then OM.Show("book") end end

-- ------------------------------------------------------------------ commands
local function PrintList()
	local recs = SortedRecords()
	if #recs == 0 then
		Say("the book is blank - /bog add <name> <1-5> <reason> writes the first name")
		return
	end
	Say("The Big Book of Dickheads (" .. #recs .. " names, worst first):")
	for i = 1, math.min(#recs, 12) do
		local r = recs[i]
		local sub = r.surname ~= "" and (" " .. r.surname) or ""
		Say("  " .. r.level .. " . " .. r.name .. sub .. " - " .. (r.short ~= "" and r.short or r.reason))
	end
	if #recs > 12 then Say("  ... and " .. (#recs - 12) .. " more - open the book /bog") end
end

local function Command(msg)
	local cmd, rest = tostring(msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	rest = rest or ""
	if cmd == "" then
		OM.Show("book")
		return
	elseif cmd == "add" then
		local nameTok, remainder = rest:match("^%s*(%S+)%s*(.-)%s*$")
		if not nameTok then
			local tName, tClass = TargetNameClass()
			OM.Show("book")
			OpenForm({ name = tName, class = tClass, fromUnit = tName ~= "" })
			return
		end
		local lvTok, after = remainder:match("^(%d)%s+(.+)$")
		local onlyLv = remainder:match("^(%d)$")
		if lvTok and after and after ~= "" then
			local tName, tClass = TargetNameClass()
			local cls = (Key(tName) == Key(nameTok)) and tClass or ""
			local rec = Upsert({ name = nameTok, level = tonumber(lvTok), reason = after, class = cls })
			if rec then Say("Written in the book: " .. rec.name .. " (level " .. rec.level .. ")") end
			if rec then Select(rec.name) end
		elseif onlyLv then
			OM.Show("book")
			OpenForm({ name = nameTok, level = tonumber(onlyLv) })
		else
			OM.Show("book")
			OpenForm({ name = nameTok, reason = remainder })
		end
		return
	elseif cmd == "level" then
		local nm, lv = rest:match("^%s*(%S+)%s+(%d)%s*$")
		if not nm then Say("usage: /bog level <name> 1-5") return end
		if SetLevel(nm, tonumber(lv)) then
			Say("Level set: " .. nm .. " is now " .. lv)
		else
			Say("no page for " .. nm .. " in the book")
		end
		return
	elseif cmd == "note" then
		local nm, text = rest:match("^%s*(%S+)%s+(.+)$")
		if not nm then Say("usage: /bog note <name> <text>") return end
		local ts = NowTS()
		if AddNote(nm, text, ts, PlayerName()) then
			Broadcast(MsgNote(nm, text, ts, PlayerName()))
			Say("Margin note added for " .. nm)
		else
			Say("no page for " .. nm .. " in the book")
		end
		return
	elseif cmd == "forgive" then
		local nm = rest:match("^%s*(%S+)")
		if not nm then Say("usage: /bog forgive <name>") return end
		if Forgive(nm) then
			Say("Struck from the book: " .. nm)
			RenderAll()
		else
			Say("no page for " .. nm .. " in the book")
		end
		return
	elseif cmd == "list" then
		PrintList()
		return
	elseif cmd == "sync" then
		EnqueueSync()
		Say("Sharing the book with the guild...")
		return
	elseif cmd == "clear" then
		local arg = rest:match("^%s*(%S+)") or ""
		if arg:lower() ~= "yes" then
			Say("/bog clear forgives EVERY name in the book. Type /bog clear yes to do it.")
			return
		end
		local recs = SortedRecords()
		local ts = NowTS()
		for i = 1, #recs do
			ApplyForgive(recs[i].name, ts)
			sendQueue[#sendQueue + 1] = table.concat({ "F", ts, PlayerName(), Key(recs[i].name) }, "\t")
		end
		PumpQueue()
		Say("Every page struck: " .. #recs .. " names forgiven.")
		RenderAll()
		return
	elseif cmd == "help" or cmd == "?" then
		Say("/bog - open the book (or /mytikas book)")
		Say("/bog add <name> <1-5> <reason> - write a name in the book")
		Say("/bog add - write your current target in the book")
		Say("/bog note <name> <text> - add a margin note")
		Say("/bog level <name> 1-5 - set the level by hand")
		Say("/bog forgive <name> - tear out the page (final, synced)")
		Say("/bog list - the worst offenders, worst first")
		Say("/bog sync - share the whole book with the guild")
		return
	else
		Say("usage: /bog add|note|level|forgive|list|sync|clear|help - bare /bog opens the book")
		return
	end
end

SLASH_BIGBOOK1 = "/bog"
if type(SlashCmdList) == "table" then
	SlashCmdList["BIGBOOK"] = function(m) Command(m) end
end

-- --------------------------------------------------------------- right-click
local BOG_MENUS = { "PLAYER", "PARTY", "RAID_PLAYER", "RAID",
	"FRIEND", "CHAT_ROSTER", "COMMUNITIES_WOW_MEMBER", "RECENT_ALLY" }
local menuHooked = false

local function MenuTargetName(ctx)
	if type(ctx) ~= "table" then return nil, "" end
	if ctx.isSelf or ctx.isOffline or ctx.bnetIDAccount or ctx.isMobile then return nil, "" end
	if type(ctx.unit) == "string" and ctx.unit ~= "" then
		local unit = ctx.unit
		if type(UnitIsUnit) == "function" then
			local ok, me = pcall(UnitIsUnit, unit, "player")
			if ok and me then return nil, "" end
		end
		if type(UnitIsInGuild) == "function" then
			local ok, ing = pcall(UnitIsInGuild, unit)
			if ok and ing then return nil, "" end
		end
		local first
		if type(UnitFullName) == "function" then
			local ok, a = pcall(UnitFullName, unit)
			if ok then first = a end
		end
		if (type(first) ~= "string" or first == "") and type(UnitName) == "function" then
			local ok, a = pcall(UnitName, unit)
			if ok then first = a end
		end
		if type(first) ~= "string" or first == "" then return nil, "" end
		return first, unit
	end
	local raw = ctx.name
	if type(raw) ~= "string" or raw == "" then return nil, "" end
	return NamePart(raw), ""
end

local function MenuBuild(root, ctx)
	if not root or type(root.CreateButton) ~= "function" then return end
	local name, unit = MenuTargetName(ctx)
	if not name then return end
	pcall(root.CreateDivider, root)
	local d = root:CreateButton("Report dickhead", function()
		OM.Show("book")
		OpenForm({ name = name, class = ClassFromUnit(unit), fromUnit = unit ~= "" })
	end)
	if (type(d) == "table" or type(d) == "userdata") and type(d.SetTooltip) == "function" then
		pcall(d.SetTooltip, d, function(tooltip)
			if not (tooltip and tooltip.AddLine) then return end
			tooltip:AddLine("Report dickhead", 1, 1, 1)
			tooltip:AddLine("Writes " .. name .. " into the Big Book of Dickheads: level 1-5 and the reason, synced to the guild. Outsiders only.", 1, 1, 1, true)
		end)
	end
end

local function HookMenus()
	if menuHooked then return true end
	if not (type(Menu) == "table" and type(Menu.ModifyMenu) == "function") then return false end
	for i = 1, #BOG_MENUS do
		pcall(Menu.ModifyMenu, "MENU_UNIT_" .. BOG_MENUS[i], function(_, root, ctx)
			pcall(MenuBuild, root, ctx)
		end)
	end
	menuHooked = true
	return true
end

-- ------------------------------------------------------------------- events
local evf = CreateFrame("Frame")
evf:RegisterEvent("CHAT_MSG_ADDON")
evf:RegisterEvent("PLAYER_LOGIN")
evf:RegisterEvent("INPUT_DEVICE_INTERFACE_TRANSITION")
evf:SetScript("OnEvent", function(_, event, prefix, msg)
	if event == "CHAT_MSG_ADDON" then
		if prefix == PREFIX and type(msg) == "string" then
			-- Receive applies at most one row; QueueRefresh coalesces the
			-- whole burst into a single rebuild (see QueueRefresh above).
			if Receive(msg, "") then QueueRefresh() end
		end
		return
	end
	if event == "INPUT_DEVICE_INTERFACE_TRANSITION" then
		pcall(HookMenus)
		return
	end
	if event == "PLAYER_LOGIN" then
		if type(C_ChatInfo) == "table" and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function" then
			pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
		end
		pcall(HookMenus)
		EnqueueSync()
		return
	end
end)

-- -------------------------------------------------------------------- page

OM.RegisterPage("book", BuildPage)

OM.BigBook = {
	DB = DB, Sorted = SortedRecords, Add = Upsert, Forgive = Forgive,
	Find = FindRecord,
	ApplyRecord = ApplyRecord, Receive = Receive, Command = Command,
	Select = Select, OpenForm = OpenForm, Levels = LEVELS, State = S,
}

end

