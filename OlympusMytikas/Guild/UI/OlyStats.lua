-- The "Stats" tab: the statistics of our own addon (Olympus Mytikas) as first-class panels of the
-- guild window. Our main window carries the same numbers on its statistics page; this tab is meant
-- to replace that page, so everything it shows lives here - drawn the way the census draws its
-- charts: flat ink panels, hairline borders, bars and columns, our selawik faces, no game art.
-- The data comes from the addon's own tables (KillOnSightDB, OlympusMytikasDB.guildStats) and from
-- the addon's namespace (_G.OlympusMytikas): the layer part of a kill, the monthly hunter pool, the
-- version a member was last seen running. Every read is guarded: a fresh install or a member without
-- our addon sees quiet "no data yet" panels and nothing breaks. What the census and the other tabs
-- already show (levels, classes, last online, joins and leaves, ranks, the bank) is NOT repeated.
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI

-- The tab's name: written into the English table here, so no other locale file needs a new key
-- (a language without the key reads the English text, Locales.lua).
ns.LocaleTables = ns.LocaleTables or {}
ns.LocaleTables.enUS = ns.LocaleTables.enUS or {}
ns.LocaleTables.enUS.TAB_STATS = "Stats"
ns.LocaleTables.enUS.STATS_HINT = "our addon's numbers - refreshed when the tab opens"
ns.LocaleTables.enUS.STATS_NO_DATA = "no data yet"
ns.LocaleTables.enUS.STATS_BOARD_HINT = "the shared Kill on Sight board"
ns.LocaleTables.enUS.STATS_HUNTERS = "top hunters on the current board"
ns.LocaleTables.enUS.STATS_LAYERS_HINT = "where the guild died: layer of the kill"
ns.LocaleTables.enUS.STATS_ZONES_HINT = "where the hunted were spotted"
ns.LocaleTables.enUS.STATS_KILLERS_HINT = "the killers, by their class"
ns.LocaleTables.enUS.STATS_POOL_HINT = "the hunter's 70% - the rest is bank"
ns.LocaleTables.enUS.STATS_MYTIKAS_HINT = "who runs our addon"
ns.LocaleTables.enUS.STATS_MYTIKAS_WAIT = "no version replies heard yet this session"
ns.LocaleTables.enUS.STATS_TENURE_HINT = "how long the members have been here"
ns.LocaleTables.enUS.STATS_RETENTION_HINT = "cohorts still in the guild"
ns.LocaleTables.enUS.STATS_GAINS_HINT = "levels gained since first tracked (current levels: Overview)"
ns.LocaleTables.enUS.STATS_PEAKS_HINT = "when the guild is on (last online: Overview)"
ns.LocaleTables.enUS.STATS_FAMILY_HINT = "same surname, several members"
ns.LocaleTables.enUS.STATS_ACH_HINT = "achievement points of the members"
ns.LocaleTables.enUS.STATS_DEATHS = "%d guild deaths - %d with a layer - %d unknown"
-- joins and leaves live in the Overview's changes box; only the promotions are ours here
ns.LocaleTables.enUS.STATS_AUDIT = "guild log this month: %d promotions"
ns.LocaleTables.enUS.STATS_FAMILY_SUM = "%d surnames with several members - %d members in families"
ns.LocaleTables.enUS.STATS_ACH_SUM = "Achievements: %d total - %d average"
ns.LocaleTables.enUS.STATS_MYTIKAS_RUN = "%d of %d members run Olympus Mytikas - %d outdated"
ns.LocaleTables.enUS.STATS_UP_TO_DATE = "up to date"
ns.LocaleTables.enUS.STATS_OUTDATED = "outdated"
ns.LocaleTables.enUS.STATS_UNKNOWN_LAYER = "unknown layer"
ns.LocaleTables.enUS.STATS_MORE_LAYERS = "+%d more layers"
ns.LocaleTables.enUS.STATS_TRACKED = "on the board"
ns.LocaleTables.enUS.STATS_LIVE = "live"
ns.LocaleTables.enUS.STATS_PERM = "permanent"
ns.LocaleTables.enUS.STATS_FUNDED = "funded"
ns.LocaleTables.enUS.STATS_POOL = "pool this month"
ns.LocaleTables.enUS.STATS_KILLS = "kills"
ns.LocaleTables.enUS.STATS_ONLINE_AVG = "avg %d online"
ns.LocaleTables.enUS.STATS_UNTRACKED = "not tracked yet"

local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local SHORT = { WARRIOR = "WAR", PALADIN = "PAL", HUNTER = "HUN", ROGUE = "ROG", PRIEST = "PRI",
  SHAMAN = "SHA", MAGE = "MAG", WARLOCK = "LOC", DRUID = "DRI" }
local CLASS_SET = {}
for _, classFile in ipairs(CLASSES) do CLASS_SET[classFile] = true end

-- -------------------------------------------------------------------------------------------
-- small helpers
-- -------------------------------------------------------------------------------------------

-- Our palette for the mode in force, read LIVE from OlympusMytikasDB.darkMode (W.OlyDark). The
-- triples are our own literals (the Whitepaper values), NOT W.OLY.dark/W.OLY.light: Widgets
-- aliases W.GOLD to dark.accent and W.PARCHMENT to dark.heading and mutates those tables in
-- place on a theme pass (OlySet), so after a light pass W.OLY.dark.heading/accent hold the
-- LIGHT values - near-black segments, fills and counts on the dark card (the dark-on-dark
-- report). Resolving our tokens here, by the live boolean only, keeps every graph element in
-- the mode it is drawn in, whatever state the shared slots are in.
local PALETTES = {
  dark = {
    heading = { 0.840, 0.850, 0.870 }, muted = { 0.620, 0.650, 0.690 },
    accent = { 0.620, 0.650, 0.690 }, soft = { 0.580, 0.600, 0.640 },
    hair = { 0.420, 0.440, 0.480 }, track = { 0.100, 0.105, 0.120 },
    card = { 0.160, 0.170, 0.200 }, barfill = { 0.550, 0.580, 0.640 },
  },
  light = {
    heading = { 0.078, 0.082, 0.090 }, muted = { 0.450, 0.470, 0.500 },
    accent = { 0.450, 0.470, 0.500 }, soft = { 0.500, 0.520, 0.550 },
    hair = { 0.835, 0.845, 0.855 }, track = { 0.078, 0.082, 0.090 },
    card = { 1, 1, 1 }, barfill = { 0.078, 0.082, 0.090 },
  },
}

local function Mode()
  if W.OlyDark() then return PALETTES.dark end
  return PALETTES.light
end

local function Heading()
  -- the mode's own INK token: light-grey on the dark window, near-black on the paper
  local p = Mode().heading
  return p[1], p[2], p[3]
end

-- The SUB token (muted): the 0.620 family in dark mode, the 0.450 family on the white card.
-- (The light "accent" slot is the hairline grey 0.835 - invisible as text on paper - so
-- sub-labels never read it.)
local function Accent()
  local a = Mode().muted
  return a[1], a[2], a[3]
end

-- The graph bar-fill token (BARFILL): mid-slate against the dark card/track, near-black on paper.
local function BarFill()
  local p = Mode().barfill
  return p[1], p[2], p[3]
end

-- The stacked bars' per-segment alpha steps: the falling steps read on the paper (near-black ink
-- over the white card), but on the dark card the faintest steps wash out into the card's own
-- value - the unknown-layer / outdated / more-layers segments vanish against it. Dark mode lifts
-- every step below the full one so each segment still reads against the dark card; light mode
-- keeps the drawn values. Resolved at draw time from the live mode, never stored.
-- (ascending thresholds: SegAlpha returns the first step whose drawn alpha covers the input)
local SEG_DARK_ALPHA = { { 0.16, 0.30 }, { 0.28, 0.42 }, { 0.40, 0.54 }, { 0.58, 0.68 }, { 0.78, 0.84 } }
local function SegAlpha(a)
  a = tonumber(a) or 1
  if not W.OlyDark() then return a end
  if a >= 0.95 then return 1 end
  for _, step in ipairs(SEG_DARK_ALPHA) do
    if a <= step[1] then return step[2] end
  end
  return a
end

-- The graph hovers' text: the game's own tooltip ground stays dark in BOTH modes (we only hide
-- its borders, we never re-paper it - the same tooltip the other tabs' hovers draw onto), so the
-- tip lines always keep the dark heading ink, whichever mode the window stands in and whatever
-- state W.OLY.dark.heading is in after a theme pass (see Mode): the literal triple, never the
-- shared table and never the light mode's paper ink.
local function TipInk()
  return 0.840, 0.850, 0.870
end

-- The roster key our addon matches members by (Shell.lua's SweepKey): lower, realm off, trimmed.
local function SweepKey(name)
  if type(name) ~= "string" then return nil end
  local s = name:lower():gsub("%-.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
  return s ~= "" and s or nil
end

-- Dotted versions, the same reading Shell.lua's OMVER sweep uses.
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

-- Our own build: the OMVER sweep's answer (Shell.lua exports OlympusMytikasVersion.mine).
local function MyVersion()
  local v
  local exported = rawget(_G, "OlympusMytikasVersion")
  if type(exported) == "table" then v = exported.mine end
  if type(v) ~= "string" or v == "" then
    local meta
    local cAddOns = rawget(_G, "C_AddOns")
    if type(cAddOns) == "table" then meta = cAddOns.GetAddOnMetadata end
    if type(meta) ~= "function" then meta = rawget(_G, "GetAddOnMetadata") end
    if type(meta) == "function" then
      local ok, m = pcall(meta, "OlympusMytikas", "Version")
      if ok then v = m end
    end
  end
  return (type(v) == "string" and v ~= "") and v or "0"
end

-- The last COUNT month keys ("2026-12"), newest last; the second return is the current month.
local function MonthKeys(count)
  local dfn = rawget(_G, "date")
  if type(dfn) ~= "function" then return nil, nil end
  local ok, key = pcall(dfn, "%Y-%m")
  if not ok or type(key) ~= "string" then return nil, nil end
  local yy = tonumber(key:sub(1, 4)) or 0
  local mm = tonumber(key:sub(6, 7)) or 0
  if yy <= 0 or mm <= 0 then return nil, nil end
  local out = {}
  for back = count - 1, 0, -1 do
    local tm, ty = mm - back, yy
    while tm <= 0 do tm = tm + 12 ty = ty - 1 end
    out[#out + 1] = string.format("%04d-%02d", ty, tm)
  end
  return out, out[#out]
end

local function ClassLabel(classFile)
  if UI.OverviewClassLabel then return UI.OverviewClassLabel(classFile) end
  return classFile
end

-- Gold as our pages print it: whole coins ("123g").
local function Gold(copper)
  return math.floor((tonumber(copper) or 0) / 10000) .. "g"
end

-- -------------------------------------------------------------------------------------------
-- the data: one guarded walk over everything our statistics page reads
-- -------------------------------------------------------------------------------------------
--
-- Mirrors the reads of our main window's statistics page (Shell.lua, the "stats" page):
--   board rows   KillOnSightDB.scopes[*].entries - tracked/live/permanent/funded, hunter claims,
--                the spot's map (danger zones), the killer's class (entry.class is the killer's,
--                the row is created from the killer of a guild death)
--   death feed   KillOnSightDB.scopes[*].deaths - kill layers through om.LayerPart, deduplicated
--                by at|kguid|vname exactly like our page
--   month pool   om.FundForMonth("YYYY-MM") - the 70% that went to the hunters of a month
--   guild bank   OlympusMytikasDB.guildStats - tenure, level gains, online peaks, retention
--                cohorts, the guild log audit of this month
--   roster       GetGuildRosterInfo - who is still here (tenure, retention), surnames (alt
--                families), achievement points
--   versions     om.MemberVersionOf(name) - the version a member last answered with
local function Collect()
  local data = {}
  local om = rawget(_G, "OlympusMytikas")
  data.om = om

  -- the kill board ------------------------------------------------------------------------
  local tracked, live, perm, funded = 0, 0, 0, 0
  local zones, zoneNames, classCounts, hunters = {}, {}, {}, {}
  local db = rawget(_G, "KillOnSightDB")
  local scopes = type(db) == "table" and type(db.scopes) == "table" and db.scopes or nil
  if type(scopes) == "table" then
    for _, sc in pairs(scopes) do
      local entries = type(sc) == "table" and type(sc.entries) == "table" and sc.entries or nil
      if entries then
        for _, e in pairs(entries) do
          if type(e) == "table" then
            tracked = tracked + 1
            local f = tonumber(e.funded) or 0
            funded = funded + f
            if f > 0 and not e.paid and not e.refunded and not e.refundDue then live = live + 1 end
            if e.kos then perm = perm + 1 end
            if type(e.claims) == "table" then
              for _, who in ipairs(e.claims) do
                if type(who) == "string" and who ~= "" then hunters[who] = (hunters[who] or 0) + 1 end
              end
            end
            if type(e.spot) == "table" and e.spot.map then
              local zid = tostring(e.spot.map)
              zones[zid] = (zones[zid] or 0) + 1
              if not zoneNames[zid] then
                local zn
                local map = rawget(_G, "C_Map")
                if type(map) == "table" and type(map.GetMapInfo) == "function" then
                  local okZ, info = pcall(map.GetMapInfo, e.spot.map)
                  if okZ and type(info) == "table" then zn = info.name end
                end
                zoneNames[zid] = zn or ("Map " .. zid)
              end
            end
            if type(e.class) == "string" and e.class ~= "" then
              local c = classCounts[e.class]
              if not c then c = { count = 0, names = {} } classCounts[e.class] = c end
              c.count = c.count + 1
              if #c.names < 12 then c.names[#c.names + 1] = type(e.name) == "string" and e.name or "?" end
            end
          end
        end
      end
    end
  end
  data.tracked, data.live, data.perm, data.funded = tracked, live, perm, funded

  local hunterList = {}
  for who, n in pairs(hunters) do hunterList[#hunterList + 1] = { name = who, n = n } end
  table.sort(hunterList, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return tostring(a.name) < tostring(b.name)
  end)
  data.hunters = hunterList

  local zoneList = {}
  for zid, n in pairs(zones) do zoneList[#zoneList + 1] = { name = zoneNames[zid] or ("Map " .. zid), n = n } end
  table.sort(zoneList, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  data.zones = zoneList

  local classList = {}
  for code, c in pairs(classCounts) do classList[#classList + 1] = { code = code, n = c.count, names = c.names } end
  table.sort(classList, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.code < b.code
  end)
  data.classes = classList

  -- the kill layers, from the death feed (never from board rows: only a fresh kill that starts
  -- a bounty carries a layer onto a row, the feed carries the layer of every guild death) -------
  local seen, layerCounts, unknown = {}, {}, 0
  if type(scopes) == "table" then
    for _, sc in pairs(scopes) do
      local list = type(sc) == "table" and type(sc.deaths) == "table" and sc.deaths or nil
      if list then
        for _, d in ipairs(list) do
          if type(d) == "table" then
            local key = tostring(d.at or "") .. "|" .. tostring(d.kguid or "") .. "|" .. tostring(d.vname or "")
            if not seen[key] then
              seen[key] = true
              local lay
              if om and type(om.LayerPart) == "function" then
                local okL, v = pcall(om.LayerPart, d.klayer)
                if okL then lay = v end
              end
              if lay == "UNKNOWN" or lay == "0" then lay = nil end
              if lay then layerCounts[lay] = (layerCounts[lay] or 0) + 1 else unknown = unknown + 1 end
            end
          end
        end
      end
    end
  end
  local knownLayers, deathTotal = 0, unknown
  for _, count in pairs(layerCounts) do knownLayers = knownLayers + count end
  deathTotal = deathTotal + knownLayers
  data.layerCounts, data.unknownLayers, data.deaths = layerCounts, unknown, deathTotal

  -- the monthly hunter pool, the last six months --------------------------------------------
  local months, thisMonth = MonthKeys(6)
  local pool = {}
  if months and om and type(om.FundForMonth) == "function" then
    for _, key in ipairs(months) do
      local okP, v = pcall(om.FundForMonth, key)
      pool[#pool + 1] = { key = key, value = math.floor((tonumber(v) or 0) / 10000) }
    end
  end
  data.pool, data.poolMonth = pool, thisMonth

  -- the tenure bank of our addon ------------------------------------------------------------
  local odb = rawget(_G, "OlympusMytikasDB")
  local gs = type(odb) == "table" and type(odb.guildStats) == "table" and odb.guildStats or nil
  local members = type(gs) == "table" and type(gs.members) == "table" and gs.members or {}
  data.members = members

  local nowE = 0
  local tfn = rawget(_G, "time")
  if type(tfn) == "function" then
    local okT, v = pcall(tfn)
    if okT then nowE = tonumber(v) or 0 end
  end
  data.nowE = nowE

  -- the roster: who is present, surnames, achievement points ---------------------------------
  local present, names, surnames, surNames, achTop = {}, {}, {}, {}, {}
  local total, online, achSum, achCount = 0, 0, 0, 0
  local nfn, rfn = rawget(_G, "GetNumGuildMembers"), rawget(_G, "GetGuildRosterInfo")
  if type(nfn) == "function" and type(rfn) == "function" then
    local okN, n = pcall(nfn)
    n = (okN and tonumber(n)) or 0
    for i = 1, n do
      -- GetGuildRosterInfo: name, rank, rankIndex, level, class, zone, note, officer note,
      -- online, status, class file, achievement points (the same row our page reads)
      local okR, nm, _, _, _, _, _, _, _, on, _, _, achPts = pcall(rfn, i)
      if okR and type(nm) == "string" and nm ~= "" then
        total = total + 1
        local key = SweepKey(nm)
        if key then
          present[key] = true
          names[#names + 1] = nm
        end
        if on == true then online = online + 1 end
        local sur = nm:match("%s(%S+)$")
        if sur then
          local sk = sur:lower()
          surnames[sk] = (surnames[sk] or 0) + 1
          surNames[sk] = sur
        end
        local pts = tonumber(achPts) or 0
        if pts > 0 then
          achSum = achSum + pts
          achCount = achCount + 1
          achTop[#achTop + 1] = { name = nm, pts = pts }
        end
      end
    end
  end
  data.total, data.online, data.present, data.names = total, online, present, names
  data.achSum, data.achCount, data.achTop = achSum, achCount, achTop
  table.sort(achTop, function(a, b)
    if a.pts ~= b.pts then return a.pts > b.pts end
    return a.name < b.name
  end)

  local famList, famCount, famMembers = {}, 0, 0
  for sk, n in pairs(surnames) do
    if n >= 2 then
      famCount = famCount + 1
      famMembers = famMembers + n
      famList[#famList + 1] = { name = surNames[sk] or sk, n = n }
    end
  end
  table.sort(famList, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  data.families, data.famCount, data.famMembers = famList, famCount, famMembers

  -- tenure, cohorts and level gains out of the banked members -------------------------------
  local tenB = { 0, 0, 0, 0, 0 }
  local trackedBank, leftCount = 0, 0
  local cohTot, cohPres = { 0, 0, 0, 0 }, { 0, 0, 0, 0 }
  local gains = {}
  for k, m in pairs(members) do
    if type(m) == "table" then
      trackedBank = trackedBank + 1
      if m.leftAt then leftCount = leftCount + 1 end
      if present[k] then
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
      if m.first then
        local age = nowE - m.first
        local ci = (age < 30 * 86400 and 1) or (age < 90 * 86400 and 2)
          or (age < 180 * 86400 and 3) or 4
        cohTot[ci] = cohTot[ci] + 1
        if present[k] then cohPres[ci] = cohPres[ci] + 1 end
      end
      if present[k] and m.firstLevel and m.level then
        local g = m.level - m.firstLevel
        if g > 0 then gains[#gains + 1] = { name = m.name or k, g = g } end
      end
    end
  end
  data.tenB, data.trackedBank, data.leftCount = tenB, trackedBank, leftCount
  data.cohTot, data.cohPres = cohTot, cohPres
  table.sort(gains, function(a, b)
    if a.g ~= b.g then return a.g > b.g end
    return tostring(a.name) < tostring(b.name)
  end)
  data.gains = gains

  -- the online peaks banked by the officer log reads -----------------------------------------
  local hours = type(gs) == "table" and type(gs.hours) == "table" and gs.hours or nil
  local peaks, peakAny = {}, false
  for b = 0, 7 do
    local avg = 0
    local hb = hours and hours[b] or nil
    if type(hb) == "table" and (hb.n or 0) > 0 then
      avg = math.floor((hb.sum or 0) / hb.n + 0.5)
      if avg > 0 then peakAny = true end
    end
    peaks[#peaks + 1] = avg
  end
  data.peaks, data.peakAny = peaks, peakAny

  local audit = type(gs) == "table" and type(gs.auditCounts) == "table" and gs.auditCounts or nil
  data.audit = audit

  -- who runs our addon: the version a member last answered with ------------------------------
  local known, outdated, oldNames = 0, 0, {}
  local mv = om and type(om.MemberVersionOf) == "function" and om.MemberVersionOf or nil
  if mv then
    local myNums = ParseVersion(MyVersion()) or { 0 }
    for _, nm in ipairs(names) do
      local okV, v = pcall(mv, nm)
      if okV and type(v) == "string" and v ~= "" then
        known = known + 1
        local tv = ParseVersion(v)
        if tv and NewerVersion(myNums, tv) then
          outdated = outdated + 1
          if #oldNames < 12 then oldNames[#oldNames + 1] = tostring(nm) .. "  (v" .. v .. ")" end
        end
      end
    end
  end
  data.myKnown, data.myOutdated, data.myOldNames = known, outdated, oldNames
  return data
end

-- -------------------------------------------------------------------------------------------
-- the drawing: flat textures and font strings only, our palette, selawik headings
-- -------------------------------------------------------------------------------------------

local function Title(parent, text)
  local t = W.Text(parent, "GameFontNormal", text)
  if W.OLY_BOLD then
    pcall(function()
      local size = select(2, t:GetFont()) or 12
      t:SetFont(W.OLY_BOLD, size)
    end)
  end
  local hr, hg, hb = Heading()
  t:SetTextColor(hr, hg, hb)
  t:SetPoint("TOPLEFT", 16, -12)
  return t
end

-- A panel: one W.Box with a selawik bold heading, a grey hint to its right and a muted
-- "no data yet" line the fill shows when the data is missing. Olympus: a full-width card of
-- the stacked column, 16px inner padding (our design tokens).
local function Panel(parent, title, hintKey)
  local L = ns.L
  local box = W.Box(parent)
  box.TitleText = Title(box, title)
  local hint = hintKey and L[hintKey] or nil
  if hint then
    box.HintText = W.Text(box, "GameFontDisableSmall", hint)
    box.HintText:SetPoint("LEFT", box.TitleText, "RIGHT", 8, 0)
    box.HintText:SetPoint("RIGHT", box, "RIGHT", -16, 0)
    box.HintText:SetWordWrap(false)
  end
  box.Empty = W.Text(box, "GameFontDisableSmall", L.STATS_NO_DATA)
  box.Empty:SetPoint("TOPLEFT", 16, -34)
  box.Empty:Hide()
  function box:SetEmpty(empty)
    if empty then self.Empty:Show() else self.Empty:Hide() end
  end
  return box
end

-- Rows of the census bar: label | track | fill | count (W.BarRow), repainted in our monochrome
-- look unless the row carries a colour of its own (class colours). countWidth: the count column
-- is fixed to the widest text the row will carry, so every count reads on one line.
local function Bars(box, n, labelWidth, countWidth)
  local rows = {}
  for i = 1, n do
    rows[i] = W.BarRow(box, labelWidth or 110)
    if countWidth then
      rows[i].Count:SetWidth(countWidth)
      rows[i].Count:SetWordWrap(false)
    end
  end
  local self = { rows = rows }
  function self:Arrange(top, avail, left, right)
    local pitch = math.max(10, math.min(18, avail / math.max(1, n)))
    for i, row in ipairs(rows) do
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", box, "TOPLEFT", left, top - (i - 1) * pitch)
      row:SetPoint("RIGHT", box, "RIGHT", right, 0)
      row:SetHeight(math.min(16, pitch - 2))
    end
  end
  function self:Set(i, label, value, max, count, r, g, b)
    local row = rows[i]
    if not row then return end
    if label then
      local hr, hg, hb = Heading() -- resolved at every call: the palette follows the live mode
      row:SetData(label, value, max, r or hr, g or hg, b or hb)
      -- the fill takes the BARFILL token, not the heading ink the label wears: SetData paints
      -- label and fill from the same r,g,b, and in dark mode the heading ink (0.840, near-white
      -- at the row's 0.85 alpha) shouts against the recessed track where the mid-slate barfill
      -- belongs; an explicit colour from a caller still wins for both
      if row.Fill and row.Fill.SetColorTexture then
        local fr, fg, fb
        if r then fr, fg, fb = r, g, b else fr, fg, fb = BarFill() end
        row.Fill:SetColorTexture(fr, fg, fb, 0.85)
      end
      row.Count:SetText(count or tostring(value))
      row:Show()
    else
      row:Hide()
    end
  end
  return self
end

-- One stat tile: a big number over a grey caption.
local function Tile(box)
  local t = {}
  t.Value = W.Text(box, "GameFontNormalHuge")
  t.Value:SetTextColor(Heading())
  t.Label = W.Text(box, "GameFontDisableSmall")
  function t:Set(value, label)
    self.Value:SetText(value)
    self.Label:SetText(label)
  end
  return t
end

-- A column chart: n flat columns with their track behind them, the count on top of the fill and
-- a caption under the column; every column brightens on hover and can carry a tooltip.
local function VBars(box, n)
  local trk = Mode().track
  local cols = {}
  for i = 1, n do
    local col = ns.CreateFrame("Button", nil, box)
    col:EnableMouse(true)
    W.OlyHover(col)
    col.Track = col:CreateTexture(nil, "BACKGROUND")
    col.Track:SetColorTexture(trk[1], trk[2], trk[3], 0.55)
    col.Track:SetAllPoints()
    col.Fill = col:CreateTexture(nil, "ARTWORK")
    col.Fill:SetPoint("BOTTOMLEFT", col, "BOTTOMLEFT", 1, 0)
    col.Fill:SetPoint("BOTTOMRIGHT", col, "BOTTOMRIGHT", -1, 0)
    col.Fill:SetHeight(0)
    col.Count = W.Text(col, "GameFontHighlightSmall")
    col.Count:SetPoint("BOTTOM", col.Fill, "TOP", 0, 1)
    col.Count:SetTextColor(Heading())
    col.Label = W.Text(col, "GameFontDisableSmall")
    col.Label:SetPoint("TOP", col, "BOTTOM", 0, 1)
    col:SetScript("OnEnter", function(self)
      if not (self.tipTitle or self.tipLines) then return end
      if GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.tipTitle then GameTooltip:SetText(self.tipTitle, 1, 1, 1) end
        for _, line in ipairs(type(self.tipLines) == "table" and self.tipLines or {}) do
          local tr, tg, tb = TipInk()
          GameTooltip:AddLine(line, tr, tg, tb, true)
        end
        GameTooltip:Show()
      end
    end)
    col:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    cols[i] = col
  end
  local self = { cols = cols }
  -- top: y of the chart's top edge (negative), height: of the chart, labels: captions under it.
  -- capW: an optional width cap - a full-width card must not turn the columns into huge slabs;
  -- the columns keep their step and are centred inside it.
  function self:Arrange(top, height, left, width, capW)
    local step = width / math.max(1, n)
    local colW = math.max(8, math.min(capW or math.huge, step - 3))
    for i, col in ipairs(cols) do
      col:ClearAllPoints()
      col:SetPoint("TOPLEFT", box, "TOPLEFT", left + (i - 1) * step + math.floor((step - colW) / 2 + 0.5), top)
      col:SetSize(colW, height)
      col.Label:ClearAllPoints()
      col.Label:SetPoint("TOP", col, "BOTTOM", 0, 1)
      col.Label:SetWidth(step)
      col.Label:SetJustifyH("CENTER")
    end
    self.colW, self.height = colW, height
  end
  -- value/max sizes the fill, countText sits on it, tipTitle/tipLines are the hover's, alpha is
  -- the fill's opacity (the class-coloured columns take a calmer one)
  function self:Set(i, value, max, countText, r, g, b, tipTitle, tipLines, alpha)
    local col = cols[i]
    if not col then return end
    local h = (max and max > 0) and math.max(1, self.height * math.min(1, value / max)) or 0
    if (tonumber(value) or 0) <= 0 then
      col.Fill:SetHeight(0)
      col.Count:SetText("")
      col.tipTitle, col.tipLines = nil, nil
      return
    end
    col.Fill:SetHeight(h)
    local fr, fg, fb = r, g, b
    if fr == nil then fr, fg, fb = Heading() end -- never the old white fallback (invisible on paper)
    col.Fill:SetColorTexture(fr, fg, fb, alpha or 0.92)
    local hr, hg, hb = Heading()
    col.Count:SetTextColor(hr, hg, hb)
    local ar, ag, ab = Accent()
    col.Label:SetTextColor(ar, ag, ab)
    col.Count:SetText(countText or tostring(value))
    col.tipTitle, col.tipLines = tipTitle, tipLines
  end
  function self:Label(i, text) if cols[i] then cols[i].Label:SetText(text or "") end end
  return self
end

-- A horizontal stacked bar (the kill layers, our install check): a track slot with a thin hairline
-- frame, the flat segments laid left to right inside it (one colour at falling alphas, the last
-- segment in the faintest tone - the steps lift in dark mode so they all read on the dark card,
-- SegAlpha), a legend of chips under it, and an invisible hover button over
-- every segment that names it. The track stays hidden until data fills it.
local function Stack(box)
  local hair = Mode().hair
  local track = ns.CreateFrame("Frame", nil, box)
  track:Hide()
  local edges = {}
  for i = 1, 4 do
    local e = track:CreateTexture(nil, "BORDER")
    e:SetColorTexture(hair[1], hair[2], hair[3], 0.9)
    e:Hide()
    edges[i] = e
  end
  local segments, hits = {}, {}
  for i = 1, 5 do
    local seg = box:CreateTexture(nil, "ARTWORK")
    seg:Hide()
    segments[i] = seg
    local hit = ns.CreateFrame("Button", nil, box)
    hit:EnableMouse(true)
    hit:Hide()
    hit:SetScript("OnEnter", function(self)
      if self.tipText and GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tipText, 1, 1, 1)
        GameTooltip:Show()
      end
    end)
    hit:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    hits[i] = hit
  end
  local legend = {}
  for i = 1, 5 do
    local chip = box:CreateTexture(nil, "ARTWORK")
    local cr, cg, cb = Heading()
    chip:SetColorTexture(cr, cg, cb, 1)
    chip:SetSize(8, 8)
    chip:Hide()
    local text = W.Text(box, "GameFontHighlightSmall")
    text:SetTextColor(Accent())
    text:Hide()
    legend[i] = { chip = chip, text = text }
  end
  local self = { segments = segments, legend = legend, edges = edges, hits = hits, track = track }
  function self:Arrange(top, left, width)
    self.top, self.left, self.width = top, left, width
    track:ClearAllPoints()
    track:SetPoint("TOPLEFT", box, "TOPLEFT", left, top)
    track:SetPoint("BOTTOMRIGHT", box, "TOPLEFT", left + width, top - 14)
    -- where the track sits, recorded for the tests and for reading the geometry back
    track.pts = {
      { "TOPLEFT", box, "TOPLEFT", left, top },
      { "BOTTOMRIGHT", box, "TOPLEFT", left + width, top - 14 },
    }
    -- the four one-pixel hairline edges of the frame
    edges[1]:ClearAllPoints()
    edges[1]:SetPoint("TOPLEFT", track, "TOPLEFT", 0, 0)
    edges[1]:SetWidth(width)
    edges[1]:SetHeight(1)
    edges[2]:ClearAllPoints()
    edges[2]:SetPoint("BOTTOMLEFT", track, "BOTTOMLEFT", 0, 0)
    edges[2]:SetWidth(width)
    edges[2]:SetHeight(1)
    edges[3]:ClearAllPoints()
    edges[3]:SetPoint("TOPLEFT", track, "TOPLEFT", 0, 0)
    edges[3]:SetWidth(1)
    edges[3]:SetHeight(14)
    edges[4]:ClearAllPoints()
    edges[4]:SetPoint("TOPRIGHT", track, "TOPRIGHT", 0, 0)
    edges[4]:SetWidth(1)
    edges[4]:SetHeight(14)
    for i, row in ipairs(legend) do
      row.chip:ClearAllPoints()
      row.chip:SetPoint("TOPLEFT", box, "TOPLEFT", left, top - 24 - (i - 1) * 15)
      row.text:ClearAllPoints()
      row.text:SetPoint("LEFT", row.chip, "RIGHT", 5, 0)
      row.text:SetPoint("RIGHT", box, "RIGHT", -16, 0)
      row.text:SetJustifyH("LEFT")
      row.text:SetWordWrap(false)
    end
  end
  -- list: { label, count, alpha } of the segments in draw order; an empty list clears the bar
  function self:Fill(list)
    local total = 0
    for _, e in ipairs(list) do total = total + (e.count or 0) end
    local x = 0
    for i, e in ipairs(list) do
      local seg, hit = segments[i], hits[i]
      local share = total > 0 and (e.count or 0) / total or 0
      local w = math.floor(self.width * share + 0.5)
      local last = i == #list
      if last then w = math.max(0, self.width - x) end
      if e.count and e.count > 0 and w > 0 then
        local hr, hg, hb = Heading()
        seg:ClearAllPoints()
        seg:SetPoint("TOPLEFT", box, "TOPLEFT", self.left + x, self.top)
        seg:SetWidth(w)
        seg:SetHeight(14)
        seg:SetColorTexture(hr, hg, hb, SegAlpha(e.alpha or 1))
        seg:Show()
        hit:ClearAllPoints()
        hit:SetPoint("TOPLEFT", box, "TOPLEFT", self.left + x, self.top)
        hit:SetSize(w, 14)
        hit.tipText = e.label and (e.label .. "  -  " .. tostring(e.count or 0)) or nil
        hit:Show()
      else
        seg:Hide()
        hit:Hide()
        hit.tipText = nil
      end
      x = x + w
      local row = legend[i]
      local ar, ag, ab = Heading()
      if e.label then
        row.chip:SetColorTexture(ar, ag, ab, SegAlpha(e.alpha or 1))
        row.chip:Show()
        row.text:SetText(e.label .. "  -  " .. tostring(e.count or 0))
        row.text:Show()
      else
        row.chip:Hide()
        row.text:Hide()
      end
    end
    for i = #list + 1, #segments do
      segments[i]:Hide()
      hits[i]:Hide()
      hits[i].tipText = nil
    end
    for i = #list + 1, #legend do
      legend[i].chip:Hide()
      legend[i].text:Hide()
    end
    if total > 0 and #list > 0 then
      track:Show()
      for _, e in ipairs(edges) do e:Show() end
    else
      track:Hide()
      for _, e in ipairs(edges) do e:Hide() end
    end
  end
  return self
end

-- -------------------------------------------------------------------------------------------
-- the palette, re-resolved on every refresh
-- -------------------------------------------------------------------------------------------
-- The tab paints most of its colours once, while it is built; a mode toggle (or a tab built
-- before the saved variables were read) would leave the other mode's colours behind - the
-- dark-on-dark report. Retint repaints every colour the tab owns from the palette as it stands
-- NOW (OlympusMytikasDB.darkMode, read live through W.OlyDark); the per-refresh fills (the bar
-- rows, the segments, the columns) resolve their colours inside their own Set/Fill calls, and the
-- segments' alpha steps lift in dark mode at draw time (SegAlpha).
local function Retint(view)
  local m = Mode()
  local hr, hg, hb = m.heading[1], m.heading[2], m.heading[3] -- headings, counts, big numbers
  local ar, ag, ab = m.muted[1], m.muted[2], m.muted[3]     -- labels, sub-text, legend chips
  local tr, tg, tb = m.track[1], m.track[2], m.track[3]      -- the recessed chart tracks
  -- the twelve panel cards: their face, hairline edge, title, hint and empty line
  for _, box in ipairs(view.Panels or {}) do
    if box.SetBackdropColor and box.SetBackdropBorderColor and type(m.card) == "table" then
      box:SetBackdropColor(m.card[1], m.card[2], m.card[3], 1)
      box:SetBackdropBorderColor(m.hair[1], m.hair[2], m.hair[3], 1)
    end
    if box.TitleText then box.TitleText:SetTextColor(hr, hg, hb) end
    if box.HintText then box.HintText:SetTextColor(ar, ag, ab) end
    if box.Empty then box.Empty:SetTextColor(ar, ag, ab) end
  end
  -- the toolbar hint on the left of the page bar
  if view.BarHint then view.BarHint:SetTextColor(ar, ag, ab) end
  -- the horizontal bar rows: count in the heading family, the track groove in the mode's token
  for _, bars in ipairs({ view.Hunters, view.ZoneRows, view.TenRows, view.CohRows,
    view.GainRows, view.FamRows, view.AchRows }) do
    for _, row in ipairs(bars.rows or {}) do
      if row.Label then row.Label:SetTextColor(hr, hg, hb) end
      if row.Count then row.Count:SetTextColor(hr, hg, hb) end
      if row.Fill and row.Fill.SetColorTexture then
        row.Fill:SetColorTexture(m.barfill[1], m.barfill[2], m.barfill[3], 0.85)
      end
      if row.Track and row.Track.SetColorTexture then row.Track:SetColorTexture(tr, tg, tb, 1) end
    end
  end
  -- the stat tiles: the big number, its caption
  for _, tile in ipairs(view.BoardTiles or {}) do
    tile.Value:SetTextColor(hr, hg, hb)
    tile.Label:SetTextColor(ar, ag, ab)
  end
  for _, tile in ipairs(view.PoolTiles or {}) do
    tile.Value:SetTextColor(hr, hg, hb)
    tile.Label:SetTextColor(ar, ag, ab)
  end
  if view.MyTile then
    view.MyTile.Value:SetTextColor(hr, hg, hb)
    view.MyTile.Label:SetTextColor(ar, ag, ab)
  end
  -- the column charts: count, caption, track (the fills resolve their colour inside Set)
  for _, bars in ipairs({ view.Killers, view.PoolBars, view.Peaks }) do
    for _, col in ipairs(bars.cols or {}) do
      col.Count:SetTextColor(hr, hg, hb)
      col.Label:SetTextColor(ar, ag, ab)
      if col.Track and col.Track.SetColorTexture then col.Track:SetColorTexture(tr, tg, tb, 0.55) end
    end
  end
  -- the stacked bars: the hairline frame, the legend chips' text (segments resolve inside Fill)
  for _, stack in ipairs({ view.Stack, view.MyStack }) do
    for _, e in ipairs(stack.edges or {}) do
      if e.SetColorTexture then e:SetColorTexture(m.hair[1], m.hair[2], m.hair[3], 0.9) end
    end
    for _, row in ipairs(stack.legend or {}) do row.text:SetTextColor(ar, ag, ab) end
  end
  -- the summary lines
  if view.TenAudit then view.TenAudit:SetTextColor(ar, ag, ab) end
  if view.FamSum then view.FamSum:SetTextColor(ar, ag, ab) end
  if view.AchSum then view.AchSum:SetTextColor(ar, ag, ab) end
end

-- -------------------------------------------------------------------------------------------
-- the tab
-- -------------------------------------------------------------------------------------------

local function Build(panel)
  local L = ns.L
  local view = {}
  local page = W.Page(panel)
  local body = page.Body

  -- the toolbar hint: keep a handle so the retint reaches it
  local barHint = W.Text(page.Bar, "GameFontDisableSmall", L.STATS_HINT)
  page:Left(barHint, 2)
  view.BarHint = barHint

  -- Olympus: the twelve panels are full-width stacked cards now (our design tokens: 12px between
  -- the cards, 16px inner padding), laid in one scrolling column like the KoS board's list.
  local scroll = ns.CreateFrame("ScrollFrame", nil, body, "UIPanelScrollFrameTemplate")
  for _, region in ipairs({ scroll:GetRegions() }) do
    if type(region) == "table" and region.GetObjectType and region:GetObjectType() == "Texture" then
      pcall(region.Hide, region)
    end
  end
  if W.SlimScrollBar then W.SlimScrollBar(scroll, 4) end -- our slim track, as the board's list
  local content = ns.CreateFrame("Frame", nil, scroll)
  content:SetSize(1, 1)
  scroll:SetScrollChild(content)
  view.Scroll, view.Content = scroll, content

  -- the kill board, the kill layers, the danger zones ------------------------------------------
  local boardBox = Panel(content, "Kill board", "STATS_BOARD_HINT")
  view.BoardTiles = { Tile(boardBox), Tile(boardBox), Tile(boardBox), Tile(boardBox) }
  view.Hunters = Bars(boardBox, 5, 120, 44)

  local layersBox = Panel(content, "Kill layers", "STATS_LAYERS_HINT")
  view.Stack = Stack(layersBox)

  local zonesBox = Panel(content, "Danger zones", "STATS_ZONES_HINT")
  view.ZoneRows = Bars(zonesBox, 6, 130, 44)

  -- the killers, the pool, our install check ---------------------------------------------------
  local killersBox = Panel(content, "Killer classes", "STATS_KILLERS_HINT")
  view.Killers = VBars(killersBox, 9)

  local poolBox = Panel(content, "Monthly prize pool", "STATS_POOL_HINT")
  view.PoolTiles = { Tile(poolBox), Tile(poolBox), Tile(poolBox) }
  view.PoolBars = VBars(poolBox, 6)

  local myBox = Panel(content, "Mytikas", "STATS_MYTIKAS_HINT")
  view.MyTile = Tile(myBox)
  view.MyStack = Stack(myBox)

  -- tenure, retention, level gains --------------------------------------------------------------
  local tenBox = Panel(content, "Tenure & movement", "STATS_TENURE_HINT")
  view.TenRows = Bars(tenBox, 5, 120, 44)
  view.TenAudit = W.Text(tenBox, "GameFontDisableSmall")
  view.TenAudit:SetPoint("TOPLEFT", 16, -8) -- placed by the layout
  view.TenAudit:SetJustifyH("LEFT")
  view.TenAudit:SetWordWrap(false)

  local cohBox = Panel(content, "Retention cohorts", "STATS_RETENTION_HINT")
  view.CohRows = Bars(cohBox, 4, 110, 96)

  local gainBox = Panel(content, "Level gains", "STATS_GAINS_HINT")
  view.GainRows = Bars(gainBox, 5, 120, 44)

  -- online peaks, alt families, achievements ----------------------------------------------------
  local peakBox = Panel(content, "Online peaks", "STATS_PEAKS_HINT")
  view.Peaks = VBars(peakBox, 8)

  local famBox = Panel(content, "Alt families", "STATS_FAMILY_HINT")
  view.FamRows = Bars(famBox, 5, 110, 44)
  view.FamSum = W.Text(famBox, "GameFontDisableSmall")

  local achBox = Panel(content, "Achievements", "STATS_ACH_HINT")
  view.AchRows = Bars(achBox, 5, 120, 44)
  view.AchSum = W.Text(achBox, "GameFontDisableSmall")

  local panels = { boardBox, layersBox, zonesBox, killersBox, poolBox, myBox,
    tenBox, cohBox, gainBox, peakBox, famBox, achBox }
  view.Panels = panels

  -- the stacked column: every panel is one full-width card, 12px between the cards, 16px inner
  -- padding (our design tokens). Each card keeps its own height - the drawings re-flow into the
  -- wider card, the column scrolls under the toolbar.
  local GAP, PAD = 12, 16
  local HEIGHTS = { 178, 152, 160, 134, 168, 140, 158, 124, 142, 126, 156, 156 }
  function view:Layout()
    local width, height = body:GetWidth() or 0, body:GetHeight() or 0
    if width < 200 or height < 200 then return end
    local w = width - 26 -- the scroll bar's room, as the KoS board's list keeps
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -24, 0)
    content:SetSize(w, 1)
    local y = 0
    for i, box in ipairs(panels) do
      local h = HEIGHTS[i] or 140
      box:ClearAllPoints()
      box:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
      box:SetSize(w, h)
      box:SetEmpty(false)
      y = y + h + GAP
    end
    content:SetHeight(y - GAP)
    local innerW = w - PAD * 2
    -- kill board: the four tiles share the card's width, the hunter bars under them
    local tilesW = innerW / 4
    for i, tile in ipairs(view.BoardTiles) do
      tile.Value:ClearAllPoints()
      tile.Value:SetPoint("TOPLEFT", boardBox, "TOPLEFT", PAD + (i - 1) * tilesW, -36)
      tile.Value:SetWidth(tilesW - 8)
      tile.Label:ClearAllPoints()
      tile.Label:SetPoint("TOPLEFT", tile.Value, "BOTTOMLEFT", 0, 0)
      tile.Label:SetWidth(tilesW - 8)
    end
    view.Hunters:Arrange(-76, HEIGHTS[1] - 88, PAD, -PAD)
    -- kill layers: stacked bar and legend
    view.Stack:Arrange(-44, PAD, innerW)
    -- danger zones
    view.ZoneRows:Arrange(-44, HEIGHTS[3] - 56, PAD, -PAD)
    -- killer classes: the columns over their captions, capped so the wide card cannot turn them
    -- into huge slabs (34px wide, 56px tall, centred in their step)
    view.Killers:Arrange(-44, math.min(HEIGHTS[4] - 70, 56), PAD, innerW, 34)
    -- pool: three tiles over six month columns
    local poolW = innerW / 3
    for i, tile in ipairs(view.PoolTiles) do
      tile.Value:ClearAllPoints()
      tile.Value:SetPoint("TOPLEFT", poolBox, "TOPLEFT", PAD + (i - 1) * poolW, -36)
      tile.Value:SetWidth(poolW - 8)
      tile.Label:ClearAllPoints()
      tile.Label:SetPoint("TOPLEFT", tile.Value, "BOTTOMLEFT", 0, 0)
      tile.Label:SetWidth(poolW - 8)
    end
    view.PoolBars:Arrange(-76, HEIGHTS[5] - 102, PAD, innerW)
    -- mytikas: the headline over the two-segment bar and its legend
    view.MyTile.Value:ClearAllPoints()
    view.MyTile.Value:SetPoint("TOPLEFT", myBox, "TOPLEFT", PAD, -36)
    view.MyTile.Value:SetWidth(innerW)
    view.MyTile.Label:ClearAllPoints()
    view.MyTile.Label:SetPoint("TOPLEFT", view.MyTile.Value, "BOTTOMLEFT", 0, 0)
    view.MyTile.Label:SetWidth(innerW)
    view.MyStack:Arrange(-76, PAD, innerW)
    -- tenure: bars with the audit line under the heading hint
    view.TenAudit:ClearAllPoints()
    view.TenAudit:SetPoint("TOPLEFT", tenBox, "TOPLEFT", PAD, -32)
    view.TenAudit:SetPoint("RIGHT", tenBox, "RIGHT", -PAD, 0)
    view.TenRows:Arrange(-56, HEIGHTS[7] - 68, PAD, -PAD)
    view.CohRows:Arrange(-44, HEIGHTS[8] - 56, PAD, -PAD)
    view.GainRows:Arrange(-44, HEIGHTS[9] - 56, PAD, -PAD)
    -- online peaks: columns with captions
    view.Peaks:Arrange(-44, HEIGHTS[10] - 70, PAD, innerW)
    -- families and achievements: rows with a summary line at the bottom
    view.FamRows:Arrange(-44, HEIGHTS[11] - 72, PAD, -PAD)
    view.FamSum:ClearAllPoints()
    view.FamSum:SetPoint("BOTTOMLEFT", famBox, "BOTTOMLEFT", PAD, 12)
    view.FamSum:SetPoint("RIGHT", famBox, "RIGHT", -PAD, 0)
    view.AchRows:Arrange(-44, HEIGHTS[12] - 72, PAD, -PAD)
    view.AchSum:ClearAllPoints()
    view.AchSum:SetPoint("BOTTOMLEFT", achBox, "BOTTOMLEFT", PAD, 12)
    view.AchSum:SetPoint("RIGHT", achBox, "RIGHT", -PAD, 0)
  end

  function view:Refresh()
    Retint(self) -- the palette re-resolved from OlympusMytikasDB.darkMode on every refresh
    self:Layout()
    local ok, data = pcall(Collect)
    data = (ok and type(data) == "table") and data or {}

    -- kill board -----------------------------------------------------------------------------
    local hasBoard = (data.tracked or 0) > 0
    boardBox:SetEmpty(not hasBoard)
    local tiles = view.BoardTiles
    if tiles[1] then tiles[1]:Set(tostring(data.tracked or 0), L.STATS_TRACKED) end
    if tiles[2] then tiles[2]:Set(tostring(data.live or 0), L.STATS_LIVE) end
    if tiles[3] then tiles[3]:Set(tostring(data.perm or 0), L.STATS_PERM) end
    if tiles[4] then tiles[4]:Set(Gold(data.funded), L.STATS_FUNDED) end
    local maxHunter = 1
    for i = 1, 5 do
      local h = data.hunters and data.hunters[i] or nil
      if h then maxHunter = math.max(maxHunter, h.n) end
    end
    local sn = data.om and type(data.om.ShortName) == "function" and data.om.ShortName or nil
    for i = 1, 5 do
      local h = data.hunters and data.hunters[i] or nil
      if h then
        local name = sn and (select(2, pcall(sn, tostring(h.name)))) or tostring(h.name)
        view.Hunters:Set(i, tostring(name or h.name), h.n, maxHunter,
          tostring(h.n) .. (h.n == 1 and " kill" or " kills"))
      else
        view.Hunters:Set(i, nil)
      end
    end

    -- kill layers -----------------------------------------------------------------------------
    local hasLayers = (data.deaths or 0) > 0
    layersBox:SetEmpty(not hasLayers)
    if not hasLayers then view.Stack:Fill({}) end -- clear a bar left over from an earlier fill
    if hasLayers then
      local list = {}
      local sorted = {}
      for lay, count in pairs(data.layerCounts or {}) do sorted[#sorted + 1] = { lay = lay, n = count } end
      table.sort(sorted, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return tostring(a.lay) < tostring(b.lay)
      end)
      local alphas = { 1, 0.78, 0.58, 0.4 }
      for i = 1, math.min(3, #sorted) do
        list[#list + 1] = { label = "Layer " .. tostring(sorted[i].lay), count = sorted[i].n, alpha = alphas[i] }
      end
      if #sorted > 3 then
        local more, moreN = 0, 0
        for i = 4, #sorted do more = more + 1 moreN = moreN + sorted[i].n end
        list[#list + 1] = { label = L.STATS_MORE_LAYERS:format(more), count = moreN, alpha = 0.28 }
      end
      if (data.unknownLayers or 0) > 0 then
        list[#list + 1] = { label = L.STATS_UNKNOWN_LAYER, count = data.unknownLayers, alpha = 0.16 }
      end
      layersBox.HintText:SetText(L.STATS_DEATHS:format(data.deaths or 0,
        (data.deaths or 0) - (data.unknownLayers or 0), data.unknownLayers or 0))
      if #list == 0 then
        list[1] = { label = L.STATS_UNKNOWN_LAYER, count = data.unknownLayers, alpha = 0.16 }
      end
      view.Stack:Fill(list)
    end

    -- danger zones ----------------------------------------------------------------------------
    local hasZones = data.zones and #data.zones > 0
    zonesBox:SetEmpty(not hasZones)
    local maxZone = 1
    for i = 1, 6 do
      local z = hasZones and data.zones[i] or nil
      if z then maxZone = math.max(maxZone, z.n) end
    end
    for i = 1, 6 do
      local z = hasZones and data.zones[i] or nil
      if z then view.ZoneRows:Set(i, z.name, z.n, maxZone) else view.ZoneRows:Set(i, nil) end
    end

    -- killer classes: columns in class colours, hover shows the names behind -------------------
    local hasClasses = data.classes and #data.classes > 0
    killersBox:SetEmpty(not hasClasses)
    local maxClass = 1
    for i = 1, 9 do
      local c = hasClasses and data.classes[i] or nil
      if c then maxClass = math.max(maxClass, c.n) end
    end
    for i = 1, 9 do
      local c = hasClasses and data.classes[i] or nil
      if c then
        local cr, cg, cb = W.ClassColor(c.code)
        local tip = {}
        for n = 1, math.min(10, #c.names) do tip[#tip + 1] = tostring(c.names[n]) end
        if #c.names > 10 then tip[#tip + 1] = "and " .. (#c.names - 10) .. " more" end
        view.Killers:Set(i, c.n, maxClass, tostring(c.n), cr, cg, cb,
          ClassLabel(c.code) .. " - " .. c.n, tip, 0.6)
        view.Killers:Label(i, SHORT[c.code] or c.code)
      else
        view.Killers:Set(i, 0, maxClass)
        view.Killers:Label(i, "")
      end
    end

    -- the monthly pool ------------------------------------------------------------------------
    local poolMax = 1
    local hasPool = false
    for _, e in ipairs(data.pool or {}) do
      poolMax = math.max(poolMax, e.value)
      if e.value > 0 then hasPool = true end
    end
    if (data.funded or 0) > 0 then hasPool = true end
    poolBox:SetEmpty(not hasPool)
    local poolTiles = view.PoolTiles
    if poolTiles[1] then
      local this = 0
      for _, e in ipairs(data.pool or {}) do
        if e.key == data.poolMonth then this = e.value end
      end
      poolTiles[1]:Set(this .. "g", L.STATS_POOL)
      poolTiles[2]:Set(Gold(data.funded), L.STATS_FUNDED)
      poolTiles[3]:Set(tostring(data.live or 0), L.STATS_LIVE)
    end
    for i, e in ipairs(data.pool or {}) do
      if i <= 6 then
        view.PoolBars:Set(i, e.value, poolMax, tostring(e.value), BarFill())
        view.PoolBars:Label(i, e.key:sub(6, 7) .. "/" .. e.key:sub(3, 4))
      end
    end
    for i = #(data.pool or {}) + 1, 6 do
      view.PoolBars:Set(i, 0, poolMax)
      view.PoolBars:Label(i, "")
    end

    -- who runs our addon ----------------------------------------------------------------------
    local known, outdated = data.myKnown or 0, data.myOutdated or 0
    local of = (data.online or 0) > 0 and data.online or (data.total or 0)
    local hasMy = known > 0
    myBox:SetEmpty(not hasMy)
    if not hasMy then view.MyStack:Fill({}) end -- clear a bar left over from an earlier fill
    if hasMy then
      view.MyTile:Set(known .. " / " .. of, L.STATS_MYTIKAS_RUN:format(known, of, outdated))
      local up = math.max(0, known - outdated)
      local list = {}
      if known > 0 then
        list[1] = { label = L.STATS_UP_TO_DATE, count = up, alpha = 0.85 }
        if outdated > 0 then
          list[2] = { label = L.STATS_OUTDATED, count = outdated, alpha = 0.16 }
        end
      end
      view.MyStack:Fill(list)
    end

    -- tenure -----------------------------------------------------------------------------------
    local hasTen = (data.trackedBank or 0) > 0
    tenBox:SetEmpty(not hasTen)
    if not hasTen then view.TenAudit:SetText("") end
    if hasTen then
      local audit = data.audit
      -- joins and leaves are the Overview changes box's to show (the same event log, richer there);
      -- the promotions are ours, they are not listed anywhere in the census
      if type(audit) == "table" and (audit.promote or 0) > 0 then
        view.TenAudit:SetText(L.STATS_AUDIT:format(audit.promote or 0))
      else
        view.TenAudit:SetText("")
      end
      local tenLabels = { "< 30 days", "30-90 days", "90-180 days", "180+ days", L.STATS_UNTRACKED }
      local maxTen = 1
      for i = 1, 5 do maxTen = math.max(maxTen, data.tenB[i] or 0) end
      for i = 1, 5 do
        view.TenRows:Set(i, tenLabels[i], data.tenB[i] or 0, maxTen)
      end
    end

    -- retention ---------------------------------------------------------------------------------
    local cohTot, cohPres = data.cohTot or { 0, 0, 0, 0 }, data.cohPres or { 0, 0, 0, 0 }
    local hasCoh = (cohTot[1] or 0) + (cohTot[2] or 0) + (cohTot[3] or 0) + (cohTot[4] or 0) > 0
    cohBox:SetEmpty(not hasCoh)
    if hasCoh then
      local cohLabels = { "< 30 days", "30-90 days", "90-180 days", "180+ days" }
      for i = 1, 4 do
        if (cohTot[i] or 0) > 0 then
          local pct = math.floor((cohPres[i] or 0) * 100 / cohTot[i] + 0.5)
          view.CohRows:Set(i, cohLabels[i], cohPres[i] or 0, cohTot[i],
            (cohPres[i] or 0) .. "/" .. cohTot[i] .. " (" .. pct .. "%)")
        else
          view.CohRows:Set(i, nil)
        end
      end
    end

    -- level gains ---------------------------------------------------------------------------------
    local hasGains = data.gains and #data.gains > 0
    gainBox:SetEmpty(not hasGains)
    local maxGain = 1
    for i = 1, 5 do
      local g = hasGains and data.gains[i] or nil
      if g then maxGain = math.max(maxGain, g.g) end
    end
    for i = 1, 5 do
      local g = hasGains and data.gains[i] or nil
      if g then
        view.GainRows:Set(i, tostring(g.name), g.g, maxGain, "+" .. g.g)
      else
        view.GainRows:Set(i, nil)
      end
    end

    -- online peaks ---------------------------------------------------------------------------------
    peakBox:SetEmpty(not data.peakAny)
    if not data.peakAny then
      for b = 1, 8 do -- clear columns left over from an earlier fill
        view.Peaks:Set(b, 0, 1)
        view.Peaks:Label(b, "")
      end
    end
    if data.peakAny then
      local maxPeak = 1
      for _, avg in ipairs(data.peaks or {}) do maxPeak = math.max(maxPeak, avg) end
      local sum, n = 0, 0
      for _, avg in ipairs(data.peaks or {}) do sum = sum + avg n = n + 1 end
      peakBox.HintText:SetText(L.STATS_ONLINE_AVG:format(n > 0 and math.floor(sum / n + 0.5) or 0))
      for b = 1, 8 do
        local avg = data.peaks and data.peaks[b] or 0
        view.Peaks:Set(b, avg, maxPeak, tostring(avg), BarFill())
        view.Peaks:Label(b, string.format("%02d-%02d", (b - 1) * 3, (b - 1) * 3 + 2))
      end
    end

    -- alt families --------------------------------------------------------------------------------
    local hasFam = (data.famCount or 0) > 0
    famBox:SetEmpty(not hasFam)
    if hasFam then
      local maxFam = 1
      for i = 1, 5 do
        local f = data.families[i]
        if f then maxFam = math.max(maxFam, f.n) end
      end
      for i = 1, 5 do
        local f = data.families[i]
        if f then view.FamRows:Set(i, f.name, f.n, maxFam) else view.FamRows:Set(i, nil) end
      end
      view.FamSum:SetText(L.STATS_FAMILY_SUM:format(data.famCount, data.famMembers))
    end

    -- achievements --------------------------------------------------------------------------------
    local hasAch = (data.achCount or 0) > 0
    achBox:SetEmpty(not hasAch)
    if hasAch then
      view.AchSum:SetText(L.STATS_ACH_SUM:format(data.achSum or 0,
        math.floor((data.achSum or 0) / data.achCount)))
      local maxAch = 1
      for i = 1, 5 do
        local a = data.achTop[i]
        if a then maxAch = math.max(maxAch, a.pts) end
      end
      for i = 1, 5 do
        local a = data.achTop[i]
        if a then view.AchRows:Set(i, a.name, a.pts, maxAch, tostring(a.pts)) else view.AchRows:Set(i, nil) end
      end
    end
  end

  function view:OnResize() self:Refresh() end

  return view
end

UI.RegisterTab("stats", 12, "TAB_STATS", Build)
