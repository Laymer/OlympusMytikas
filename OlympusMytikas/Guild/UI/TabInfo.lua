-- Info & log tab: message of the day and guild information (edited right here with permission, saved
-- in Blizzard's own edit box shown here, UI/Commands.lua), the guild news with the guild event log in it
-- (Core/News.lua), Guildy settings, and buttons to the Ranks tab and Blizzard's window.
local _, ns = ...
local W = ns.Widgets

-- Olympus Guild: the palette is read live. W.Text and W.Box freeze the mode's colours when a
-- page is built (UI/Widgets.lua resolves the mode once), so a theme toggle left every page
-- already built in the other mode's ink: the dark mode's near-black text over the dark paper.
-- The labels carry no slot of their own, so the repaint reads each text's colour back, matches
-- it against OUR two palettes and repaints it in the same slot of the CURRENT mode
-- (OlympusMytikasDB.darkMode, read live). Colours of their own - class, rarity, the greens and
-- oranges of state - match no palette slot and are left alone. W.Box cards are matched by their
-- hairline border, the floating panels by their accent border over a paper fill. Shared by our
-- UI files (the first one loaded defines it; every page repaints when it shows or the mode turns).
local Tint = ns.OlyTint
if not Tint then
  Tint = { watch = {} }
  ns.OlyTint = Tint
  local SLOTS = { "heading", "muted", "accent", "soft" }
  local EPS = 2 / 255 -- (colours are kept as 8-bit values: a match must survive the rounding)

  local function Palettes()
    if not (W and W.OLY and W.OLY.dark and W.OLY.light and W.OlyDark) then return nil end
    return W.OLY.dark, W.OLY.light, W.OlyDark() and W.OLY.dark or W.OLY.light
  end

  local function Same(c, r, g, b)
    return c ~= nil and math.abs(c[1] - r) < EPS and math.abs(c[2] - g) < EPS and math.abs(c[3] - b) < EPS
  end

  -- which palette slot a text colour stands for (nil: a colour of its own - never repainted)
  local function RoleOf(dark, light, r, g, b)
    for _, slot in ipairs(SLOTS) do
      if Same(dark[slot], r, g, b) or Same(light[slot], r, g, b) then return slot end
    end
    return nil
  end

  local function RepaintText(text, mode, dark, light)
    if type(text.GetTextColor) ~= "function" or type(text.SetTextColor) ~= "function" then return end
    local ok, r, g, b = pcall(text.GetTextColor, text)
    if not ok or type(r) ~= "number" then return end
    local slot = RoleOf(dark, light, r, g, b)
    if slot and mode[slot] then
      local c = mode[slot]
      text:SetTextColor(c[1], c[2], c[3])
    end
  end

  -- W.Box: a hairline border over a card fill; the floating panels: an accent border over paper
  local function RepaintBox(frame, mode, dark, light)
    if type(frame.GetBackdropBorderColor) ~= "function" or type(frame.GetBackdropColor) ~= "function" then return end
    local ok, br, bg, bb, ba = pcall(frame.GetBackdropBorderColor, frame)
    if not ok or type(br) ~= "number" then return end
    local ok2, fr, fg, fb, fa = pcall(frame.GetBackdropColor, frame)
    if not ok2 or type(fr) ~= "number" then return end
    if (Same(dark.hair, br, bg, bb) or Same(light.hair, br, bg, bb))
      and (Same(dark.card, fr, fg, fb) or Same(light.card, fr, fg, fb)) then
      frame:SetBackdropColor(mode.card[1], mode.card[2], mode.card[3], fa or 1)
      frame:SetBackdropBorderColor(mode.hair[1], mode.hair[2], mode.hair[3], ba or 1)
    elseif (Same(dark.accent, br, bg, bb) or Same(light.accent, br, bg, bb))
      and (Same(dark.ground, fr, fg, fb) or Same(light.ground, fr, fg, fb)) then
      frame:SetBackdropColor(mode.ground[1], mode.ground[2], mode.ground[3], fa or 1)
      frame:SetBackdropBorderColor(mode.accent[1], mode.accent[2], mode.accent[3], ba or 1)
    end
  end

  -- a frame with everything under it: its own card, its own texts, then every child
  local function Walk(frame, mode, dark, light)
    RepaintBox(frame, mode, dark, light)
    local ok, regions = pcall(frame.GetRegions, frame)
    if ok and type(regions) == "table" then
      for _, region in ipairs(regions) do
        if type(region) == "table" then RepaintText(region, mode, dark, light) end
      end
    end
    local okKids, kids = pcall(frame.GetChildren, frame)
    if okKids and type(kids) == "table" then
      for _, child in ipairs(kids) do
        if type(child) == "table" and child.GetObjectType then Walk(child, mode, dark, light) end
      end
    end
  end

  -- one watched page, with everything it holds
  function Tint.One(frame)
    local dark, light, mode = Palettes()
    if not (dark and light and mode) or type(frame) ~= "table" then return end
    Walk(frame, mode, dark, light)
  end

  -- every page ever built (a theme turn repaints them all)
  function Tint.Run()
    for i = #Tint.watch, 1, -1 do
      local frame = Tint.watch[i]
      if type(frame) ~= "table" or not frame.GetObjectType then
        table.remove(Tint.watch, i)
      else
        Tint.One(frame)
      end
    end
  end

  -- a page tells us about itself once it is built; it repaints whenever it shows again
  function Tint.Watch(frame)
    if type(frame) ~= "table" or not frame.GetObjectType or rawget(frame, "OlyTintWatch") then return end
    rawset(frame, "OlyTintWatch", true)
    Tint.watch[#Tint.watch + 1] = frame
    if type(frame.HookScript) == "function" then
      pcall(frame.HookScript, frame, "OnShow", function() Tint.One(frame) end)
    end
  end

  -- our palette application (UI/Widgets.lua) runs on every show and theme turn: repaint with it
  if W.OlyApplyTheme and not rawget(W, "OlyTintWrapped") then
    rawset(W, "OlyTintWrapped", true)
    local base = W.OlyApplyTheme
    W.OlyApplyTheme = function(...)
      local ok, dark = pcall(base, ...)
      pcall(Tint.Run)
      if ok then return dark end
    end
  end
end
local UI = ns.UI

-- Olympus Guild: the panel texts below resolve their ink LIVE from the current mode, with palette
-- values of our own (the OlyStats pattern). W.Text freezes the build-time mode's colours, and the
-- shared OlyTint repaint matches texts against the shared W.OLY slots - after a light pass those
-- slots held the light ink even in dark mode (the old in-place alias mutation), so the titles, the
-- MOTD and guild-info bodies and the settings labels stayed near-black on the dark card. Our own
-- literals cannot be corrupted that way, and an explicit SetTextColor needs no slot match: the
-- "(empty)" placeholder (an inline |cff run, immune to the fontstring colour) and Blizzard's
-- borrowed edit box (a template colour matching no slot) are covered the same way, in Refresh
-- and in Editor:Begin.
local INFOPALETTES = {
  dark = { heading = { 0.840, 0.850, 0.870 }, muted = { 0.620, 0.650, 0.690 }, soft = { 0.580, 0.600, 0.640 } },
  light = { heading = { 0.078, 0.082, 0.090 }, muted = { 0.450, 0.470, 0.500 }, soft = { 0.500, 0.520, 0.550 } },
}
local function OlyMode()
  if W and W.OlyDark and W.OlyDark() then return INFOPALETTES.dark end
  return INFOPALETTES.light
end
local function ModeHex(slot)
  local c = OlyMode()[slot]
  return string.format("%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5),
    math.floor(c[3] * 255 + 0.5))
end
-- every text this tab owns, repainted in the current mode (titles and bodies in the heading ink,
-- the settings labels in muted, the count and the empty line in soft; the news chips re-resolve
-- through their own SetValue, which recolours without firing the selection)
local function Retint(view)
  if type(view) ~= "table" then return end
  local m = OlyMode()
  local hr, hg, hb = m.heading[1], m.heading[2], m.heading[3]
  local mr, mg, mb = m.muted[1], m.muted[2], m.muted[3]
  local sr, sg, sb = m.soft[1], m.soft[2], m.soft[3]
  if view.MotdTitle then view.MotdTitle:SetTextColor(hr, hg, hb) end
  if view.Motd then view.Motd:SetTextColor(hr, hg, hb) end
  if view.InfoTitle then view.InfoTitle:SetTextColor(hr, hg, hb) end
  if view.Info then view.Info:SetTextColor(hr, hg, hb) end
  if view.SettingsTitle then view.SettingsTitle:SetTextColor(hr, hg, hb) end
  if view.Title then view.Title:SetTextColor(hr, hg, hb) end
  for _, row in ipairs(view.PlayRows or {}) do
    if row.Label then row.Label:SetTextColor(mr, mg, mb) end
    if row.Value then row.Value:SetTextColor(hr, hg, hb) end
  end
  if view.LogCount then view.LogCount:SetTextColor(sr, sg, sb) end
  if view.LogEmpty then view.LogEmpty:SetTextColor(sr, sg, sb) end
  if view.LogFilter and view.LogFilter.SetValue and view.newsFilter then
    pcall(function() view.LogFilter:SetValue(view.newsFilter) end)
  end
  if view.LogKinds and view.LogKinds.SetValue and view.logKind then
    pcall(function() view.LogKinds:SetValue(view.logKind) end)
  end
end

local EVENT_FORMATS = {
  invite = "GUILDEVENT_TYPE_INVITE", join = "GUILDEVENT_TYPE_JOIN", promote = "GUILDEVENT_TYPE_PROMOTE",
  demote = "GUILDEVENT_TYPE_DEMOTE", remove = "GUILDEVENT_TYPE_REMOVE", quit = "GUILDEVENT_TYPE_QUIT",
}

local function EventLines()
  local lines = {}
  local count = ns.Try(rawget(_G, "GetNumGuildEvents")) or 0
  local getInfo = rawget(_G, "GetGuildEventInfo")
  for i = count, 1, -1 do
    local kind, player1, player2, rank, years, months, days, hours = ns.Try(getInfo, i)
    if kind then
      local fmt = rawget(_G, EVENT_FORMATS[kind] or "") or ns.L["EVENT_" .. kind:upper()]
      local text
      if type(fmt) == "string" then
        local ok, result = pcall(string.format, fmt, ns.Anon.Name(ns.Names.Normalize(player1 or "?")),
          ns.Anon.Name(ns.Names.Normalize(player2 or "?")), ns.Anon.Rank(rank or ""))
        text = ok and result or (kind .. " " .. tostring(ns.Anon.Name(player1)))
      else
        text = kind .. " " .. tostring(ns.Anon.Name(player1))
      end
      local ago = ns.Census.DaysOffline(years, months, days, hours)
      local m = { online = false, daysOffline = ago }
      -- p1: who did it, p2: to whom (invite, remove, promote, demote), rank: the new rank (Core/Away.lua)
      lines[#lines + 1] = { kind = kind, text = text, when = ago and ns.Roster.LastOnlineText(m) or "",
        at = ago and math.floor(ns.Now() - ago * 86400) or 0,
        p1 = player1 and ns.Names.Normalize(player1) or nil, p2 = player2 and ns.Names.Normalize(player2) or nil,
        rank = rank }
    end
  end
  return lines
end

UI.EventLines = EventLines -- (the summary after a login, Game/Away.lua)

-- The mark before a log line, drawn from two small bars (the game font has no arrows): + joined,
-- > invited, ^ promoted, v demoted, - left, x removed. Each shape: the two bars as
-- { width, height, x, y, rotation } around the mark's center, the second one optional.
local D = math.pi / 4
local MARKS = {
  join = { { 9, 2, 0, 0, 0 }, { 2, 9, 0, 0, 0 } },
  quit = { { 9, 2, 0, 0, 0 } },
  remove = { { 10, 2, 0, 0, D }, { 10, 2, 0, 0, -D } },
  promote = { { 7, 2, -2, 0, D }, { 7, 2, 2, 0, -D } },
  demote = { { 7, 2, -2, 0, -D }, { 7, 2, 2, 0, D } },
  invite = { { 7, 2, 0, 2, -D }, { 7, 2, 0, -2, D } },
  legacy = { { 7, 7, 0, 0, D } },                         -- a diamond
  level = { { 7, 2, -2, 2, D }, { 7, 2, 2, 2, -D } },     -- a chevron up, higher than promote's
}
-- news kinds the guild log does not know: gold for legacy challenges, light blue for level 60
local KIND_COLOR = { legacy = { 1, 0.82, 0.3 }, level = { 0.4, 0.85, 1 } }

local function Mark(row)
  local mark = ns.CreateFrame("Frame", nil, row)
  mark:SetSize(14, 14)
  mark.Bars = {}
  for i = 1, 2 do
    local bar = mark:CreateTexture(nil, "ARTWORK")
    bar:SetColorTexture(1, 1, 1, 1)
    mark.Bars[i] = bar
  end
  function mark:SetKind(kind)
    local shape, color = MARKS[kind], KIND_COLOR[kind] or ns.GuildLog.Color(kind)
    self:SetShown(shape ~= nil and color ~= nil)
    if not shape or not color then return end
    for i, bar in ipairs(self.Bars) do
      local s = shape[i]
      bar:SetShown(s ~= nil)
      if s then
        bar:ClearAllPoints()
        bar:SetSize(s[1], s[2])
        bar:SetPoint("CENTER", self, "CENTER", s[3], s[4])
        if bar.SetRotation then bar:SetRotation(s[5]) end
        bar:SetVertexColor(color[1], color[2], color[3], 1)
      end
    end
  end
  return mark
end
UI.LogMark = Mark -- (the window after a login, UI/Away.lua)

-- The news rows ----------------------------------------------------------------------------------------------

local date = rawget(_G, "date") or os.date

local QUALITY_HEX = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80", "00ccff" }

local function QualityHex(q)
  local colors = rawget(_G, "ITEM_QUALITY_COLORS")
  local color = colors and colors[q]
  if type(color) == "table" and type(color.hex) == "string" then return color.hex:gsub("^|c", ""):sub(3, 8) end
  return QUALITY_HEX[q] or "ffffff"
end

local function QualityColor(q)
  local hex = QualityHex(q)
  return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

UI.QualityHex, UI.QualityColor = QualityHex, QualityColor

-- A member's name in class color, made up in pictures (Core/Anon.lua)
local function NameText(name)
  local m = ns.Roster.Find(name)
  local r, g, b = W.ClassColor(m and m.classFile)
  return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, ns.Anon.Name(name))
end

local function ItemText(e)
  local name = ns.GameNews.ItemName(e.i) or ("item:" .. e.i)
  return "|cff" .. QualityHex(e.q) .. "[" .. name .. "]|r"
end

local function Time(at)
  return date("%H:%M", at)
end

-- The day a time falls on in the player's own calendar
local function DayOf(at)
  return date("%Y%m%d", at)
end

local function DayText(at)
  local now = ns.Now()
  local day = DayOf(at)
  if day == DayOf(now) then return ns.L.NEWS_TODAY end
  if day == DayOf(now - 86400) then return ns.L.NEWS_YESTERDAY end
  return date(ns.DateFormat(), at)
end

-- The name of a loot place in the player's language: from its instance ID when the game knows it, else as
-- the witness's client wrote it
local zoneNames = {}
local function PlaceName(zi, z)
  if zi then
    if zoneNames[zi] == nil then
      local name = ns.Try(rawget(_G, "GetRealZoneText"), zi)
      zoneNames[zi] = (not ns.AnySecret(name) and type(name) == "string" and name ~= "") and name or false
    end
    if zoneNames[zi] then return zoneNames[zi] end
  end
  return z
end

local function BlockText(row)
  local L = ns.L
  local counts = {}
  if row.q4 > 0 then counts[#counts + 1] = L.NEWS_EPIC:format(row.q4) end
  if row.q5 > 0 then counts[#counts + 1] = "|cffff8000" .. L.NEWS_LEGENDARY:format(row.q5) .. "|r" end
  if row.mounts > 0 then counts[#counts + 1] = L.NEWS_MOUNTS:format(row.mounts) end
  return ("|cffffd100%s|r  %s  |cff808080%s-%s|r"):format(PlaceName(row.zi, row.z), table.concat(counts, ", "), Time(row.first), Time(row.last))
end

local function SeenText(names)
  local L = ns.L
  if #names == 0 then return "" end
  local first = ns.Anon.Name(names[1])
  local text = #names == 1 and L.NEWS_SEEN:format(first) or L.NEWS_SEEN_MORE:format(first, #names - 1)
  return "|cff808080" .. text .. "|r"
end

-- The text of a feed row (News.Feed)
local function RowText(row)
  local L = ns.L
  local e = row.e
  if row.row == "day" then return "|cffffd100" .. DayText(row.at) .. "|r" end
  if row.row == "block" then return BlockText(row) end
  if row.row == "seen" then return SeenText(row.w) end
  if row.row == "hint" then return "|cff808080" .. L.NEWS_HINT .. "|r" end
  if row.row == "since" then
    local ago = ns.Roster.LastOnlineText({ online = false, daysOffline = math.max(0, ns.Now() - row.at) / 86400 })
    return "|cff6fc3ff" .. L.AWAY_DIVIDER:format(ago) .. "|r"
  end
  if row.row == "log" then return row.line.text end
  if e.k == "loot" then
    local text = L.NEWS_LOOTED:format(NameText(e.p), ItemText(e))
    if row.row == "entry" and e.z then text = text .. "  |cff808080" .. PlaceName(row.zi, e.z) .. "|r" end
    return text
  end
  if e.k == "legacy" then
    return L.NEWS_LEGACY_DONE:format(NameText(e.p), "|cffffd100[" .. (ns.GameNews.ChallengeName(e.i) or e.i) .. "]|r")
  end
  return L.NEWS_LEVEL_REACHED:format(NameText(e.p), e.i)
end

local function WhenText(row)
  if row.row == "log" then return row.line.when end
  if row.e then return Time(row.e.at) end
  return ""
end

-- What hovering a row shows: the item or the challenge
local function LinkOf(row)
  local e = row and row.e
  if not e then return nil end
  if e.k == "loot" then return "item:" .. e.i end
  if e.k == "legacy" then
    local link = ns.Try(rawget(_G, "GetAchievementLink"), e.i)
    return type(link) == "string" and link or nil
  end
end

-- (the Overview's news box shows the same rows, UI/TabOverview.lua)
UI.NewsRowText, UI.NewsLink = RowText, LinkOf

-- A click on a row with an item (link: what LinkOf gave) is Blizzard's click on an item link: with the
-- player's keys for it, by default Shift puts the link into the open chat line and Ctrl tries the item on
function UI.NewsLinkClick(link, button)
  local id = button == "LeftButton" and type(link) == "string" and tonumber(link:match("^item:(%d+)"))
  local full = id and ns.GameNews.ItemLink(id)
  if full then ns.Try(rawget(_G, "HandleModifiedItemClick"), full) end
end

-- In-place editor for the MOTD or guild info box: Edit sets Blizzard's editor up, Save hands it the text
local function Editor(view, box, kind, label)
  local L = ns.L
  local editor = { kind = kind, label = label }

  editor.Edit = W.Button(box, L.EDIT, nil, 70, { small = true })
  editor.Edit:SetPoint("TOPRIGHT", -8, -6)
  UI.SecureAction(editor.Edit, function()
    return UI.Action.TextEdit(kind, function() editor:Begin() end)
  end, nil, function() ns.Print(ns.L.BLIZZARD_PART_MISSING) end)

  editor.Cancel = W.Button(box, L.CANCEL, function() editor:Finish() end, 70, { small = true })
  editor.Cancel:SetPoint("TOPRIGHT", -8, -6)
  editor.Save = W.Button(box, L.SAVE, nil, 70, { small = true })
  editor.Save:SetPoint("RIGHT", editor.Cancel, "LEFT", -4, 0)
  UI.SecureAction(editor.Save, function()
    return UI.Action.TextSave(kind, function()
      editor:Finish()
      C_Timer.After(1.5, function() view:Refresh() end)
    end)
  end)
  editor.Cancel:Hide()
  editor.Save:Hide()

  -- Blizzard's own edit box, filled by Blizzard with the current text; the player types into it
  function editor:Begin()
    local container = UI.Action.BorrowTextBox(box, 6, -26, -6, 6)
    if not container then return end
    -- Blizzard's edit box wears its template colour (no palette slot matches it): set ours live
    local editBox = container.ScrollFrame and container.ScrollFrame.EditBox
    if editBox and editBox.SetTextColor then
      local c = OlyMode().heading
      pcall(editBox.SetTextColor, editBox, c[1], c[2], c[3])
    end
    self.editing = true
    self.label:Hide()
    self.Edit:Hide()
    self.Save:Show()
    self.Cancel:Show()
  end

  function editor:Finish()
    if not self.editing then return end
    self.editing = false
    UI.Action.ReturnTextBox()
    self.Save:Hide()
    self.Cancel:Hide()
    self.label:Show()
    self.Edit:SetShown(self.allowed)
  end
  box:HookScript("OnHide", function() editor:Finish() end)

  function editor:Update(_, allowed)
    self.allowed = allowed
    if not self.editing then self.Edit:SetShown(allowed) end
  end

  return editor
end

-- Preferred play settings (guild language and region). Not protected on Forever (a direct call raised
-- no ADDON_ACTION_FORBIDDEN), unlike most guild settings. Changes have a cooldown of some days.

-- Blizzard's own label if the client has it, else Guildy's
function UI.PlayText(global, fallback)
  local text = rawget(_G, global)
  return type(text) == "string" and text or fallback
end

-- { {id, name} } for "locale" or "datacenter"
function UI.PlayOptions(kind)
  local services = rawget(_G, "C_AccountServices")
  local get = services and (kind == "locale" and services.GetPreferredLocales or services.GetPreferredDatacenterLocalities)
  local ids, names = ns.Try(get)
  local list = {}
  for i, id in ipairs(type(ids) == "table" and ids or {}) do
    list[#list + 1] = { id = id, name = (type(names) == "table" and names[i]) or tostring(id) }
  end
  return list
end

function UI.PlayName(kind, id)
  for _, option in ipairs(UI.PlayOptions(kind)) do
    if option.id == id then return option.name end
  end
  return (id and id ~= 0) and tostring(id) or "-"
end

local function Lockout(lastChange, days)
  if type(lastChange) ~= "number" or lastChange <= 0 or type(days) ~= "number" then return 0 end
  return math.max(0, lastChange + days * 86400 - (ns.Try(rawget(_G, "time")) or 0))
end

function UI.PlayLockoutText(seconds)
  local fmt = UI.PlayText("PREFERRED_PLAY_SETTINGS_LOCKED_REASON_FORMAT", ns.L.PLAY_LOCKED)
  local toTime = rawget(_G, "SecondsToTime")
  local ok, text = pcall(string.format, fmt, toTime and toTime(seconds) or (math.ceil(seconds / 86400) .. " d"))
  return ok and text or fmt
end

-- { loaded, locale = {id, available, lockout}, datacenter = {...} } or nil
function UI.PlaySettings()
  local gi = C_GuildInfo
  if not (gi and gi.GetPreferredPlaySettings) then return nil end
  local loaded, localeID, datacenterID, lastLocale, lastDatacenter, days = ns.Try(gi.GetPreferredPlaySettings)
  local canLocale, canDatacenter = ns.Try(gi.GetPreferredPlaySettingsFeatures)
  return {
    loaded = loaded and true or false,
    locale = { id = localeID, available = canLocale and true or false, lockout = Lockout(lastLocale, days) },
    datacenter = { id = datacenterID, available = canDatacenter and true or false, lockout = Lockout(lastDatacenter, days) },
  }
end

local function Build(panel)
  local L = ns.L
  ns.OlyTint.Watch(panel)
  local view = {}

  local page = W.Page(panel)
  panel = page.Body
  local left = ns.CreateFrame("Frame", nil, panel)
  left:SetPoint("TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMRIGHT", panel, "BOTTOM", -4, 0)

  -- MOTD
  local motd = W.Box(left)
  motd:SetPoint("TOPLEFT", 0, 0)
  motd:SetPoint("TOPRIGHT", 0, 0)
  motd:SetHeight(84)
  local motdTitle = W.Text(motd, "GameFontNormal", L.MOTD)
  view.MotdTitle = motdTitle
  motdTitle:SetPoint("TOPLEFT", 10, -8)
  view.Motd = W.Text(motd, "GameFontHighlight")
  view.Motd:SetPoint("TOPLEFT", 10, -28)
  view.Motd:SetPoint("RIGHT", -10, 0)
  view.MotdEditor = Editor(view, motd, "motd", view.Motd)

  -- guild info
  local info = W.Box(left)
  info:SetPoint("TOPLEFT", motd, "BOTTOMLEFT", 0, -8)
  info:SetPoint("RIGHT", 0, 0)
  info:SetPoint("BOTTOM", left, "BOTTOM", 0, 100)
  local infoTitle = W.Text(info, "GameFontNormal", L.GUILD_INFO)
  view.InfoTitle = infoTitle
  infoTitle:SetPoint("TOPLEFT", 10, -8)
  view.Info = W.Text(info, "GameFontHighlightSmall")
  view.Info:SetPoint("TOPLEFT", 10, -28)
  view.Info:SetPoint("BOTTOMRIGHT", -10, 8)
  view.Info:SetJustifyV("TOP")
  view.InfoEditor = Editor(view, info, "info", view.Info)

  -- settings
  local settings = W.Box(left)
  settings:SetPoint("TOPLEFT", info, "BOTTOMLEFT", 0, -8)
  settings:SetPoint("BOTTOMRIGHT", 0, 0)
  local settingsTitle = W.Text(settings, "GameFontNormal", L.GUILD_SETTINGS)
  view.SettingsTitle = settingsTitle
  settingsTitle:SetPoint("TOPLEFT", 10, -8)
  -- (the player's own settings are in Guildy's options, UI/Options.lua: the gear in the title bar)
  -- preferred play settings (language, region): the guild master changes them, everyone sees them
  view.PlayRows = {}
  for i, kind in ipairs({ "locale", "datacenter" }) do
    local row = ns.CreateFrame("Frame", nil, settings)
    row:SetHeight(24)
    row:SetPoint("TOPLEFT", 12, -28 - (i - 1) * 28)
    row:SetPoint("RIGHT", -10, 0)
    row.Label = W.Text(row, "GameFontNormalSmall", kind == "locale" and UI.PlayText("PREFERRED_LOCALE_LABEL", L.PLAY_LOCALE)
      or UI.PlayText("PREFERRED_GUILD_DATACENTER_LOCALITY_LABEL", L.PLAY_REGION))
    row.Label:SetPoint("LEFT", 0, 0)
    row.Label:SetWidth(150)
    row.Label:SetWordWrap(false)
    row.Menu = W.MenuButton(row, "", function()
      local items = {}
      for _, option in ipairs(UI.PlayOptions(kind)) do
        items[#items + 1] = { text = option.name, checked = view.staged[kind] == option.id, onClick = function()
          view.staged[kind] = option.id
          view:Refresh()
        end }
      end
      return items
    end, 140)
    row.Menu:SetPoint("LEFT", row.Label, "RIGHT", 4, 0)
    row.Value = W.Text(row, "GameFontHighlightSmall")
    row.Value:SetPoint("LEFT", row.Label, "RIGHT", 8, 0)
    row.Apply = W.Button(row, UI.PlayText("APPLY", L.APPLY), function()
      local id = view.staged[kind]
      local apply = C_GuildInfo and C_GuildInfo.SetPreferredPlaySettings
      if id and apply then
        if kind == "locale" then ns.Try(apply, id, 0) else ns.Try(apply, 0, id) end
        C_Timer.After(1, function() view:Refresh() end)
      end
    end, 80, { small = true })
    row.Apply:SetPoint("LEFT", row.Menu, "RIGHT", 4, 0)
    row.Apply:SetMotionScriptsWhileDisabled(true)
    row.Apply:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    row.Apply:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.kind = kind
    view.PlayRows[i] = row
  end
  view.staged = {}

  -- toolbar: the two ways on from here
  page:Left(W.Button(page.Bar, L.GUILD_CONTROL, function() UI.SelectTab("ranks") end, 150, { small = true }))
  page:Left(W.Button(page.Bar, L.OPEN_BLIZZARD, function() UI.ShowBlizzard() end, 150, { small = true }))

  -- the guild news (Core/News.lua): loot, legacy challenges, level 60 and the guild log in one list
  local log = W.Box(panel)
  log:SetPoint("TOPLEFT", panel, "TOP", 4, 0)
  log:SetPoint("BOTTOMRIGHT", 0, 0)
  view.Title = W.Text(log, "GameFontNormal", L.NEWS_TITLE)
  view.Title:SetPoint("TOPLEFT", 10, -8)
  view.LogCount = W.Text(log, "GameFontDisableSmall")
  view.LogCount:SetPoint("TOPRIGHT", -10, -10)
  view.LogCount:SetJustifyH("RIGHT")
  view.newsFilter = "all"
  local filterNames = { all = L.NEWS_ALL, loot = L.NEWS_LOOT, legacy = L.NEWS_LEGACY, level = L.NEWS_LEVEL,
    guild = L.NEWS_GUILD }
  view.filterNames = filterNames
  local filterOptions = {}
  for i, filter in ipairs(ns.News.FILTERS) do filterOptions[i] = { value = filter, text = filterNames[filter] } end
  view.LogFilter = W.Segmented(log, filterOptions, function(value) view:SetFilter(value) end)
  view.LogFilter:SetPoint("TOPLEFT", 8, -28)
  view.LogFilter:SetValue("all")
  -- under "Gilde" the guild log's own kinds, as the log had them (Core/GuildLog.lua)
  view.logKind = "all"
  local kindNames = { all = L.LOG_ALL, join = L.LOG_JOIN, left = L.LOG_LEFT, invite = L.LOG_INVITE, rank = L.LOG_RANK }
  view.kindNames = kindNames
  local kindOptions = {}
  for i, group in ipairs(ns.GuildLog.GROUPS) do kindOptions[i] = { value = group, text = kindNames[group] } end
  view.LogKinds = W.Segmented(log, kindOptions, function(value) view:SetLogKind(value) end)
  view.LogKinds:SetPoint("TOPLEFT", 8, -54)
  view.LogKinds:SetValue("all")
  view.LogKinds:Hide()
  view.LogEmpty = W.Text(log, "GameFontDisableSmall", L.NEWS_NONE)
  view.LogEmpty:SetPoint("TOPLEFT", 14, -62)
  view.LogEmpty:Hide()
  view.RowText = RowText
  view.Log = W.ScrollList(log, 18, function(row)
    row.Tint = row:CreateTexture(nil, "BACKGROUND")
    row.Tint:SetAllPoints()
    row.Tint:SetColorTexture(1, 1, 1, 1)
    row.Edge = row:CreateTexture(nil, "BORDER")
    row.Edge:SetPoint("TOPLEFT")
    row.Edge:SetPoint("BOTTOMLEFT")
    row.Edge:SetWidth(2)
    row.Edge:SetColorTexture(1, 1, 1, 1)
    row.Mark = Mark(row)
    row.Icon = W.Icon(row, 14)
    row.Text = W.Text(row, "GameFontHighlightSmall")
    row.Text:SetPoint("RIGHT", -52, 0)
    row.Text:SetWordWrap(false)
    row.When = W.Text(row, "GameFontDisableSmall")
    row.When:SetPoint("RIGHT", -4, 0)
    row.When:SetJustifyH("RIGHT")
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
      local link = LinkOf(self.item)
      if link then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        ns.Try(GameTooltip.SetHyperlink, GameTooltip, link)
        GameTooltip:Show()
      elseif self.Text:IsTruncated() then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.Text:GetText(), 1, 1, 1, 1, true)
        GameTooltip:Show()
      end
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnMouseUp", function(self, button) UI.NewsLinkClick(LinkOf(self.item), button) end)
  end, function(row, item)
    row.item = item
    local indent = item.row == "item" and 12 or 0
    local e = item.e
    local loot = e and e.k == "loot"
    row.Text:ClearAllPoints()
    row.Text:SetPoint("LEFT", (item.row == "day" or item.row == "block" or item.row == "seen" or item.row == "hint"
      or item.row == "since")
      and 6 + indent or 24 + indent, 0)
    row.Text:SetPoint("RIGHT", -52, 0)
    row.Text:SetText(RowText(item))
    row.When:SetText(WhenText(item))
    -- the mark: an item icon with a quality edge for loot, a drawn mark for everything else
    row.Icon:ClearAllPoints()
    row.Icon:SetPoint("LEFT", 6 + indent, 0)
    row.Icon.Border:ClearAllPoints()
    row.Icon.Border:SetPoint("CENTER", row.Icon)
    row.Icon:SetShown(loot)
    row.Icon.Border:SetShown(loot)
    if loot then
      row.Icon:SetTexture(ns.GameNews.ItemIcon(e.i) or "Interface\\Icons\\INV_Misc_QuestionMark")
      local r, g, b = QualityColor(e.q)
      row.Icon.Border:SetColorTexture(r, g, b, 1)
    end
    local kind = item.row == "log" and item.line.kind or (e and not loot and e.k) or nil
    row.Mark:ClearAllPoints()
    row.Mark:SetPoint("LEFT", 6 + indent, 0)
    row.Mark:SetKind(kind)
    -- guild log lines carry their color on the edge in the "Gilde" filter, as the log did
    local color = item.row == "log" and ns.GuildLog.Color(item.line.kind)
    local filtered = view.newsFilter == "guild"
    row.Edge:SetShown(color and filtered or false)
    row.Tint:SetShown((color and filtered) or item.row == "block" or false)
    if item.row == "block" then
      row.Tint:SetVertexColor(1, 1, 1, 0.04)
    elseif color then
      row.Edge:SetVertexColor(color[1], color[2], color[3], 0.85)
      row.Tint:SetVertexColor(color[1], color[2], color[3], 0.08)
    end
  end)
  view.Log:SetPoint("TOPLEFT", 8, -56)
  view.Log:SetPoint("BOTTOMRIGHT", -28, 8)

  function view:Refresh(event)
    Retint(self) -- the panel's ink follows the mode live, whatever it was built in
    -- news (a drop, an item's name) changes the list alone; the rest may be redrawn in combat for nothing
    if event == "NEWS" then return self:RefreshLog() end
    local can = ns.Roster.Can()
    -- never C_GuildInfo.GetMOTD: protected on Forever (Game/Roster.lua)
    local motdText = ns.Anon.Motd(ns.Roster.Motd())
    self.Motd:SetText(motdText ~= "" and motdText or ("|cff" .. ModeHex("soft") .. L.EMPTY .. "|r"))
    self.MotdEditor:Update(motdText, can.editMotd)
    local infoText = ns.Anon.Info(ns.Roster.InfoText())
    self.Info:SetText(infoText ~= "" and infoText or ("|cff" .. ModeHex("soft") .. L.EMPTY .. "|r"))
    self.InfoEditor:Update(infoText, can.editInfo)
    self:RefreshPlay()
    self.logLines = EventLines()
    self:RefreshLog()
  end

  function view:SetFilter(value)
    self.newsFilter = value
    self:RefreshLog()
  end

  function view:SetLogKind(value)
    self.logKind = value
    self:RefreshLog()
  end

  function view:RefreshLog()
    local book = ns.GameNews.Fresh() or {}
    local entries, lines = ns.News.Sorted(book), self.logLines or EventLines()
    local counts = ns.News.Counts(entries, lines)
    for _, filter in ipairs(ns.News.FILTERS) do
      local name = self.filterNames[filter]
      self.LogFilter:SetLabel(filter, filter == "all" and name or string.format(L.LOG_FILTER_COUNT, name, counts[filter]))
    end
    self.LogFilter:SetValue(self.newsFilter)
    local shared = ns.News.SharedBy(book)
    self.LogCount:SetText(shared > 0 and string.format(L.NEWS_SHARED_BY, shared) or "")
    -- the second row of filters, under "Gilde" only: the list moves down to make room for it
    local guildOnly = self.newsFilter == "guild"
    self.LogKinds:SetShown(guildOnly)
    if guildOnly then
      local kinds = ns.GuildLog.Counts(lines)
      for _, group in ipairs(ns.GuildLog.GROUPS) do
        local name = self.kindNames[group]
        self.LogKinds:SetLabel(group, group == "all" and name or string.format(L.LOG_FILTER_COUNT, name, kinds[group]))
      end
      self.LogKinds:SetValue(self.logKind)
      lines = ns.GuildLog.Filter(lines, self.logKind)
    end
    local top = guildOnly and -82 or -56
    self.Log:ClearAllPoints()
    self.Log:SetPoint("TOPLEFT", 8, top)
    self.Log:SetPoint("BOTTOMRIGHT", -28, 8)
    self.LogEmpty:ClearAllPoints()
    self.LogEmpty:SetPoint("TOPLEFT", 14, top - 6)
    -- a line where what is new since the last visit ends (Core/Away.lua)
    local since = ns.Chat.SeenMark()
    if not (type(since) == "number" and ns.Now() - since >= ns.Away.SHORTEST) then since = nil end
    local rows = ns.News.Feed(entries, lines, self.newsFilter, DayOf, since)
    -- without any news yet, one line says where it comes from (the guild log alone must not look broken)
    if #entries == 0 and self.newsFilter ~= "guild" and (#rows > 0 or self.newsFilter == "all") then
      table.insert(rows, 1, { row = "hint" })
    end
    self.feedRows = rows
    self.LogEmpty:SetShown(#rows == 0)
    self.Log:SetItems(rows)
  end

  function view:RefreshPlay()
    local play = UI.PlaySettings()
    local leader = ns.Roster.Can().leader
    for _, row in ipairs(self.PlayRows) do
      local current = play and play[row.kind]
      local shown = current ~= nil and current.available
      row:SetShown(shown)
      if shown then
        local staged = self.staged[row.kind] or current.id
        local name = UI.PlayName(row.kind, staged)
        row.Menu:SetShown(leader)
        row.Apply:SetShown(leader)
        row.Value:SetShown(not leader)
        row.Value:SetText(name)
        row.Menu:SetText(name)
        local lockout = current.lockout
        row.Apply:SetEnabled(play.loaded and lockout == 0 and staged ~= current.id)
        row.Apply.tip = lockout > 0 and UI.PlayLockoutText(lockout) or ns.L.PLAY_APPLY_TIP
      end
    end
  end

  function view:OnShow()
    Retint(self) -- the panel's ink follows the mode live, whatever it was built in
    ns.Roster.RequestEventLog()
    self.staged = {}
    ns.Ask("RequestPreferredPlaySettings", C_GuildInfo and C_GuildInfo.RequestPreferredPlaySettings)
  end

  Retint(view) -- correct ink from the first show, in whichever mode built it
  return view
end

UI.RegisterTab("info", 8, "TAB_INFO", Build)
