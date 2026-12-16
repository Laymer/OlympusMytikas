-- Members tab: search, filters (class, rank, online only, without note) and sortable columns;
-- level and profession only come as drill-downs from the overview.
-- Twinks hang under their main (or fold into it, Core/Family.lua).
-- A click on a member opens the character page (UI/CharacterPage.lua), a right click the member menu.
-- "Customize" turns the headings into handles, the same as the parts of a box on the other tabs
-- (UI/Board.lua): the x of a heading hides its column, the + at the end of the headings brings hidden
-- ones back. Here a heading is dragged too: sideways to move its column, at its right edge for the
-- width (Core/Columns.lua has the rules; settings.memberOrder, memberWidths and memberColumns hold
-- the player's choice).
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
-- Olympus Guild: the tab's own ink, resolved LIVE at every fill/refresh with palette values of
-- our own (the OlyStats pattern). The cells were frozen in the build-time mode and repainted
-- white/grey per row, so online rows vanished on the light card and built-once labels (search
-- hint, checks, column headings, the count) stayed near-black on the dark card. Colours of
-- their own - class names, the green online mark, version colours - stay untouched.
local function MemberInkRGB(slot)
  if W and W.OlyDark and W.OlyDark() then
    if slot == "muted" then return 0.620, 0.650, 0.690 end
    if slot == "soft" then return 0.580, 0.600, 0.640 end
    return 0.840, 0.850, 0.870
  end
  if slot == "muted" then return 0.450, 0.470, 0.500 end
  if slot == "soft" then return 0.500, 0.520, 0.550 end
  return 0.078, 0.082, 0.090
end
local function MemberInk(text, slot)
  if not text or type(text.SetTextColor) ~= "function" then return end
  pcall(text.SetTextColor, text, MemberInkRGB(slot))
end

local UI = ns.UI

local ROW = 18
local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local COLUMNS = {
  { key = "level", width = 34, desc = true, fixed = true },
  { key = "name", width = 175, fixed = true },
  { key = "class", width = 80 }, -- hidden until the player adds it
  { key = "rank", width = 100 },
  { key = "ilvl", width = 44, desc = true },
  { key = "score", width = 40, desc = true }, -- the activity score of the player (Core/Activity.lua)
  { key = "zone", width = 120 },
  { key = "lastOnline", width = 70 },
  { key = "joined", width = 80 }, -- member since (Core/Tenure.lua); hidden until the player adds it
  { key = "guildy", width = 46, desc = true },
  { key = "mytikas", width = 56, desc = true }, -- Olympus Mytikas: the version our install sweep saw
  { key = "note", width = 210 },
  { key = "noteDate", width = 72 }, -- Olympus Guild: the date the note starts with
  { key = "officerNote", width = 200 }, -- only for those who may read officer notes
  { key = "myNote", width = 200 }, -- the player's own notes (Core/MyNotes.lua); hidden until the player adds it
}
local UNSORTED = { note = true, officerNote = true, myNote = true, mytikas = true }
local X_FROM = 60 -- a heading at least this wide has room for its x while customizing
-- The columns the player can hide (settings.memberColumns[key] = false); level and name always stay.
-- The last column that shows reaches to the right edge, whatever its width.
UI.MEMBER_COLUMNS = { "class", "rank", "ilvl", "score", "zone", "lastOnline", "joined", "guildy", "mytikas", "note", "noteDate", "officerNote", "myNote" }
-- The columns that only show once the player adds them (settings.memberColumns[key] = true)
local OPTIONAL = { joined = true, class = true, myNote = true, mytikas = true }
-- Olympus Mytikas: the header text and hint of our column (added to Guildy's locale table)
ns.L.COL_MYTIKAS = ns.L.COL_MYTIKAS or "Mytikas"
ns.L.COL_MYTIKAS_HINT = ns.L.COL_MYTIKAS_HINT
  or "What version of our addon this member runs - what OUR client has seen of their OMVER replies, so it knows only what this character heard."
ns.L.COL_NOTEDATE = ns.L.COL_NOTEDATE or "Date Joined"
ns.L.COL_NOTEDATE_HINT = ns.L.COL_NOTEDATE_HINT
  or "The date at the start of the member's note (like 12/15 - ...), read from the Note column. Click the heading to sort by it."
local function ColumnOff(key)
  local chosen = ns.Settings().memberColumns
  if OPTIONAL[key] then return not (type(chosen) == "table" and chosen[key] == true) end
  return type(chosen) == "table" and chosen[key] == false
end
-- The player's choice of columns: their order, their widths, the hidden ones
local function SavedColumns()
  local settings = ns.Settings()
  return { order = settings.memberOrder, widths = settings.memberWidths, off = settings.memberColumns }
end
local DOT = "|TInterface\\AddOns\\OlympusMytikas\\Guild\\Textures\\Dot:8:8:0:0:32:32:0:32:0:32:%d:%d:%d|t "

local ONLINE_COLOR = { 0.3, 0.9, 0.3 }

-- Guildy version of an online member as colored text: green = same or newer than mine, orange = older
function UI.GuildyVersionText(m)
  local version = m.online and ns.Sync.UserVersion(m.name)
  if not version then return nil end
  if version == "" then return "|cffff9933" .. ns.L.GUILDY_OLD .. "|r" end
  local cmp = ns.Protocol.CompareVersions(version, ns.Version())
  return (cmp == -1 and "|cffff9933" or "|cff4ce64c") .. version .. "|r"
end

-- Olympus Mytikas: the version a member runs, from OUR addon's install sweep (its OMVER wire).
-- What OUR client has seen: nothing for members we have not heard from.
function UI.MytikasVersionText(m)
  local om = rawget(_G, "OlympusMytikas")
  local of = type(om) == "table" and om.MemberVersionOf or nil
  if not of then return nil end
  local ok, version = pcall(of, m.name)
  if not ok or type(version) ~= "string" or version == "" then return nil end
  -- older than ours? our versions read 2.y.z; compare part by part
  local mine, theirs = {}, {}
  for n in (ns.Version():gsub("^v", "")):gmatch("%d+") do mine[#mine + 1] = tonumber(n) end
  for n in version:gsub("^v", ""):gmatch("%d+") do theirs[#theirs + 1] = tonumber(n) end
  for i = 1, math.max(#mine, #theirs) do
    local a, b = mine[i] or 0, theirs[i] or 0
    if a ~= b then return (b < a and "|cffff9933" or "|cff4ce64c") .. version .. "|r" end
  end
  return "|cff4ce64c" .. version .. "|r"
end

-- Olympus Mytikas: our rank dragon before a member's name - the same coil head the rest of our
-- addon wears (chat, target frames, nameplates). Nothing when our dragons are off or the member
-- carries no dragon (our rank logic decides).
function UI.OlyDragon(m)
  local om = rawget(_G, "OlympusMytikas")
  local rd = type(om) == "table" and om.RankDragons or nil
  if type(rd) ~= "table" then return "" end
  local okOn, on = pcall(rd.Enabled)
  if not okOn or not on then return "" end
  local okTier, tier = pcall(rd.ChatTier, m.name)
  if not okTier or not tier then return "" end
  local okArt, art = pcall(rd.ChatArt, tier)
  if not okArt or not art then return "" end
  return art
end

-- Olympus Mytikas: the small marks of OUR addon after a member's name - the bounty pin for
-- someone on our Kill on Sight board, the page count of our Big Book of Dickheads. Only for
-- members on our board or book, and only what this client knows.
local olyMarksCache, olyMarksAt

local function OlyKey(name)
  if type(name) ~= "string" then return nil end
  return name:lower():gsub("%s+", "")
end

function UI.OlyMarks(m)
  local om = rawget(_G, "OlympusMytikas")
  if type(om) ~= "table" then return "" end
  local now = ns.Now()
  if not olyMarksCache or (now - (olyMarksAt or 0)) >= 0.5 then
    local kos, book = {}, {}
    local okList, list = pcall(om.KosList)
    if okList and type(list) == "table" then
      for _, e in ipairs(list) do
        local key = type(e) == "table" and OlyKey(e.name)
        if key then kos[key] = true end
      end
    end
    local bb = type(om.BigBook) == "table" and om.BigBook.Sorted or nil
    local okBook, records = pcall(bb)
    if okBook and type(records) == "table" then
      for _, r in ipairs(records) do
        local key = type(r) == "table" and OlyKey(r.name)
        if key then book[key] = (book[key] or 0) + 1 end
      end
    end
    olyMarksCache, olyMarksAt = { kos = kos, book = book }, now
  end
  local key = OlyKey(m.name)
  local out = ""
  if key and olyMarksCache.kos[key] then
    out = out .. " |TInterface\\AddOns\\OlympusMytikas\\Media\\bounty:12:12|t"
  end
  local n = key and olyMarksCache.book[key] or nil
  if n and n > 0 then out = out .. " |cff9ea6b0" .. n .. "|r" end
  return out
end

local function ClassLabel(classFile)
  local male = rawget(_G, "LOCALIZED_CLASS_NAMES_MALE")
  return male and male[classFile] or classFile
end

local function ClassIcon(classFile)
  local coords = rawget(_G, "CLASS_ICON_TCOORDS")
  local c = classFile and coords and coords[classFile]
  if not c then return "" end
  return ("|TInterface\\TargetingFrame\\UI-Classes-Circles:14:14:0:0:256:256:%d:%d:%d:%d|t "):format(
    c[1] * 256, c[2] * 256, c[3] * 256, c[4] * 256)
end

-- How the list tells online from offline (settings.memberStyle, Guildy's options):
--   "sections" = online above offline, each under its own header (default)
--   "grey"     = one list, offline names lose their class color
--   "dot"      = one list, a green or grey dot before the name
UI.MEMBER_STYLES = { "sections", "grey", "dot" }
function UI.MemberStyle()
  local style = ns.Settings().memberStyle
  for _, known in ipairs(UI.MEMBER_STYLES) do
    if style == known then return style end
  end
  return "sections"
end

-- A member's name cell in a style: text (class icon, name) and the cell's alpha. Shared with the
-- preview in Guildy's options.
-- Blizzard's rank marks for a member's name: the crown for the guild master, the hollow one for officers
-- (Roster.IsOfficerRank), nothing for the rest
local LEADER_MARK = "|TInterface\\GroupFrame\\UI-Group-LeaderIcon:0|t "
local OFFICER_MARK = "|TInterface\\GroupFrame\\UI-Group-AssistantIcon:0|t "

function UI.RankMark(rankIndex)
  if rankIndex == 0 then return LEADER_MARK end
  if type(rankIndex) == "number" and ns.Roster.IsOfficerRank(rankIndex) then return OFFICER_MARK end
  return ""
end

-- A member's name (text) with its rank mark: after it, as Blizzard's guild and community list has it, so
-- the names stand in line (CurseForge, theAnton81), or before it when the player switched that off
-- (settings.rankMarkRight = false, Guildy's options)
function UI.WithRankMark(text, rankIndex)
  local mark = UI.RankMark(rankIndex)
  if mark == "" then return text end
  if ns.Settings().rankMarkRight == false then return mark .. text end
  return text .. " " .. mark:sub(1, -2)
end

function UI.MemberNameText(name, classFile, online, style)
  local text
  if style == "grey" and not online then
    text = ClassIcon(classFile) .. "|cff8a8a8a" .. name .. "|r"
  else
    text = ClassIcon(classFile) .. W.ClassName(name, classFile)
  end
  if style == "dot" then
    text = (online and DOT:format(76, 230, 76) or DOT:format(110, 110, 110)) .. text
  end
  return text, online and 1 or (style == "grey" and 0.75 or 0.5)
end

-- item level of a member from the statistics (tenths, the best item ever seen per slot as the
-- Hall of Fame compares it), nil when unknown
local function ItemLevel(guild, m)
  local record = guild and guild.members[m.key]
  local values = record and type(record.stats) == "table" and record.stats.v
  return values and ns.Stats.GearLevel(values) or nil
end

-- Whether the member has an end boss kill in the raid with that key (Stats.DUNGEONS)
local function HasRaidKill(guild, m, raidKey)
  local record = guild and guild.members[m.key]
  local values = record and type(record.stats) == "table" and record.stats.v
  if type(values) ~= "table" then return false end
  for _, dungeon in ipairs(ns.Stats.DUNGEONS) do
    if dungeon.key == raidKey then
      for _, id in ipairs(dungeon.stats) do
        if (values[id] or 0) > 0 then return true end
      end
    end
  end
  return false
end

local function RaidTitle(raidKey)
  for _, dungeon in ipairs(ns.Stats.DUNGEONS) do
    if dungeon.key == raidKey then return UI.DungeonTitle(dungeon) end
  end
  return raidKey
end

local function Build(panel)
  local L = ns.L
  ns.OlyTint.Watch(panel)
  local view = { filter = {}, query = "", sort = "level", desc = true }

  -- The sort the player chose last (settings.memberSort = { key, desc }), kept across sessions; level,
  -- highest first, without one
  function view:LoadSort()
    local saved = ns.Settings().memberSort
    if type(saved) == "table" and ns.Search.CanSort(saved.key) and not UNSORTED[saved.key] then
      self.sort, self.desc = saved.key, saved.desc == true
    else
      self.sort, self.desc = "level", true
    end
  end

  -- toolbar ------------------------------------------------------------------------------------
  local page = W.Page(panel)
  local main, bar = page.Body, page.Bar

  local search = page:Left(W.EditBox(bar, W.SEARCH_W), 6) -- 6: the edit box art starts left of its frame
  search.Hint = W.Text(search, "GameFontDisableSmall", L.SEARCH_MEMBERS)
  search.Hint:SetPoint("LEFT", 2, 0)
  search:SetScript("OnTextChanged", function(self)
    view.query = self:GetText() or ""
    self.Hint:SetShown(view.query == "")
    view:Refresh()
  end)
  search:SetScript("OnEnterPressed", search.ClearFocus)

  -- left-click: only this value; right-click: hide it (several at once), everyone else stays.
  -- "All" clears both.
  local function All(key, notKey)
    return { text = L.ALL, checked = view.filter[key] == nil and not next(view.filter[notKey] or {}),
      onClick = function() view.filter[notKey] = nil; view:SetFilterValue(key, nil) end }
  end
  local function Value(key, notKey, value, text, color)
    local hidden = view.filter[notKey] and view.filter[notKey][value]
    return { text = text, color = color, checked = view.filter[key] == value, crossed = hidden and true or nil,
      onClick = function()
        if view.filter[notKey] then view.filter[notKey][value] = nil end
        view:SetFilterValue(key, value)
      end,
      onRightClick = function() view:ToggleHidden(key, notKey, value) end }
  end
  local HINT = { text = L.FILTER_HIDE_HINT, disabled = true }

  view.ClassButton = W.MenuButton(bar, L.FILTER_CLASS, function()
    local items = { All("classFile", "notClass") }
    for _, classFile in ipairs(CLASSES) do
      local r, g, b = W.ClassColor(classFile)
      items[#items + 1] = Value("classFile", "notClass", classFile, ClassLabel(classFile), { r, g, b })
    end
    items[#items + 1] = HINT
    return items
  end, 90, 150)
  page:Left(view.ClassButton, 8)

  -- the guild's ranks that have members, the guild master's first
  view.RankButton = W.MenuButton(bar, L.FILTER_RANK, function()
    local items = { All("rankIndex", "notRank") }
    for _, rank in ipairs(view.ranks or {}) do
      items[#items + 1] = Value("rankIndex", "notRank", rank.index, rank.name)
    end
    items[#items + 1] = HINT
    return items
  end, 90, 170)
  page:Left(view.RankButton)

  for _, button in ipairs({ view.ClassButton, view.RankButton }) do
    button:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:SetText(self.tip)
      GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end

  local function Check(label, anchor, onClick)
    local check = ns.Skin.Apply("Checkbox", ns.CreateFrame("CheckButton", nil, bar, "UICheckButtonTemplate"))
    check:SetSize(24, 24)
    check:SetPoint("LEFT", anchor, "RIGHT", 6, 0)
    check:SetScript("OnClick", onClick)
    check.Label = W.Text(bar, "GameFontHighlightSmall", label)
    check.Label:SetPoint("LEFT", check, "RIGHT", 0, 0)
    return check
  end
  -- online only and folded twinks are kept across sessions (settings.memberOnline, settings.memberFold:
  -- true when ticked, nil for what Guildy ships)
  local onlineCheck = Check(L.ONLINE_ONLY, view.RankButton, function(self)
    ns.Settings().memberOnline = self:GetChecked() or nil
    view:SetFilterValue("onlineOnly", self:GetChecked() or nil)
  end)
  view.OnlineCheck = onlineCheck
  -- members whose public note is empty: who still needs one
  view.NoNoteCheck = Check(L.NO_NOTE, onlineCheck.Label, function(self) view.noNote = self:GetChecked() or nil; view:Refresh() end)
  -- the same for the officer note, only for those who may read it
  view.NoOfficerNoteCheck = Check(L.NO_OFFICER_NOTE, view.NoNoteCheck.Label, function(self)
    view.noOfficerNote = self:GetChecked() or nil
    view:Refresh()
  end)
  view.FoldCheck = Check(L.FOLD_TWINKS, view.NoOfficerNoteCheck.Label, function(self)
    view.fold = self:GetChecked() or nil
    ns.Settings().memberFold = view.fold
    view:Refresh()
  end)

  -- What the player chose last: the sort, online only and folded twinks (also after "Reset all
  -- customizations" in the options)
  function view:LoadSaved()
    local settings = ns.Settings()
    self:LoadSort()
    self.filter.onlineOnly = settings.memberOnline == true or nil
    self.fold = settings.memberFold == true or nil
    onlineCheck:SetChecked(self.filter.onlineOnly == true)
    self.FoldCheck:SetChecked(self.fold == true)
  end
  view:LoadSaved()

  -- the columns are arranged at their headings (see below)
  view.Tools = W.EditTools(page, function() view:SetEditing(not view.editing) end, function()
    return { { text = L.OPTIONS_RESTORE, onClick = function() view:ResetColumns() end } }
  end, L.MEMBERS_EDIT_TIP)
  view.Edit = view.Tools.Edit
  -- Manage: pick members (click, Shift+click for a range) and promote, demote or remove them, one
  -- secure click each (UI.RunBatch). Only for those who may do one of the three.
  view.picked = {}
  view.ManageButton = W.Button(bar, L.MANAGE, function() view:SetManaging(not view.managing) end, 80, { small = true })
  W.Tooltip(view.ManageButton, L.MANAGE, L.MANAGE_TIP)
  view.ManageBar = ns.CreateFrame("Frame", nil, bar)
  view.ManageBar:SetPoint("LEFT", view.RankButton, "RIGHT", 10, 0)
  view.ManageBar:SetSize(10, 24)
  view.ManageBar:Hide()
  local pickAll = ns.Skin.Apply("Checkbox", ns.CreateFrame("CheckButton", nil, view.ManageBar, "UICheckButtonTemplate"))
  pickAll:SetSize(24, 24)
  pickAll:SetPoint("LEFT", 0, 0)
  pickAll:SetScript("OnClick", function(self) view:PickAll(self:GetChecked()) end)
  pickAll.Label = W.Text(view.ManageBar, "GameFontHighlightSmall", L.PICK_ALL)
  pickAll.Label:SetPoint("LEFT", pickAll, "RIGHT", 0, 0)
  view.PickAllCheck = pickAll
  view.PickedText = W.Text(view.ManageBar, "GameFontNormalSmall")
  view.PickedText:SetPoint("LEFT", pickAll.Label, "RIGHT", 12, 0)
  view.BatchButtons = {}
  local anchor = view.PickedText
  for _, kind in ipairs({ "promote", "demote", "remove" }) do
    local button = W.Button(view.ManageBar, L["BATCH_" .. kind:upper()], function() view:StartBatch(kind) end, 80, { small = true })
    button:SetPoint("LEFT", anchor, "RIGHT", anchor == view.PickedText and 12 or 4, 0)
    view.BatchButtons[kind] = button
    anchor = button
  end
  function view:ResetFilters()
    self.filter, self.noNote, self.noOfficerNote, self.query = {}, nil, nil, ""
    ns.Settings().memberOnline = nil
    search:SetText("")
    onlineCheck:SetChecked(false)
    self.NoNoteCheck:SetChecked(false)
    self.NoOfficerNoteCheck:SetChecked(false)
    self:Refresh()
  end
  view.Reset = W.Button(bar, L.RESET, function() view:ResetFilters() end, 70, { small = true })
  page:Right(view.ManageButton)
  page:Right(view.Reset)

  -- header -------------------------------------------------------------------------------------
  -- the list box fills the body like every view's boxes; the column header is its first row
  local listBox = W.Box(main)
  listBox:SetAllPoints()
  local header = ns.CreateFrame("Frame", nil, listBox)
  header:SetPoint("TOPLEFT", 0, -4)
  header:SetPoint("RIGHT", listBox, "RIGHT", 0, 0)
  header:SetHeight(20)
  local headerLine = header:CreateTexture(nil, "ARTWORK")
  headerLine:SetPoint("BOTTOMLEFT", 6, -1)
  headerLine:SetPoint("BOTTOMRIGHT", -6, -1)
  headerLine:SetHeight(1)
  headerLine:SetColorTexture(W.GOLD[1], W.GOLD[2], W.GOLD[3], 0.3)
  local x = 8
  view.Headers = {}
  for _, column in ipairs(COLUMNS) do
    local button = ns.CreateFrame("Button", nil, header)
    button:SetHeight(20)
    button:SetPoint("LEFT", x, 0)
    button:SetWidth(column.width)
    button.Text = W.Text(button, "GameFontNormalSmall", L["COL_" .. column.key:upper()])
    button.Text:SetPoint("LEFT", 0, 0)
    button.Text:SetPoint("RIGHT", 0, 0)
    button.Text:SetJustifyH("LEFT")
    button.Text:SetWordWrap(false)
    W.OlyHover(button)
    if not UNSORTED[column.key] then
      button:SetScript("OnClick", function()
        if view.sort == column.key then view.desc = not view.desc else view.sort, view.desc = column.key, column.desc or false end
        ns.Settings().memberSort = { key = view.sort, desc = view.desc }
        view:Refresh()
      end)
    end
    if column.key == "joined" then W.Tooltip(button, L.MEMBER_SINCE, L.JOINED_TIP) end
    if column.key == "noteDate" then W.Tooltip(button, L.COL_NOTEDATE, L.COL_NOTEDATE_HINT) end -- Olympus Guild: the note's date
    if column.key == "mytikas" then W.Tooltip(button, L.COL_MYTIKAS or "Mytikas", L.COL_MYTIKAS_HINT or "") end
    x = x + column.width + 6
    view.Headers[column.key] = button
  end

  -- The shown columns from the left in the player's order and widths, the last one up to the right
  -- edge. Hidden: those the player switched off, and the officer note for those who may not read it.
  local function PlaceCells(row)
    for _, column in ipairs(view.columns or {}) do
      local cell = row.Cells[column.key]
      cell:ClearAllPoints()
      if not column.hidden then
        cell:SetPoint("LEFT", column.x - 4, 0)
        if column.last then
          cell:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        else
          cell:SetWidth(column.width)
        end
      end
    end
  end

  -- customizing: a handle over every heading -----------------------------------------------------
  -- the field a dragged heading lands on
  view.Marker = ns.CreateFrame("Frame", nil, header)
  view.Marker:SetFrameLevel((header:GetFrameLevel() or 1) + 2)
  view.Marker.Fill = view.Marker:CreateTexture(nil, "BACKGROUND")
  view.Marker.Fill:SetAllPoints()
  view.Marker.Fill:SetColorTexture(W.GOLD[1], W.GOLD[2], W.GOLD[3], 0.22)
  for _, edge in ipairs({ { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
    local line = view.Marker:CreateTexture(nil, "BORDER")
    line:SetColorTexture(0.620, 0.650, 0.690, 0.9)
    line:SetPoint(edge[1])
    line:SetPoint(edge[2])
    line:SetWidth(2)
  end
  view.Marker:Hide()

  local handles = {}
  local function Handle(def)
    local button = view.Headers[def.key]
    if handles[def.key] then return handles[def.key] end
    local handle = W.Handle(button, not def.fixed and function() view:ToggleColumn(def.key) end or nil)
    handle:SetPoint("TOPLEFT", -3, 0)
    handle:SetPoint("BOTTOMRIGHT", 1, 0)
    handle:SetFrameLevel((button:GetFrameLevel() or 1) + 5)
    handle:SetScript("OnMouseDown", function(_, mouse)
      if mouse == "LeftButton" then view:StartDrag("move", def.key) end
    end)
    -- the right edge: drag it for the width
    handle.Grip = ns.CreateFrame("Button", nil, handle)
    handle.Grip:SetSize(8, 20)
    handle.Grip:SetPoint("RIGHT", 5, 0)
    handle.Grip.Line = handle.Grip:CreateTexture(nil, "ARTWORK")
    handle.Grip.Line:SetSize(2, 14)
    handle.Grip.Line:SetPoint("CENTER")
    handle.Grip.Line:SetColorTexture(0.620, 0.650, 0.690, 0.8)
    W.OlyHover(handle.Grip)
    handle.Grip:SetScript("OnMouseDown", function(_, mouse)
      if mouse == "LeftButton" then view:StartDrag("size", def.key) end
    end)
    W.Tooltip(handle.Grip, L.MEMBERS_WIDTH)
    handles[def.key] = handle
    return handle
  end
  -- the + at the end of the headings: the hidden columns
  view.AddColumn = W.Button(header, "+", function(self) W.OpenMenu(self, view:ColumnItems(), 180) end, 24, { small = true, pad = 10 })
  view.AddColumn:SetPoint("RIGHT", header, "RIGHT", 0, 0)
  W.Tooltip(view.AddColumn, L.BOARD_ADD)
  view.AddColumn:Hide()

  function view:LayoutColumns()
    -- (self.trial: the columns as they would be while a heading is dragged)
    local list = ns.Columns.Arrange(COLUMNS, self.trial or SavedColumns(), function(key)
      return (key == "officerNote" and not self.viewOfficer) or (OPTIONAL[key] and ColumnOff(key))
    end)
    local at, last, signature = 8, nil, self.editing and "edit," or ""
    self.hidden, self.columns, self.shown = {}, list, {}
    for _, column in ipairs(list) do
      -- the players of an activity bar are listed with their score, whatever the player chose
      if column.key == "score" and self.filter.scoreBucket then column.hidden = false end
      column.last = false
      self.hidden[column.key] = column.hidden
      if not column.hidden then
        column.x = at
        at = at + column.width + 6
        last = column
        self.shown[#self.shown + 1] = column
        signature = signature .. column.key .. ":" .. column.width .. ","
      end
    end
    if last then last.last = true end
    if signature == self.columnSignature then return end
    self.columnSignature = signature
    for _, column in ipairs(list) do
      local button = self.Headers[column.key]
      button:SetShown(not column.hidden)
      button:ClearAllPoints()
      if not column.hidden then
        button:SetPoint("LEFT", column.x, 0)
        if column.last then
          button:SetPoint("RIGHT", header, "RIGHT", -26, 0)
        else
          button:SetWidth(column.width)
        end
      end
      if self.editing then
        local handle = Handle(column.def)
        handle:Show()
        if handle.Remove then handle.Remove:SetShown(column.last or column.width >= X_FROM) end
        handle.Grip:SetShown(not column.last) -- (the last one reaches to the edge anyway)
      elseif handles[column.key] then
        handles[column.key]:Hide()
      end
    end
    for _, row in pairs(self.List.rows) do PlaceCells(row) end
    -- controller: left and right go along the headings as they stand now (the player sorts and resizes
    -- them; the last one reaches to the edge, its middle far off)
    if ns.Pad.Active() then
      local buttons = {}
      for _, column in ipairs(self.shown) do buttons[#buttons + 1] = self.Headers[column.key] end
      buttons[#buttons + 1] = self.AddColumn
      ns.Pad.Row(buttons)
    end
  end

  -- The columns that are hidden and could show
  function view:HiddenColumns()
    local keys = {}
    for _, key in ipairs(UI.MEMBER_COLUMNS) do
      if ColumnOff(key) and (key ~= "officerNote" or self.viewOfficer) then keys[#keys + 1] = key end
    end
    return keys
  end

  -- Moving a column and changing its width, as it happens: the heading follows the mouse, a gold field
  -- marks where it lands, and the list shows the columns as they will be.
  local drag
  local function Cursor()
    local scale = header:GetEffectiveScale() or 1
    return (GetCursorPosition()) / (scale > 0 and scale or 1)
  end

  -- kind: "move" or "size"
  function view:StartDrag(kind, key)
    if not self.editing or drag then return end
    local from
    local shown = {}
    for i, column in ipairs(self.shown) do
      shown[i] = { key = column.key, x = column.x, width = column.width }
      if column.key == key then from = shown[i] end
    end
    if not from then return end
    local saved = SavedColumns()
    local widths = {}
    for name, width in pairs(type(saved.widths) == "table" and saved.widths or {}) do widths[name] = width end
    drag = { kind = kind, key = key, at = Cursor(), from = from, shown = shown, widths = widths, off = saved.off,
      order = ns.Columns.Order(COLUMNS, saved.order) }
    header:SetScript("OnUpdate", function() view:Track() end)
  end

  function view:Track()
    if not drag then return end
    if not IsMouseButtonDown("LeftButton") then return self:Drop() end
    local dx = Cursor() - drag.at
    local button = self.Headers[drag.key]
    if drag.kind == "move" then
      local before = ns.Columns.Before(drag.shown, drag.key, drag.from.x + dx + drag.from.width / 2)
      self.trial = { order = ns.Columns.Move(drag.order, drag.key, before), widths = drag.widths, off = drag.off }
      self:LayoutColumns()
      for _, column in ipairs(self.shown) do
        if column.key == drag.key then
          self.Marker:ClearAllPoints()
          self.Marker:SetPoint("TOPLEFT", header, "TOPLEFT", column.x - 3, 0)
          self.Marker:SetSize(column.last and drag.from.width or column.width, 20)
        end
      end
      self.Marker:Show()
      -- the heading in hand
      button:ClearAllPoints()
      button:SetPoint("LEFT", drag.from.x + dx, 0)
      button:SetWidth(drag.from.width)
    else
      local widths = {}
      for name, width in pairs(drag.widths) do widths[name] = width end
      widths[drag.key] = drag.from.width + dx
      self.trial = { order = drag.order, widths = widths, off = drag.off }
      self:LayoutColumns()
    end
  end

  function view:Drop(cancel)
    header:SetScript("OnUpdate", nil)
    self.Marker:Hide()
    local trial = self.trial
    drag, self.trial = nil, nil
    if trial and not cancel then
      local settings = ns.Settings()
      settings.memberOrder = ns.Columns.Differs(COLUMNS, trial.order)
      -- only the widths that differ from Guildy's own
      local widths
      for _, def in ipairs(COLUMNS) do
        local width = ns.Columns.Width(def, trial.widths)
        if width ~= def.width then
          widths = widths or {}
          widths[def.key] = width
        end
      end
      settings.memberWidths = widths
    end
    self.columnSignature = nil -- (the heading in hand goes to its place)
    self:Refresh()
  end

  -- Shows a hidden column, hides a shown one (level and name always stay)
  function view:ToggleColumn(key)
    local known = false
    for _, name in ipairs(UI.MEMBER_COLUMNS) do known = known or name == key end
    if not known then return end
    local settings = ns.Settings()
    local off = type(settings.memberColumns) == "table" and settings.memberColumns or {}
    if OPTIONAL[key] then
      off[key] = off[key] ~= true and true or nil
    elseif off[key] == false then off[key] = nil else off[key] = false end
    settings.memberColumns = next(off) ~= nil and off or nil
    self:Refresh()
  end

  -- The columns as Guildy ships them: all of them, in its order and widths
  function view:ResetColumns()
    local settings = ns.Settings()
    settings.memberOrder, settings.memberWidths, settings.memberColumns = nil, nil, nil
    self:Refresh()
  end

  -- The menu of the +: the hidden columns, a click shows one again
  function view:ColumnItems()
    local items = { { text = L.MEMBERS_COLUMNS, isTitle = true } }
    for _, key in ipairs(self:HiddenColumns()) do
      items[#items + 1] = { text = L["COL_" .. key:upper()], onClick = function() view:ToggleColumn(key) end }
    end
    return items
  end

  -- the filters that make room for the line of help while customizing
  local function Checks()
    return { view.OnlineCheck, view.NoNoteCheck, view.NoOfficerNoteCheck, view.FoldCheck }
  end

  function view:SetEditing(on)
    self.editing = on and true or false
    if not self.editing and drag then self:Drop(true) end
    self.Tools:Set(self.editing)
    self.Reset:SetShown(not self.editing)
    self.Summary:ClearAllPoints()
    if self.editing then
      self.Summary:SetPoint("LEFT", self.RankButton, "RIGHT", 12, 0)
      self.Summary:SetPoint("RIGHT", bar, "RIGHT", -2, 0)
    else
      self.Summary:SetPoint("RIGHT", self.Reset, "LEFT", -10, 0)
    end
    self.Summary:SetJustifyH(self.editing and "LEFT" or "RIGHT")
    self.Summary:SetWordWrap(false)
    self:Refresh()
  end

  view.Handles = handles

  function view:OnHide()
    if self.editing then self:SetEditing(false) end
    if self.managing then
      self.managing, self.picked, self.pickFrom = false, {}, nil
      self.ManageButton:SetText(L.MANAGE)
    end
  end

  view.List = W.ScrollList(listBox, ROW, function(row)
    row:EnableMouse(true)
    row.Cells = {}
    for _, column in ipairs(COLUMNS) do
      local cell = W.Text(row, "GameFontHighlightSmall")
      cell:SetWordWrap(false)
      row.Cells[column.key] = cell
    end
    PlaceCells(row)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(0.620, 0.650, 0.690, 0.1)
    row.Highlight = highlight
    -- section header ("Online · 5"): label on the left, a hairline to the right edge
    row.Section = W.Text(row, "GameFontNormalSmall")
    row.Section:SetPoint("LEFT", 4, 0)
    row.SectionLine = row:CreateTexture(nil, "ARTWORK")
    row.SectionLine:SetHeight(1)
    row.SectionLine:SetPoint("LEFT", row.Section, "RIGHT", 8, 0)
    row.SectionLine:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.SectionLine:SetColorTexture(1, 1, 1, 0.12)
    -- the pick box of the "Manage" mode, over the level; only a picture: the row takes the click
    row.Pick = ns.Skin.Apply("Checkbox", ns.CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate"))
    row.Pick:SetSize(18, 18)
    row.Pick:SetPoint("LEFT", 6, 0)
    row.Pick:EnableMouse(false)
    row.Pick:Hide()
    row:SetScript("OnMouseUp", function(self, button)
      if not self.member then return end
      if view.managing and button ~= "RightButton" then
        view:TogglePick(self.member.key, IsShiftKeyDown())
      elseif button == "RightButton" then
        UI.MemberMenu(self.member, self)
      else
        UI.MemberClick(self.member)
      end
    end)
    row:SetScript("OnEnter", function(self) if self.member then UI.MemberTooltip(self, self.member) end end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- the score cell: the shared score panel (UI/ScorePanel.lua) instead of the row tooltip; a click
    -- there does what one on the row does
    local hit = ns.CreateFrame("Frame", nil, row)
    hit:SetAllPoints(row.Cells.score)
    hit:EnableMouse(true)
    hit:Hide()
    hit:SetScript("OnEnter", function()
      GameTooltip:Hide()
      if row.member then UI.ScorePanel.Show(hit, row.member.key, "right") end
    end)
    hit:SetScript("OnLeave", function() UI.ScorePanel.Hide() end)
    hit:SetScript("OnMouseUp", function(_, button) row:GetScript("OnMouseUp")(row, button) end)
    row.ScoreHit = hit
  end, function(row, item)
    local m = item.m
    row.member = m
    local c = row.Cells
    local isHeader = item.header ~= nil
    row.Section:SetShown(isHeader)
    row.SectionLine:SetShown(isHeader)
    row.Highlight:SetAlpha(isHeader and 0 or 1)
    for key, cell in pairs(c) do cell:SetShown(not isHeader and not view.hidden[key]) end
    row.Pick:SetShown(view.managing and not isHeader or false)
    if isHeader then
      row.Section:SetText(item.header)
      if item.online then row.Section:SetTextColor(unpack(ONLINE_COLOR)) else MemberInk(row.Section, "muted") end
      row.ScoreHit:Hide()
      return
    end
    local dim = not m.online
    row.Pick:SetChecked(view.picked[m.key] == true)
    c.level:SetText(view.managing and "" or m.level)
    -- twinks under their main are indented; a twink standing alone (its main offline, filtered out or
    -- the list flat) is marked all the same, so an online alt reads as one (CurseForge, 2026-12-14);
    -- a folded main shows how many hang on it. A main online on a twink (item.via) has its name lit; the
    -- rest of its row stays grey, it is the main's own (offline) data.
    local name, nameAlpha = UI.MemberNameText(m.name, m.classFile, m.online or item.via ~= nil, view.style)
    -- Olympus Guild: our rank dragon before the name, our bounty pin and Big Book count after it
    name = UI.OlyDragon(m) .. UI.WithRankMark(name, m.rankIndex) .. UI.OlyMarks(m)
    if item.child then
      name = "      " .. name .. "  |cff8f8268" .. L.TWINK .. "|r"
    elseif m.mainKey and m.mainKey ~= m.key then
      name = name .. "  |cff8f8268" .. L.TWINK .. "|r"
    end
    if item.more then name = name .. "  |cff8f8268+" .. item.more .. "|r" end
    c.name:SetText(name)
    c.zone:SetText(m.zone or "")
    c.rank:SetText(m.rank or "")
    c.class:SetText(m.classFile and ClassLabel(m.classFile) or "")
    c.ilvl:SetText(m.ilvl and (string.format("%.1f", m.ilvl / 10):gsub("%.", L.DECIMAL_MARK)) or "")
    -- the score belongs to the player: on the main (or a character without family), not on its twinks
    local score = m.score and not (m.mainKey and m.mainKey ~= m.key)
    c.score:SetText(score and tostring(m.score) or "")
    row.ScoreHit:SetShown(score and not view.hidden.score or false)
    c.lastOnline:SetText(ns.Roster.LastOnlineText(m))
    c.joined:SetText(ns.Roster.TenureText(m) or "")
    c.guildy:SetText(UI.GuildyVersionText(m) or "")
    c.mytikas:SetText(UI.MytikasVersionText(m) or "") -- Olympus Mytikas: our install sweep
    c.noteDate:SetText((ns.Search and ns.Search.NoteDateText and ns.Search.NoteDateText(m.note)) or "") -- Olympus Guild: the date the note starts with
    -- an empty note says so in orange, unless the options switched that off (settings.memberNoNote)
    local empty = ns.Settings().memberNoNote == false and "" or ("|cffff9a5a" .. L.NO_NOTE_CELL .. "|r")
    c.note:SetText((m.note and m.note ~= "") and m.note or empty)
    c.officerNote:SetText(not view.viewOfficer and ""
      or (m.officerNote and m.officerNote ~= "") and m.officerNote or empty)
    c.myNote:SetText(m.myNote or "")
    for key, cell in pairs(c) do
      if key ~= "name" and key ~= "note" and key ~= "officerNote" and key ~= "myNote" then
        MemberInk(cell, dim and "soft" or "heading") -- online ink, offline soft, in the current mode
      end
    end
    for _, cell in ipairs({ c.note, c.officerNote, c.myNote }) do
      MemberInk(cell, dim and "soft" or "heading") -- (the white here vanished on the light card)
    end
    if item.via then
      c.lastOnline:SetText(L.ONLINE_ON_ALT)
      c.lastOnline:SetTextColor(unpack(ONLINE_COLOR))
    elseif m.online then
      c.lastOnline:SetTextColor(unpack(ONLINE_COLOR))
    end
    c.name:SetAlpha(nameAlpha)
  end)
  view.listTop = -28
  view.List:SetPoint("TOPLEFT", 4, view.listTop)
  view.List:SetPoint("BOTTOMRIGHT", -26, 4)

  -- a filter from the overview (a bar, a column, a raid): named in a strip above the list, so a short
  -- list never looks like the whole guild; "Show all" lifts it and keeps the player's own filters
  view.DrillBar = ns.CreateFrame("Frame", nil, listBox)
  view.DrillBar:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 4, -3)
  view.DrillBar:SetPoint("RIGHT", listBox, "RIGHT", -6, 0)
  view.DrillBar:SetHeight(22)
  local drillBack = view.DrillBar:CreateTexture(nil, "BACKGROUND")
  drillBack:SetAllPoints()
  drillBack:SetColorTexture(W.GOLD[1], W.GOLD[2], W.GOLD[3], 0.14)
  view.DrillClear = W.Button(view.DrillBar, L.FILTER_SHOW_ALL, function() view:ClearDrill() end, 90, { small = true, fit = { L.FILTER_SHOW_ALL } })
  view.DrillClear:SetPoint("RIGHT", -2, 0)
  view.DrillText = W.Text(view.DrillBar, "GameFontNormalSmall")
  view.DrillText:SetPoint("LEFT", 8, 0)
  view.DrillText:SetPoint("RIGHT", view.DrillClear, "LEFT", -8, 0)
  view.DrillText:SetJustifyH("LEFT")
  view.DrillText:SetWordWrap(false)
  view.DrillBar:Hide()

  -- how many of the members the filters leave: in the toolbar, left of the reset button
  view.Summary = page:Right(W.Text(bar, "GameFontDisableSmall"), 10)
  view.Summary:SetJustifyH("RIGHT")

  -- behaviour ----------------------------------------------------------------------------------
  function view:SetFilterValue(key, value)
    self.filter[key] = value
    if key == "bracket" then self.filter.level = nil end -- the level menu replaces a single level from the overview
    self:Refresh()
  end

  -- hides a value or shows it again; hiding the one value the filter shows clears that filter
  function view:ToggleHidden(key, notKey, value)
    local hidden = self.filter[notKey] or {}
    hidden[value] = not hidden[value] or nil
    self.filter[notKey] = next(hidden) and hidden or nil
    if hidden[value] and self.filter[key] == value then self.filter[key] = nil end
    self:Refresh()
  end

  local WINDOWS = { [30] = "WINDOW_1M", [90] = "WINDOW_3M", [180] = "WINDOW_6M" }

  -- every filter in force in words, nil when there is none. own: the toolbar's (search, class, rank,
  -- the checkboxes) as Refresh names them; then those only the overview sets, which no menu shows
  function view:DrillWords(own)
    local f, parts = self.filter, {}
    for _, word in ipairs(own or {}) do parts[#parts + 1] = word end
    if f.raidKill then parts[#parts + 1] = RaidTitle(f.raidKill) end
    if f.ilvl then parts[#parts + 1] = L.ILVL .. " " .. f.ilvl end
    if f.scoreBucket then parts[#parts + 1] = L["SCORE_" .. f.scoreBucket] end
    if f.activity then parts[#parts + 1] = L.LABEL_VALUE:format(L.ACTIVITY, L["ACTIVITY_" .. f.activity]) end
    if f.skillLine then parts[#parts + 1] = ns.TradeSkill.Name(f.skillLine) end
    local level = (f.level and tostring(f.level)) or (f.bracket and ns.Census.BracketLabel(f.bracket))
    if level then parts[#parts + 1] = L.FILTER_LEVEL .. " " .. level end
    if f.activeDays then
      local window = WINDOWS[f.activeDays]
      parts[#parts + 1] = L.ACTIVE_IN .. " " .. (window and L[window] or L.SPAN_D:format(f.activeDays))
    end
    if #parts == 0 then return nil end
    return L.FILTER_ACTIVE:format(table.concat(parts, ns.L.SEP))
  end

  function view:RefreshDrill(own)
    local words = not self.editing and not self.managing and self:DrillWords(own)
    self.DrillText:SetText(words or "")
    self.DrillBar:SetShown(words and true or false)
    local top = words and -28 - 26 or -28
    if top ~= self.listTop then
      self.listTop = top
      self.List:SetPoint("TOPLEFT", 4, top)
    end
  end

  function view:ClearDrill() self:ResetFilters() end

  function view:SetFilter(filter)
    self.filter = filter or {}
    if self.filter.scoreBucket then self.sort, self.desc = "score", true end -- the most active first
    self.OnlineCheck:SetChecked(self.filter.onlineOnly and true or false)
    self:Refresh()
  end

  -- a set filter shows only its value (the full text is in the tooltip), so the toolbar fits
  local function Label(button, base, value)
    button:SetText(value or base)
    button.tip = value and L.LABEL_VALUE:format(base, value) or nil
  end

  -- "not Alt, Twink": the hidden values in the menu's order, nil when none
  local function Hidden(list, hidden, keyAndText)
    if not hidden or not next(hidden) then return nil end
    local names = {}
    for _, entry in ipairs(list or {}) do
      local key, text = keyAndText(entry)
      if hidden[key] then names[#names + 1] = text end
    end
    if #names == 0 then return nil end
    return L.FILTER_NOT:format(table.concat(names, ", "))
  end

  -- "Manage" ----------------------------------------------------------------------------------------
  function view:SetManaging(on)
    self.managing = on and true or false
    self.picked, self.pickFrom = {}, nil
    self.ManageButton:SetText(self.managing and L.MANAGE_DONE or L.MANAGE)
    self:Refresh()
  end

  -- click: this member in or out; Shift+click: everyone shown between the last click and this one in
  function view:TogglePick(key, range)
    local order = UI.memberOrder or {}
    local from, to
    if range and self.pickFrom then
      for i, k in ipairs(order) do
        if k == self.pickFrom then from = i end
        if k == key then to = i end
      end
    end
    if from and to then
      if from > to then from, to = to, from end
      for i = from, to do self.picked[order[i]] = true end
    else
      self.picked[key] = not self.picked[key] or nil
    end
    self.pickFrom = key
    self:Refresh()
  end

  function view:PickAll(on)
    self.picked = {}
    if on then
      for _, key in ipairs(UI.memberOrder or {}) do self.picked[key] = true end
    end
    self:Refresh()
  end

  -- the picks in the list's order, picks the filters hide now after them; only members still in the guild
  function view:PickedKeys()
    local keys, seen = {}, {}
    for _, key in ipairs(UI.memberOrder or {}) do
      if self.picked[key] and ns.Roster.Find(key) then keys[#keys + 1] = key; seen[key] = true end
    end
    local rest = {}
    for key in pairs(self.picked) do
      if not seen[key] and ns.Roster.Find(key) then rest[#rest + 1] = key end
    end
    table.sort(rest)
    for _, key in ipairs(rest) do keys[#keys + 1] = key end
    return keys
  end

  -- removing asks once with the names; rank changes start right away (each step is its own click anyway)
  function view:StartBatch(kind)
    local keys = self:PickedKeys()
    if #keys == 0 then return end
    local function Run()
      UI.RunBatch(kind, keys, function()
        if view.managing then view:SetManaging(false) elseif panel:IsVisible() then view:Refresh() end
      end)
    end
    if kind ~= "remove" then return Run() end
    local names = {}
    for i = 1, math.min(#keys, 10) do
      local m = ns.Roster.Find(keys[i])
      names[#names + 1] = W.ClassName(m.name, m.classFile)
    end
    local list = table.concat(names, ", ")
    if #keys > 10 then list = list .. " " .. L.BATCH_MORE:format(#keys - 10) end
    UI.Confirm(L.BATCH_REMOVE_CONFIRM:format(#keys, list), { run = Run }, L.REMOVE_BUTTON, true)
  end

  function view:RefreshManage(can)
    local allowed = can.promote or can.demote or can.remove
    if not allowed and self.managing then
      self.managing, self.picked = false, {}
      self.ManageButton:SetText(L.MANAGE)
    end
    self.ManageButton:SetShown(allowed and not self.editing or false)
    self.ManageBar:SetShown(self.managing and not self.editing or false)
    if not self.managing then return end
    local count = #self:PickedKeys()
    self.PickedText:SetText(L.PICKED_N:format(count))
    local shown = UI.memberOrder or {}
    local all = #shown > 0
    for _, key in ipairs(shown) do all = all and self.picked[key] == true end
    self.PickAllCheck:SetChecked(all)
    for kind, button in pairs(self.BatchButtons) do button:SetEnabled(count > 0 and can[kind] and true or false) end
  end

  function view:Refresh()
    MemberInk(search.Hint, "soft") -- the built-once labels follow the mode live
    MemberInk(self.OnlineCheck.Label, "heading")
    MemberInk(self.NoNoteCheck.Label, "heading")
    MemberInk(self.NoOfficerNoteCheck.Label, "heading")
    MemberInk(self.FoldCheck.Label, "heading")
    MemberInk(self.PickAllCheck.Label, "heading")
    MemberInk(self.PickedText, "muted")
    MemberInk(self.DrillText, "muted")
    MemberInk(self.Summary, "soft")
    for _, button in pairs(self.Headers) do MemberInk(button.Text, "muted") end
    -- officer note column and filter only for those who may read officer notes
    self.viewOfficer = ns.Roster.Can().viewOfficer and true or false
    self:LayoutColumns()
    -- twinks under their main, or every character on its own (settings.memberTwinks, the options)
    self.flat = ns.Settings().memberTwinks == false
    -- (while customizing their place has the line of help, while managing the picking)
    local filters = not self.editing and not self.managing
    for _, check in ipairs(Checks()) do
      check:SetShown(filters)
      check.Label:SetShown(filters)
    end
    self.AddColumn:SetShown(self.editing == true and #self:HiddenColumns() > 0)
    if self.flat or not filters then
      self.FoldCheck:Hide()
      self.FoldCheck.Label:Hide()
    end
    if not self.viewOfficer or not filters then
      self.NoOfficerNoteCheck:Hide()
      self.NoOfficerNoteCheck.Label:Hide()
    end
    if not self.viewOfficer then self.noOfficerNote = nil; self.NoOfficerNoteCheck:SetChecked(false) end
    self.FoldCheck:ClearAllPoints()
    self.FoldCheck:SetPoint("LEFT", self.viewOfficer and self.NoOfficerNoteCheck.Label or self.NoNoteCheck.Label, "RIGHT", 6, 0)
    local members = ns.Roster.Members()
    local guild, db = ns.GuildData(), ns.DB()
    local mains = ns.Family.Mains(members, guild and guild.families, db and db.ownChars, ns.Family.Manual(db))
    local rankNames, noNote, noOfficerNote, byKey = {}, 0, 0, {}
    for _, m in ipairs(members) do
      byKey[m.key] = m
      m.guildy = m.online and ns.Sync.UserVersion(m.name) or nil
      m.ilvl = ItemLevel(guild, m)
      m.mainKey = mains[m.key]
      m.score = ns.GameActivity.ScoreOf(m.key)
      m.scoreBucket = ns.Activity.Bucket(m.score)
      m.myNote = ns.MyNotes.Get(db, m.key)
      m.raidKill = self.filter.raidKill and HasRaidKill(guild, m, self.filter.raidKill) or nil
      if type(m.rankIndex) == "number" and not rankNames[m.rankIndex] then rankNames[m.rankIndex] = m.rank or "" end
      if not m.note or m.note == "" then noNote = noNote + 1 end
      if not m.officerNote or m.officerNote == "" then noOfficerNote = noOfficerNote + 1 end
    end
    self.ranks = {}
    for index, name in pairs(rankNames) do self.ranks[#self.ranks + 1] = { index = index, name = name } end
    table.sort(self.ranks, function(a, b) return a.index < b.index end)
    -- a rank nobody holds any more is no filter
    if self.filter.rankIndex and not rankNames[self.filter.rankIndex] then self.filter.rankIndex = nil end
    if self.filter.notRank then
      for index in pairs(self.filter.notRank) do
        if not rankNames[index] then self.filter.notRank[index] = nil end
      end
      if not next(self.filter.notRank) then self.filter.notRank = nil end
    end

    -- the player is online even when only a twink is: an offline main with an online twink counts as
    -- online, its row says on which twink (Ran Fred stayed under Offline while on Forever Andy, 2026-12-14)
    local onlineVia = {}
    for _, m in ipairs(members) do
      local mainOf = m.online and m.mainKey and m.mainKey ~= m.key and byKey[m.mainKey]
      if mainOf and not mainOf.online and not onlineVia[mainOf.key] then onlineVia[mainOf.key] = m end
    end
    local filter = { onlineVia = onlineVia }
    for k, v in pairs(self.filter) do filter[k] = v end
    local list = ns.Search.Members(members, filter, self.query, ns.TradeSkill.ProfsOf)
    local kept = {}
    for _, m in ipairs(list) do
      if (not self.noNote or not m.note or m.note == "")
        and (not self.noOfficerNote or not m.officerNote or m.officerNote == "") then
        kept[#kept + 1] = m
      end
    end
    ns.Search.SortMembers(kept, self.sort, self.desc)

    -- twinks right under their main (when the main is shown), or folded into it; flat while
    -- looking for members without a note
    -- Two sections, online above offline, each under its own header and sorted on its own. A twink
    -- only hangs under its main while both are in the same section; otherwise it stands alone.
    local items = {}
    local function Section(part, label, online)
      if #part == 0 then return end
      if label then
        -- the online header counts characters online, not the mains that stand there for a twink
        local count = #part
        if online then
          count = 0
          for _, m in ipairs(part) do if m.online then count = count + 1 end end
        end
        items[#items + 1] = { header = label:format(count), online = online }
      end
      if self.noNote or self.noOfficerNote or self.flat then
        for _, m in ipairs(part) do items[#items + 1] = { m = m, via = onlineVia[m.key] } end
        return
      end
      local shown, twinksOf = {}, {}
      for _, m in ipairs(part) do shown[m.key] = true end
      for _, m in ipairs(part) do
        if m.mainKey and m.mainKey ~= m.key and shown[m.mainKey] then
          twinksOf[m.mainKey] = twinksOf[m.mainKey] or {}
          table.insert(twinksOf[m.mainKey], m)
        end
      end
      for _, m in ipairs(part) do
        local isTwinkUnderMain = m.mainKey and m.mainKey ~= m.key and shown[m.mainKey]
        if not isTwinkUnderMain then
          local twinks = twinksOf[m.key]
          items[#items + 1] = { m = m, more = self.fold and twinks and #twinks or nil, via = onlineVia[m.key] }
          if twinks and not self.fold then
            for _, twink in ipairs(twinks) do items[#items + 1] = { m = twink, child = true } end
          end
        end
      end
    end
    local online, offline = {}, {}
    for _, m in ipairs(kept) do
      if m.online or onlineVia[m.key] then online[#online + 1] = m else offline[#offline + 1] = m end
    end
    self.style = UI.MemberStyle()
    if self.style == "sections" then
      Section(online, L.SECTION_ONLINE, true)
      Section(offline, L.OFFLINE_N, false)
    else
      Section(kept) -- one list in the chosen sort order
    end
    self.List:SetItems(items)
    -- the character page browses in this order (UI/CharacterPage.lua)
    local order = {}
    for _, item in ipairs(items) do
      if item.m then order[#order + 1] = item.m.key end
    end
    UI.memberOrder = order
    -- the toolbar's filters in words for the strip above the list, in the toolbar's order
    local own = {}
    local query = (self.query or ""):match("^%s*(.-)%s*$")
    if query ~= "" then own[#own + 1] = "\"" .. query .. "\"" end
    own[#own + 1] = (self.filter.classFile and ClassLabel(self.filter.classFile))
      or Hidden(CLASSES, self.filter.notClass, function(classFile) return classFile, ClassLabel(classFile) end)
    own[#own + 1] = (self.filter.rankIndex and rankNames[self.filter.rankIndex])
      or Hidden(self.ranks, self.filter.notRank, function(rank) return rank.index, rank.name end)
    own[#own + 1] = self.filter.onlineOnly and L.ONLINE_ONLY or nil
    own[#own + 1] = self.noNote and L.NO_NOTE or nil
    own[#own + 1] = (self.noOfficerNote and self.viewOfficer) and L.NO_OFFICER_NOTE or nil
    self:RefreshDrill(own)
    local summary = L.SHOWN_COUNT:format(#kept, #members)
    self.Summary:SetText(self.editing and L.MEMBERS_HINT or summary)
    self.Summary:SetShown(not self.managing)
    self:RefreshManage(ns.Roster.Can())
    -- at a narrow window a long language fills the row with the filters: then only the numbers
    local last = (self.FoldCheck.Label:IsShown() and self.FoldCheck.Label)
      or (self.viewOfficer and self.NoOfficerNoteCheck.Label) or self.NoNoteCheck.Label
    local right, lastRight = self.Summary:GetRight(), last:GetRight()
    if not self.editing and right and lastRight and right - (self.Summary:GetStringWidth() or 0) < lastRight + 8 then
      self.Summary:SetText(#kept .. " / " .. #members)
    end
    self.NoNoteCheck.Label:SetText(L.NO_NOTE .. " |cffffd100" .. noNote .. "|r")
    self.NoOfficerNoteCheck.Label:SetText(L.NO_OFFICER_NOTE .. " |cffffd100" .. noOfficerNote .. "|r")
    Label(self.RankButton, L.FILTER_RANK, (self.filter.rankIndex and rankNames[self.filter.rankIndex])
      or Hidden(self.ranks, self.filter.notRank, function(rank) return rank.index, rank.name end))
    Label(self.ClassButton, L.FILTER_CLASS, (self.filter.classFile and ClassLabel(self.filter.classFile))
      or Hidden(CLASSES, self.filter.notClass, function(classFile) return classFile, ClassLabel(classFile) end))
    for key, button in pairs(self.Headers) do
      local text = L["COL_" .. key:upper()]
      if key == self.sort and not self.editing then text = text .. (self.desc and " v" or " ^") end
      button.Text:SetText(text)
    end
  end

  return view
end

-- "today", "3 d ago" for a timestamp
function UI.Age(ts)
  if type(ts) ~= "number" then return "?" end
  local days = math.floor((ns.Now() - ts) / 86400)
  if days <= 0 then return ns.L.TODAY end
  return ns.L.DAYS_AGO:format(days)
end

UI.RegisterTab("members", 2, "TAB_MEMBERS", Build)
