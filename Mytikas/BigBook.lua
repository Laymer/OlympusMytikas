-- ===========================================================================
-- Mytikas - BigBook.lua
-- The Dickheads tab: the Big Book of Dickheads, the guild's record of
-- outsiders we will not play with.
--
-- Guild/UI/TabBlacklist.lua owns the Dickheads interface.
--
-- Records are guild-synced over the BOG1 addon prefix (same idea as the KoS
-- board: changes broadcast on GUILD, last write wins by timestamp, forgive
-- tombstones win ties). The book never moves gold and holds no bounty.
-- Works locally with nobody else running it.
-- ===========================================================================

local ADDON, OM = ...

if type(OM) == "table" then

local PREFIX = "BOG1"
local MSG_MAX = 250

local LEVELS = {
	[1] = { name = "Mild", desc = "keep an eye on him - one report", rgb = { 0.75, 0.76, 0.79 } },
	[2] = { name = "Watch", desc = "do not count on him in a group", rgb = { 0.83, 0.76, 0.60 } },
	[3] = { name = "Caution", desc = "do not group unless you must", rgb = { 0.95, 0.75, 0.44 } },
	[4] = { name = "Avoid", desc = "do not group - several reports", rgb = { 1.00, 0.60, 0.36 } },
	[5] = { name = "Avoid at all costs", desc = "under no circumstances - the worst of the book", rgb = { 1.00, 0.44, 0.38 } },
}

-- ------------------------------------------------------------------ helpers
local function Say(msg)
	if type(OM.Say) == "function" then pcall(OM.Say, msg) end
end

local function Trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function CleanField(s, maxlen)
	if type(s) ~= "string" and type(s) ~= "number" then return "" end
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
	local db = _G.MytikasDB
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
	if not OM.HasGuildAccess() then return false end
	if not KosOn() then return false end
	if not SendFn() then return false end
	if type(IsInGuild) == "function" then
		local ok, res = pcall(IsInGuild)
		if ok and res ~= true then return false end
	end
	return true
end

-- One coalesced refresh per sync burst, including note-only changes.
local state, pending = {}, false
local function View()
	return OM.UI and OM.UI.TabView and OM.UI.TabView("blacklist")
end

local function Refresh()
	pending = false
	local view = View()
	if view and view:IsVisible() then view:Refresh() end
end

local function Changed()
	if OM.GameBlacklist and OM.GameBlacklist.QueuePartyCheck then OM.GameBlacklist.QueuePartyCheck() end
	if pending or not View() then return end
	pending = true
	if C_Timer and C_Timer.After then C_Timer.After(0.1, Refresh) else Refresh() end
end

-- ------------------------------------------------------------------- data
-- Sorted-list cache: the list render, /bog list and the sync burst all want
-- the same sorted order - build it once and drop it only when the records
-- table actually changes (apply, forgive, or an externally wiped table).
local sortedCache = nil
local function InvalidateSorted()
	sortedCache = nil
end

-- Older saves used numbers or unpadded seconds. Keep the original text
-- on BOG1 and compare decimal values without rounding a fractional digit.
-- An undated legacy page sorts before every dated change.
local function CleanTS(ts)
	local s = CleanField(ts)
	if #s <= 20 and (s:match("^%d+$") or s:match("^%d+%.%d+$")) then return s end
	return ""
end

local function StampOrder(ts)
	local whole, fraction = CleanTS(ts):match("^(%d+)%.?(%d*)$")
	if not whole then return "" end
	whole = whole:gsub("^0+", "")
	return string.format("%20s.%s", whole, fraction:gsub("0+$", ""))
end

-- Two edits may share a clock tick, or GetTime may wrap before time().
-- Advance only our own last edit. An incoming future stamp must never
-- cause an older local forgiveness to leapfrog that report.
local lastEdit = {}
local function EditTS(name, previous)
	local ts = NowTS()
	if not previous or previous ~= lastEdit[Key(name)] then return ts end
	local sec, ms = ts:match("^(%d+)%.(%d%d%d)$")
	local oldSec, oldMS = CleanTS(previous):match("^(%d+)%.(%d%d%d)$")
	if sec and oldSec and (sec < oldSec or (sec == oldSec and ms <= oldMS)) then
		if oldMS == "999" then return string.format("%010d.000", tonumber(oldSec) + 1) end
		return string.format("%s.%03d", oldSec, tonumber(oldMS) + 1)
	end
	return ts
end

local function CleanNotes(notes)
	local out = {}
	if type(notes) ~= "table" then return out end
	local indices = {}
	for i in pairs(notes) do
		if type(i) == "number" and i >= 1 and i == math.floor(i) then indices[#indices + 1] = i end
	end
	table.sort(indices)
	for _, i in ipairs(indices) do
		local n = notes[i]
		local text = type(n) == "table" and CleanField(n.text, 160)
		if text and text ~= "" then
			if #out >= 20 then table.remove(out, 1) end
			out[#out + 1] = { text = text, by = CleanField(n.by, 24), ts = CleanTS(n.ts) }
		end
	end
	return out
end

local function CleanRecord(r)
	if type(r) ~= "table" or type(r.name) ~= "string" then return nil end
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
		ts = CleanTS(r.ts),
		notes = CleanNotes(r.notes),
	}
end

-- Preserve the existing author tie-break. If even the author matches,
-- resolve conflicting pages consistently on all clients. Short text and
-- notes are absent from A messages and must survive an exact replay.
local tieFields = { "by", "name", "surname", "level", "class", "where", "date", "reason" }
local function NewerPage(rec, old)
	if not old then return true end
	local a, b = StampOrder(rec.ts), StampOrder(old.ts)
	if a ~= b then return a > b end
	for _, field in ipairs(tieFields) do
		if rec[field] ~= old[field] then return rec[field] > old[field] end
	end
	return false
end

-- Repair positional keys and malformed saves before the login sync. Use
-- the live merge rules for collisions, including stale forgiveness markers
-- left by older versions. Build new maps so pairs never visits a moved row.
local function NormalizeRecords(db)
	local records, removed = {}, {}
	for key, value in pairs(db.removed) do
		local k, ts = type(key) == "string" and Key(key) or "", CleanTS(value)
		if k ~= "" and ts ~= "" and StampOrder(ts) > StampOrder(removed[k]) then
			removed[k] = ts
		end
	end
	for _, row in pairs(db.records) do
		local rec = CleanRecord(row)
		if rec then
			local k = Key(rec.name)
			if (not removed[k] or StampOrder(rec.ts) > StampOrder(removed[k]))
				and NewerPage(rec, records[k]) then
				records[k], removed[k] = rec, nil
			end
		end
	end
	db.records, db.removed = records, removed
	if state.selected and not records[state.selected] then state.selected = nil end
	InvalidateSorted()
end

local needsRepair = true
local function DB()
	if not OM.HasGuildAccess() then return { records = {}, removed = {} } end
	if type(_G.BigBookDB) ~= "table" then _G.BigBookDB = {} end
	local db = _G.BigBookDB
	if type(db.records) ~= "table" then
		db.records = {}
		InvalidateSorted()
	end
	db.removed = type(db.removed) == "table" and db.removed or {}
	-- Membership may still be unknown at PLAYER_LOGIN.
	if needsRepair then
		NormalizeRecords(db)
		needsRepair = false
	end
	return db
end

local function ApplyRecord(rec)
	if not OM.HasGuildAccess() then return false end
	rec = CleanRecord(rec)
	if not rec then return false end
	local db = DB()
	local k = Key(rec.name)
	local gone, old = db.removed[k], db.records[k]
	if gone and StampOrder(gone) >= StampOrder(rec.ts) then return false end
	if not NewerPage(rec, old) then return false end
	if old and #rec.notes == 0 and type(old.notes) == "table" then rec.notes = old.notes end
	if rec.short == "" then rec.short = rec.reason end
	db.records[k], db.removed[k], lastEdit[k] = rec, nil, nil
	InvalidateSorted()
	Changed()
	return true
end

local function ApplyForgive(name, ts)
	if not OM.HasGuildAccess() then return false end
	local k = Key(name)
	ts = CleanTS(ts)
	if k == "" or ts == "" then return false end
	local db = DB()
	local rec, had = db.records[k], db.removed[k]
	local order = StampOrder(ts)
	if rec and order < StampOrder(rec.ts) then return false end
	if had and order <= StampOrder(had) then return false end
	db.records[k], db.removed[k], lastEdit[k] = nil, ts, nil
	if state.selected == k then state.selected = nil end
	InvalidateSorted()
	Changed()
	return true
end

local function AddNote(name, text, ts, by)
	if not OM.HasGuildAccess() then return false end
	local db = DB()
	local rec = db.records[Key(name)]
	text = CleanField(text, 160)
	if not rec or text == "" then return false end
	rec.notes = type(rec.notes) == "table" and rec.notes or {}
	ts = CleanTS(ts)
	by = CleanField(by, 24)
	for i = 1, #rec.notes do
		local n = rec.notes[i]
		if n.text == text and n.by == by and StampOrder(n.ts) == StampOrder(ts) then return false end
	end
	if #rec.notes >= 20 then table.remove(rec.notes, 1) end
	rec.notes[#rec.notes + 1] = { text = text, by = by, ts = ts }
	Changed()
	return true
end

local function SortedRecords()
	if not OM.HasGuildAccess() then return {} end
	if sortedCache and not needsRepair then return sortedCache end
	local out = {}
	for _, r in pairs(DB().records) do out[#out + 1] = r end
	table.sort(out, function(a, b)
		-- legacy records can carry a nil level: sort on the guarded value
		local la, lb = tonumber(a.level) or 0, tonumber(b.level) or 0
		if la ~= lb then return la > lb end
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
	-- CleanField, not tostring: a missing level goes on the wire as an empty
	-- field, never the literal string "nil" (receivers clamp "" to level 1)
	local parts = { "A", rec.ts, rec.by, rec.name, rec.surname, CleanField(rec.level),
		rec.class, rec.where, rec.date, rec.reason }
	for i = 1, #parts do parts[i] = CleanField(parts[i], MSG_MAX) end
	return table.concat(parts, "\t")
end

local function MsgNote(name, text, ts, by)
	return table.concat({ "N", CleanField(ts, 20), CleanField(by, 24),
		NamePart(name), CleanField(text, 160) }, "\t")
end

local sendQueue = {}
local syncTail = 0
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
		qHead, syncTail = 0, 0
	end
end

local function Broadcast(msg)
	if not CanSend() then return false end
	sendQueue[#sendQueue + 1] = msg
	PumpQueue()
	return true
end

local function EnqueueSync()
	if not OM.HasGuildAccess() then return end
	-- Local edits have their own broadcasts. Do not append another full
	-- snapshot or advance the pump while this one is still draining.
	if pumping and qHead < syncTail then return end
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
	syncTail = #sendQueue
	if not pumping then PumpQueue() end
end

local function Receive(msg, sender)
	if not OM.HasGuildAccess() then return end
	local f = SplitTabs(msg)
	local kind = f[1]
	if kind == "A" then
		if not f[10] or (f[2] ~= "" and CleanTS(f[2]) == "") then return false end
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
	if not OM.HasGuildAccess() then return false end
	local rec = CleanRecord({
		name = fields.name, surname = fields.surname, level = fields.level,
		class = fields.class, where = fields.where,
		date = fields.date ~= "" and fields.date or Today(),
		reason = fields.reason, short = fields.short,
		by = fields.by or PlayerName(), ts = fields.ts,
	})
	if not rec then return nil end
	local old = FindRecord(rec.name)
	if not fields.ts then rec.ts = EditTS(rec.name, old and old.ts or DB().removed[Key(rec.name)]) end
	if old then
		rec.notes = old.notes
		if fields.keepBy then rec.by = old.by end
		if rec.class == "" then rec.class = old.class end
		if rec.date == "" then rec.date = old.date end
	end
	if not ApplyRecord(rec) then return nil end
	if not fields.ts then lastEdit[Key(rec.name)] = rec.ts end
	Broadcast(MsgRecord(rec))
	return FindRecord(rec.name)
end

local function Forgive(name)
	if not OM.HasGuildAccess() then return false end
	local rec = FindRecord(name)
	if not rec then return false end
	local ts = EditTS(rec.name, rec.ts)
	if not ApplyForgive(rec.name, ts) then return false end
	lastEdit[Key(rec.name)] = ts
	Broadcast(table.concat({ "F", ts, PlayerName(), Key(rec.name) }, "\t"))
	return true
end

local function SetLevel(name, level)
	local rec = FindRecord(name)
	if not rec then return false end
	level = math.floor(tonumber(level) or rec.level)
	if level < 1 then level = 1 end
	if level > 5 then level = 5 end
	if level == rec.level then return true end
	local saved = Upsert({
		name = rec.name, surname = rec.surname, level = level, class = rec.class,
		where = rec.where, date = rec.date, reason = rec.reason, short = rec.short,
		keepBy = true,
	})
	return saved and true or false
end

local function ClassFromUnit(unit)
	if type(unit) ~= "string" or unit == "" then return "" end
	if type(UnitClass) == "function" then
		local ok, _, class = pcall(UnitClass, unit)
		if ok and type(class) == "string" then return class end
	end
	if type(UnitGUID) == "function" and type(GetPlayerInfoByGUID) == "function" then
		local ok, guid = pcall(UnitGUID, unit)
		if ok and guid then
			local ok2, _, classFile = pcall(GetPlayerInfoByGUID, guid)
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

local function WriteNote(name, text)
	local ts, by = NowTS(), PlayerName()
	if not AddNote(name, text, ts, by) then return false end
	Broadcast(MsgNote(name, text, ts, by))
	return true
end

local function SaveReport(fields, editing)
	local old = editing and FindRecord(editing)
	if editing and not old then return nil end
	if old then
		fields.name, fields.date, fields.keepBy = old.name, old.date, true
	end
	local rec = Upsert(fields)
	if rec and old then WriteNote(rec.name, "Reason edited by " .. PlayerName()) end
	return rec
end

function MytikasBigBook_UI()
	if not OM.HasGuildAccess() then return end
	if OM.UI and OM.UI.OpenGuildTab then OM.UI.OpenGuildTab("blacklist") end
	return View()
end

local function OpenForm(fields)
	local view = MytikasBigBook_UI()
	if not view then return false end
	fields = fields or {}
	view:OpenAdd(fields.name, { c = fields.class }, fields.level, fields.reason, fields)
	return true
end

local function Select(name)
	local rec = FindRecord(name)
	if not rec then return false end
	state.selected = Key(rec.name)
	local view = View()
	if view and view:IsVisible() then view:ShowDetail(rec) end
	return true
end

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
		-- a legacy record can lack surname entirely: treat nil as ""
		local sub = (r.surname or "") ~= "" and (" " .. r.surname) or ""
		Say("  " .. r.level .. " . " .. r.name .. sub .. " - " .. (r.short ~= "" and r.short or r.reason))
	end
	if #recs > 12 then Say("  ... and " .. (#recs - 12) .. " more - open the book /bog") end
end

local function Command(msg)
	if not OM.HasGuildAccess() then return end
	local cmd, rest = tostring(msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = (cmd or ""):lower()
	rest = rest or ""
	if cmd == "" then
		MytikasBigBook_UI()
		return
	elseif cmd == "add" then
		local nameTok, remainder = rest:match("^%s*(%S+)%s*(.-)%s*$")
		if not nameTok then
			local tName, tClass = TargetNameClass()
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
			OpenForm({ name = nameTok, level = tonumber(onlyLv) })
		else
			OpenForm({ name = nameTok, reason = remainder })
		end
		return
	elseif cmd == "level" then
		local nm, lv = rest:match("^%s*(%S+)%s+(%d)%s*$")
		if not nm then Say("usage: /bog level <name> 1-5") return end
		if SetLevel(nm, tonumber(lv)) then
			Say("Level set: " .. nm .. " is now " .. lv)
		else
			Say(FindRecord(nm) and ("Could not change the page for " .. nm .. ".")
				or ("no page for " .. nm .. " in the book"))
		end
		return
	elseif cmd == "note" then
		local nm, text = rest:match("^%s*(%S+)%s+(.+)$")
		if not nm then Say("usage: /bog note <name> <text>") return end
		if WriteNote(nm, text) then
			Say("Margin note added for " .. nm)
		else
			Say(FindRecord(nm) and ("Could not change the page for " .. nm .. ".")
				or ("no page for " .. nm .. " in the book"))
		end
		return
	elseif cmd == "forgive" then
		local nm = rest:match("^%s*(%S+)")
		if not nm then Say("usage: /bog forgive <name>") return end
		if Forgive(nm) then
			Say("Struck from the book: " .. nm)
		else
			Say(FindRecord(nm) and ("Could not change the page for " .. nm .. ".")
				or ("no page for " .. nm .. " in the book"))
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
		local count = 0
		for i = 1, #recs do
			local rec = recs[i]
			local ts = EditTS(rec.name, rec.ts)
			if ApplyForgive(rec.name, ts) then
				lastEdit[Key(rec.name)] = ts
				count = count + 1
				sendQueue[#sendQueue + 1] = table.concat({ "F", ts, PlayerName(), Key(rec.name) }, "\t")
			end
		end
		PumpQueue()
		Say("Names forgiven: " .. count)
		return
	elseif cmd == "help" or cmd == "?" then
		Say("/bog - open the book (or /mytikas book)")
		Say("/bog add <name> <1-5> <reason> - write a name in the book")
		Say("/bog add - write your current target in the book")
		Say("/bog note <name> <text> - add a margin note")
		Say("/bog level <name> 1-5 - set the level by hand")
		Say("/bog forgive <name> - remove this page and older copies from the guild book")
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
local BOG_MENUS = { "PLAYER", "ENEMY_PLAYER", "TARGET", "FOCUS", "PARTY", "RAID_PLAYER", "RAID",
	"FRIEND", "CHAT_ROSTER", "COMMUNITIES_WOW_MEMBER", "RECENT_ALLY" }
local menuHooked = false

local function PlainNameValue(value)
	if type(issecretvalue) == "function" and issecretvalue(value) then return nil end
	return value
end

-- Forever uses the second UnitFullName return for a surname. Match the
-- invite system's client detection; never shorten a full name to its first word.
local function JoinPlayerName(first, second)
	first, second = PlainNameValue(first), PlainNameValue(second)
	if type(first) ~= "string" or first == "" then return nil end
	if first:find(" ", 1, true) or first:find("-", 1, true) then return first end
	if type(second) ~= "string" or second == "" then return first end
	local ok, _, ownSecond = pcall(UnitFullName or function() end, "player")
	ownSecond = ok and PlainNameValue(ownSecond) or nil
	local home
	if type(GetRealmName) == "function" then
		local success, value = pcall(GetRealmName)
		if success then home = PlainNameValue(value) end
	end
	local function realm(value)
		return type(value) == "string" and value:lower():gsub("%s+", "") or nil
	end
	if type(ownSecond) == "string" and ownSecond ~= "" and home and realm(ownSecond) ~= realm(home) then
		return first .. " " .. second
	end
	return first
end

local function FullUnitName(unit)
	local first, second
	if type(UnitFullName) == "function" then
		local ok, a, b = pcall(UnitFullName, unit)
		if ok then first, second = PlainNameValue(a), PlainNameValue(b) end
	end
	if (type(first) ~= "string" or first == "") and type(UnitName) == "function" then
		local ok, a, b = pcall(UnitName, unit)
		if ok then first, second = PlainNameValue(a), PlainNameValue(b) end
	end
	return JoinPlayerName(first, second)
end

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
		local first = FullUnitName(unit)
		if type(first) ~= "string" or first == "" then return nil, "" end
		return first, unit
	end
	local raw = ctx.name
	if type(raw) ~= "string" or raw == "" then return nil, "" end
	return NamePart(JoinPlayerName(raw, ctx.surname or ctx.server)), ""
end

-- Snapshot while the menu still refers to its original player. Opening the
-- guild window can change mouseover/target before the report view exists.
local function MenuPortrait(ctx, name, unit)
	local function plain(value)
		if type(issecretvalue) == "function" and issecretvalue(value) then return nil end
		return value
	end
	local function read(fn, ...)
		if type(fn) ~= "function" then return nil end
		local ok, a, b = pcall(fn, ...)
		if ok then return plain(a), plain(b) end
	end
	local info = {}
	info.guid = plain(ctx.guid) or plain(ctx.playerGUID)
	if unit ~= "" then
		local actual = FullUnitName(unit)
		if type(actual) == "string" and Key(actual) == Key(name) then
			info.guid = read(UnitGUID, unit) or info.guid
			info.className, info.classFile = read(UnitClass, unit)
			info.raceName, info.raceFile = read(UnitRace, unit)
			info.sex = read(UnitSex, unit)
			info.level = read(UnitLevel, unit)
		end
	end
	return info
end

local function MenuBuild(root, ctx)
	if not OM.HasGuildAccess() then return end
	if not root or type(root.CreateButton) ~= "function" then return end
	local name, unit = MenuTargetName(ctx)
	if not name then return end
	local identity = MenuPortrait(ctx, name, unit)
	pcall(root.CreateDivider, root)
	local d = root:CreateButton("Report dickhead", function()
		OpenForm({ name = name, class = identity.classFile or "", unit = unit,
			portrait = identity, fromUnit = unit ~= "" })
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
evf:SetScript("OnEvent", function(_, event, prefix, msg, channel)
	if event == "CHAT_MSG_ADDON" then
		if channel ~= "GUILD" then return end
		if prefix == PREFIX and type(msg) == "string" then
			Receive(msg, "")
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
		needsRepair = true
		EnqueueSync()
		return
	end
end)

OM.BigBook = {
	DB = DB, Sorted = SortedRecords, Add = Upsert, Forgive = Forgive,
	Find = FindRecord,
	ApplyRecord = ApplyRecord, Receive = Receive, Command = Command,
	Select = Select, OpenForm = OpenForm, Levels = LEVELS, State = state,
	SetLevel = SetLevel, Note = WriteNote, SaveReport = SaveReport, Key = Key,
	UnitName = FullUnitName, JoinName = JoinPlayerName, MenuPortrait = MenuPortrait,
}

end
