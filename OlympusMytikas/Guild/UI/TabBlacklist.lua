-- Dickheads tab: OUR Big Book of Dickheads (the addon's own BigBook.lua, reached through the
-- OlympusMytikas table like the dragons/marks integrations) read inside the guild window. One book,
-- one place: the tab renders the guild-synced pages (strike level, reason, margin notes) and every
-- action goes through the book's own API, which shares them over its BOG1 wire - the guild's old
-- per-guild blacklist store is no longer read for what shows here (its other hooks keep working).
-- Reads and filters like the Members tab; "New report" opens the inline row above the list; a click
-- on a row opens the detail card with the full reason, the margin notes and the book's level, note
-- and strike actions. Rows on our Kill on Sight board keep the bounty pin of the marks integration.
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI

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

-- Olympus Guild: our ink resolves LIVE from the current mode, as literal triples (the OlyStats
-- pattern). W.Text and W.Heading freeze the mode's colours at build and read the shared palette
-- slots (W.PARCHMENT/W.GOLD, W.OLY), which theme passes corrupted in place - so this tab, built
-- without any repaint of its own, showed the other mode's near-black ink on the dark rows
-- (Reason, the column heads, the hints) and froze the detail card's paper and name at build.
-- The mode is read live (W.OlyDark, from OlympusMytikasDB.darkMode) and the triples are our own
-- literals, so no slot's state can reach them. Colours of their own - class colours on names,
-- the book's strike colours - are never repainted from here.
local BL_INKS = {
  dark = {
    heading = { 0.840, 0.850, 0.870 }, muted = { 0.620, 0.650, 0.690 },
    soft = { 0.580, 0.600, 0.640 }, accent = { 0.620, 0.650, 0.690 },
    ground = { 0.100, 0.105, 0.120 }, hair = { 0.420, 0.440, 0.480 },
  },
  light = {
    heading = { 0.078, 0.082, 0.090 }, muted = { 0.450, 0.470, 0.500 },
    soft = { 0.500, 0.520, 0.550 }, accent = { 0.835, 0.845, 0.855 },
    ground = { 0.949, 0.953, 0.961 }, hair = { 0.835, 0.845, 0.855 },
  },
}
local function BlMode()
  if W and W.OlyDark and W.OlyDark() then return BL_INKS.dark end
  return BL_INKS.light
end

local function BlInk(text, c)
  local kind = type(text) -- (FontStrings are userdata in game; anything else is not ours to paint)
  if (kind == "table" or kind == "userdata") and c and text.SetTextColor then
    text:SetTextColor(c[1], c[2], c[3])
  end
end

local ROW = 18

local function ClassIcon(classFile)
  local coords = rawget(_G, "CLASS_ICON_TCOORDS")
  local c = classFile and coords and coords[classFile]
  if not c then return "" end
  return ("|TInterface\\TargetingFrame\\UI-Classes-Circles:14:14:0:0:256:256:%d:%d:%d:%d|t "):format(
    c[1] * 256, c[2] * 256, c[3] * 256, c[4] * 256)
end

-- Our book (om.BigBook) and its sorted pages, worst first. The book drops its sorted list
-- whenever its records change, so a new table identity means new content.
local function Book()
  local om = rawget(_G, "OlympusMytikas")
  local sorted = om and type(om.BigBook) == "table" and om.BigBook.Sorted or nil
  if not sorted then return nil, nil end
  local ok, records = pcall(sorted)
  if not ok or type(records) ~= "table" then return nil, nil end
  return om.BigBook, records
end

local function FindPage(name)
  local om = rawget(_G, "OlympusMytikas")
  local find = om and type(om.BigBook) == "table" and om.BigBook.Find or nil
  if not find then return nil end
  local ok, rec = pcall(find, name)
  return ok and type(rec) == "table" and rec or nil
end

-- The look of a strike level: our book's own colour and name for it
local function LevelLook(level)
  local om = rawget(_G, "OlympusMytikas")
  local levels = om and type(om.BigBook) == "table" and om.BigBook.Levels or nil
  local def = type(levels) == "table" and levels[level] or nil
  if def and type(def.rgb) == "table" then return def.rgb, def.name end
  return { 0.620, 0.650, 0.690 }, tostring(level)
end

-- The bounty pin of the marks integration: a name on our Kill on Sight board is marked here too
local KOS_PIN = "|TInterface\\AddOns\\OlympusMytikas\\Media\\bounty:12:12|t "
local kosCache, kosAt

local function OlyKey(name)
  return type(name) == "string" and name:lower():gsub("%s+", "") or nil
end

local function OnOurKosBoard(name)
  local om = rawget(_G, "OlympusMytikas")
  local key = OlyKey(name)
  if not (om and key and type(om.KosList) == "function") then return false end
  local now = ns.Now()
  if not kosCache or (now - (kosAt or 0)) >= 1 then
    local set = {}
    local okList, list = pcall(om.KosList)
    if okList and type(list) == "table" then
      for _, e in ipairs(list) do
        local k = type(e) == "table" and OlyKey(e.name)
        if k then set[k] = true end
      end
    end
    kosCache, kosAt = set, now
  end
  return kosCache[key] and true or false
end

-- Columns: name from the left (the reason takes what is left), the rest from the right
local LEFT = { { key = "name", x = 8, width = 200 } }
local RIGHT = { { key = "level", width = 130 }, { key = "when", width = 80 }, { key = "by", width = 120 } }
local REASON_X = 212

local function Place(parent, cells)
  for _, column in ipairs(LEFT) do
    cells[column.key]:SetPoint("LEFT", column.x, 0)
    cells[column.key]:SetWidth(column.width)
  end
  local right = -4
  for _, column in ipairs(RIGHT) do
    cells[column.key]:SetPoint("RIGHT", parent, "RIGHT", right, 0)
    cells[column.key]:SetWidth(column.width)
    right = right - column.width - 6
  end
  cells.reason:SetPoint("LEFT", REASON_X, 0)
  cells.reason:SetPoint("RIGHT", cells.level, "LEFT", -8, 0)
end

local function Build(panel)
  local L = ns.L
  ns.OlyTint.Watch(panel)
  local view = { query = "" }
  local PaintInks -- (assigned below, once every text it paints exists; ShowDetail/Refresh call it)

  -- toolbar ----------------------------------------------------------------------------------------
  local page = W.Page(panel)
  local main, bar = page.Body, page.Bar

  -- header: the book's name, our bold heading face
  local title = W.Heading(bar, "The Big Book of Dickheads", 12)
  if title.Divider then title.Divider:Hide() end
  page:Left(title)
  view.Title = title

  local search = page:Left(W.EditBox(bar, W.SEARCH_W), 10)
  search.Hint = W.Text(search, "GameFontDisableSmall", L.BL_SEARCH)
  search.Hint:SetPoint("LEFT", 2, 0)
  search:SetScript("OnTextChanged", function(self)
    view.query = (self:GetText() or ""):lower()
    self.Hint:SetShown(view.query == "")
    view:Refresh()
  end)
  view.Search = search

  view.AddButton = page:Right(W.Button(bar, "New report", function()
    local name = ns.Names.Trim(search:GetText() or "")
    if name ~= "" then
      search:SetText("")
      view.query = ""
      search.Hint:Show()
    end
    view:OpenAdd(name ~= "" and name or nil, nil)
  end, 100, { small = true }))
  view.SyncButton = page:Right(W.Button(bar, "Sync book", function()
    local om = rawget(_G, "OlympusMytikas")
    if om and type(om.BigBook) == "table" and om.BigBook.Command then pcall(om.BigBook.Command, "sync") end
  end, 90, { small = true }), 6)
  view.Summary = page:Right(W.Text(bar, "GameFontDisableSmall"), 10)
  view.Summary:SetJustifyH("RIGHT")

  -- list box with its header ---------------------------------------------------------------------
  local listBox = W.Box(main)
  listBox:SetAllPoints()
  local header = ns.CreateFrame("Frame", nil, listBox)
  header:SetPoint("TOPLEFT", 4, -4)
  header:SetPoint("RIGHT", listBox, "RIGHT", -26, 0)
  header:SetHeight(20)
  local headerLine = header:CreateTexture(nil, "ARTWORK")
  headerLine:SetPoint("BOTTOMLEFT", 2, -1)
  headerLine:SetPoint("BOTTOMRIGHT", -2, -1)
  headerLine:SetHeight(1)
  local headerInk = BlMode().accent
  headerLine:SetColorTexture(headerInk[1], headerInk[2], headerInk[3], 0.3) -- (PaintInks repaints it live)
  view.HeaderLine = headerLine
  local heads = {}
  for key, label in pairs({ name = L.BL_COL_NAME, reason = L.BL_COL_REASON, level = "Level",
    by = L.BL_COL_BY, when = L.BL_COL_WHEN }) do
    heads[key] = W.Text(header, "GameFontNormalSmall", label)
    heads[key]:SetWordWrap(false)
    heads[key]:SetJustifyH("LEFT")
  end
  Place(header, heads)
  view.Heads = heads

  -- the add row: name, strike level, reason, Add, Cancel --------------------------------------------
  local add = ns.CreateFrame("Frame", nil, listBox)
  add:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
  add:SetPoint("RIGHT", header, "RIGHT", 0, 0)
  add:SetHeight(26)
  local addBack = add:CreateTexture(nil, "BACKGROUND")
  addBack:SetAllPoints()
  addBack:SetColorTexture(0.620, 0.650, 0.690, 0.1)
  add:Hide()
  view.AddRow = add
  view.AddName = W.EditBox(add, 160)
  view.AddName:SetPoint("LEFT", 12, 0)
  view.AddName.Hint = W.Text(view.AddName, "GameFontDisableSmall", L.BL_NAME_HINT)
  view.AddName.Hint:SetPoint("LEFT", 2, 0)
  view.AddLevelButton = W.MenuButton(add, "Level", function()
    local items = {}
    for i = 1, 5 do
      local rgb, lname = LevelLook(i)
      items[#items + 1] = { text = i .. " - " .. lname, color = { rgb[1], rgb[2], rgb[3] },
        checked = view.addLevel == i, onClick = function() view:SetAddLevel(i) end }
    end
    return items
  end, 92, 150)
  view.AddLevelButton:SetPoint("LEFT", view.AddName, "RIGHT", 10, 0)
  view.AddReason = W.EditBox(add, 300)
  view.AddReason:SetPoint("LEFT", view.AddLevelButton, "RIGHT", 10, 0)
  view.AddReason:SetMaxLetters(200)
  view.AddReason.Hint = W.Text(view.AddReason, "GameFontDisableSmall", "What they did")
  view.AddReason.Hint:SetPoint("LEFT", 2, 0)
  for _, box in ipairs({ view.AddName, view.AddReason }) do
    box:SetScript("OnTextChanged", function(self) self.Hint:SetShown((self:GetText() or "") == "") end)
    box:SetScript("OnEnterPressed", function() view:Submit() end)
  end
  view.AddCancel = W.Button(add, L.BL_CANCEL, function() view:CloseAdd() end, 90, { small = true })
  view.AddCancel:SetPoint("RIGHT", -4, 0)
  view.AddSubmit = W.Button(add, L.BL_ADD, function() view:Submit() end, 100, { small = true })
  view.AddSubmit:SetPoint("RIGHT", view.AddCancel, "LEFT", -6, 0)
  view.AddFrom = W.Text(add, "GameFontDisableSmall")
  view.AddFrom:SetPoint("LEFT", view.AddReason, "RIGHT", 12, 0)
  view.AddFrom:SetPoint("RIGHT", view.AddSubmit, "LEFT", -8, 0)
  view.AddFrom:SetWordWrap(false)

  -- the detail card: the full page of one name, over the list --------------------------------------
  local detail = ns.CreateFrame("Frame", nil, listBox, BackdropTemplateMixin and "BackdropTemplate" or nil)
  detail:SetAllPoints()
  if detail.SetBackdrop then
    -- the page is opaque: our paper ground with a hairline edge (W.OLY). Nothing of the list
    -- shows through, and it is raised above the list's rows once the list is built (below)
    detail:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8",
      edgeSize = 1, insets = { left = 0, right = 0, top = 0, bottom = 0 } })
    local mode = BlMode()
    detail:SetBackdropColor(mode.ground[1], mode.ground[2], mode.ground[3], 1)
    detail:SetBackdropBorderColor(mode.hair[1], mode.hair[2], mode.hair[3], 1)
  end
  detail:Hide()
  view.Detail = detail
  detail.Back = W.Button(detail, L.BL_BACK, function() view:CloseDetail() end, 70, { small = true })
  detail.Back:SetPoint("TOPLEFT", 8, -8)
  detail.Name = W.Text(detail, "GameFontNormalLarge")
  detail.Name:SetPoint("TOPLEFT", 8, -36)
  detail.Name:SetWidth(500)
  if W.OLY_BOLD then
    local size = select(2, detail.Name:GetFont())
    pcall(detail.Name.SetFont, detail.Name, W.OLY_BOLD, size or 15)
  end
  BlInk(detail.Name, BlMode().heading)
  detail.Level = W.Text(detail, "GameFontHighlightSmall")
  detail.Level:SetPoint("TOPLEFT", 8, -62)
  detail.Level:SetWidth(500)
  detail.Reason = W.Text(detail, "GameFontHighlight")
  detail.Reason:SetPoint("TOPLEFT", 8, -82)
  detail.Reason:SetPoint("RIGHT", detail, "RIGHT", -8, 0)
  detail.Notes = W.Text(detail, "GameFontDisableSmall")
  detail.Notes:SetPoint("TOPLEFT", 8, -150)
  detail.Notes:SetPoint("RIGHT", detail, "RIGHT", -8, 0)
  detail.NoteBox = W.EditBox(detail, 300)
  detail.NoteBox:SetPoint("BOTTOMLEFT", 8, 38)
  detail.NoteBox.Hint = W.Text(detail.NoteBox, "GameFontDisableSmall", "A margin note for this page")
  detail.NoteBox.Hint:SetPoint("LEFT", 2, 0)
  detail.NoteBox:SetScript("OnEnterPressed", function()
    local rec = FindPage(view.detailKey)
    local text = ns.Names.Trim(detail.NoteBox:GetText() or "")
    if rec and text ~= "" then
      local om = rawget(_G, "OlympusMytikas")
      if om and type(om.BigBook) == "table" and om.BigBook.Command then
        pcall(om.BigBook.Command, "note " .. rec.name .. " " .. text) -- through our book: it syncs the note
      end
      detail.NoteBox:SetText("")
      view:Refresh()
    end
  end)
  detail.NoteAdd = W.Button(detail, "Add note", function() detail.NoteBox:GetScript("OnEnterPressed")() end,
    90, { small = true })
  detail.NoteAdd:SetPoint("LEFT", detail.NoteBox, "RIGHT", 8, 0)
  detail.Strike = W.Button(detail, "Strike page", function()
    local rec = FindPage(view.detailKey)
    if not rec then return end
    local om = rawget(_G, "OlympusMytikas")
    UI.Confirm("Strike " .. rec.name .. " from the book? The page is torn out for everyone and cannot come back.",
      { run = function()
          if om and type(om.BigBook) == "table" and om.BigBook.Forgive then pcall(om.BigBook.Forgive, rec.name) end
          view:CloseDetail()
          view:Refresh()
        end }, "Strike page", true)
  end, 100, { small = true })
  detail.Strike:SetPoint("BOTTOMRIGHT", -8, 8)
  detail.Up = W.Button(detail, "+ Level", function()
    local rec = FindPage(view.detailKey)
    local om = rawget(_G, "OlympusMytikas")
    if rec and om and type(om.BigBook) == "table" and om.BigBook.Add and rec.level < 5 then
      pcall(om.BigBook.Add, { name = rec.name, level = rec.level + 1, reason = rec.reason,
        surname = rec.surname, where = rec.where, class = rec.class, keepBy = true })
      view:Refresh()
    end
  end, 80, { small = true })
  detail.Up:SetPoint("RIGHT", detail.Strike, "LEFT", -6, 0)
  detail.Down = W.Button(detail, "- Level", function()
    local rec = FindPage(view.detailKey)
    local om = rawget(_G, "OlympusMytikas")
    if rec and om and type(om.BigBook) == "table" and om.BigBook.Add and rec.level > 1 then
      pcall(om.BigBook.Add, { name = rec.name, level = rec.level - 1, reason = rec.reason,
        surname = rec.surname, where = rec.where, class = rec.class, keepBy = true })
      view:Refresh()
    end
  end, 80, { small = true })
  detail.Down:SetPoint("RIGHT", detail.Up, "LEFT", -6, 0)

  -- Back from a page: the card goes and the list rows come back under it
  function view:CloseDetail()
    self.Detail:Hide()
    if self.List then self.List:Show() end
    GameTooltip:Hide()
  end

  function view:ShowDetail(rec)
    local d = self.Detail
    if not rec then self:CloseDetail() return end
    self.detailKey = rec.name
    local pin = OnOurKosBoard(rec.name) and KOS_PIN or ""
    PaintInks() -- the card's paper and ink in the mode in force (its level line keeps the strike colour, set below)
    d.Name:SetText(pin .. ClassIcon(rec.class) .. W.ClassName(rec.name, rec.class))
    local rgb, lname = LevelLook(rec.level)
    d.Level:SetText("Strike level " .. rec.level .. " - " .. lname)
    d.Level:SetTextColor(rgb[1], rgb[2], rgb[3])
    d.Reason:SetText(rec.reason ~= "" and rec.reason or "no reason given")
    local meta = {}
    if rec.by ~= "" then meta[#meta + 1] = "Added by " .. rec.by end
    if rec.date ~= "" then meta[#meta + 1] = rec.date end
    if rec.where ~= "" then meta[#meta + 1] = rec.where end
    local notes = type(rec.notes) == "table" and rec.notes or {}
    local lines = { table.concat(meta, "  -  ") }
    if #notes == 0 then
      lines[#lines + 1] = "No margin notes yet - /bog note <name> <text> writes one."
    else
      for i = 1, math.min(#notes, 5) do
        lines[#lines + 1] = "- " .. notes[i].text .. (notes[i].by ~= "" and (" (" .. notes[i].by .. ")") or "")
      end
      if #notes > 5 then lines[#lines + 1] = "... and " .. (#notes - 5) .. " more margin notes" end
    end
    d.Notes:SetText(table.concat(lines, "\n"))
    d.NoteBox:SetText("")
    d.NoteBox.Hint:SetShown(true)
    -- the page covers the list: the rows go while it is open (the whole scroll frame, so the
    -- list's own refreshes inside cannot pull them back over the page), and the row tooltip
    -- left over from the click goes with them
    self.List:Hide()
    GameTooltip:Hide()
    d:Show()
  end

  -- rows ------------------------------------------------------------------------------------------
  view.List = W.ScrollList(listBox, ROW, function(row)
    row:EnableMouse(true)
    row.Cells = {}
    for _, key in ipairs({ "name", "reason", "level", "by", "when" }) do
      local cell = W.Text(row, "GameFontHighlightSmall")
      cell:SetWordWrap(false)
      cell:SetJustifyH("LEFT")
      row.Cells[key] = cell
    end
    Place(row, row.Cells)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(0.620, 0.650, 0.690, 0.1)
    row.Highlight = highlight
    -- a click on a row: the full page of that name
    row:SetScript("OnMouseUp", function(self, button)
      local item = self.item
      if button ~= "LeftButton" or not item or not item.rec then return end
      view:ShowDetail(item.rec)
    end)
    row:SetScript("OnEnter", function(self)
      local rec = self.item and self.item.rec
      if not rec then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(rec.name, 0.840, 0.850, 0.870)
      if rec.reason ~= "" then GameTooltip:AddLine(rec.reason, 1, 1, 1, true) end
      GameTooltip:AddLine("Click for the full page, margin notes and actions.", 0.620, 0.650, 0.690)
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end, function(row, item)
    row.item = item
    local c = row.Cells
    local rec = item.rec
    local pin = OnOurKosBoard(rec.name) and KOS_PIN or ""
    -- the name keeps its class colour (W.ClassName markup) - untouched. Reason and the
    -- by/when greys take the mode in force at fill time (BlMode): the reason cells' built-in
    -- heading colour froze at build in whatever mode the tab was built in.
    c.name:SetText(pin .. ClassIcon(rec.class) .. W.ClassName(rec.name, rec.class))
    c.reason:SetText(rec.short ~= "" and rec.short or rec.reason)
    local ink = BlMode()
    c.reason:SetTextColor(ink.heading[1], ink.heading[2], ink.heading[3])
    local rgb, lname = LevelLook(rec.level)
    c.level:SetText(rec.level .. " - " .. lname)
    c.level:SetTextColor(rgb[1], rgb[2], rgb[3]) -- the book's strike colour: its own, untouched
    c.by:SetText(rec.by ~= "" and rec.by or "?")
    c.when:SetText(rec.date ~= "" and rec.date or "?")
    c.by:SetTextColor(ink.muted[1], ink.muted[2], ink.muted[3])
    c.when:SetTextColor(ink.muted[1], ink.muted[2], ink.muted[3])
  end)
  view.List:SetPoint("TOPLEFT", 4, -28)
  view.List:SetPoint("BOTTOMRIGHT", -26, 4)
  do
    local get = view.List.GetFrameLevel
    local level = type(get) == "function" and get(view.List) or nil
    if type(level) == "number" and view.Detail.SetFrameLevel then
      view.Detail:SetFrameLevel(level + 10) -- the card, and its own buttons with it
    end
  end

  view.Empty = W.Text(listBox, "GameFontDisable", "no pages yet")
  view.Empty:SetPoint("TOP", 0, -80)
  view.Empty:SetWidth(520)

  -- Our ink, repainted live from the current mode (BlMode): the static texts and the detail card
  -- are built once - W.Text/W.Heading froze the mode they were built in into them - so they take
  -- the mode's triples here, at build end, on every refresh and whenever the page shows, and
  -- ShowDetail repaints the card as it opens. Class colours and the strike level (set in
  -- ShowDetail) are colours of their own and stay out of this.
  PaintInks = function()
    local ink = BlMode()
    BlInk(title, ink.heading)
    BlInk(search.Hint, ink.soft)
    BlInk(view.Summary, ink.soft)
    for _, head in pairs(heads) do BlInk(head, ink.heading) end
    if headerLine.SetColorTexture then
      headerLine:SetColorTexture(ink.accent[1], ink.accent[2], ink.accent[3], 0.3)
    end
    BlInk(view.AddName.Hint, ink.soft)
    BlInk(view.AddReason.Hint, ink.soft)
    BlInk(view.AddFrom, ink.soft)
    BlInk(detail.Name, ink.heading)
    BlInk(detail.Reason, ink.heading)
    BlInk(detail.Notes, ink.soft)
    BlInk(detail.NoteBox.Hint, ink.soft)
    BlInk(view.Empty, ink.soft)
    if detail.SetBackdropColor and detail.SetBackdropBorderColor then
      detail:SetBackdropColor(ink.ground[1], ink.ground[2], ink.ground[3], 1)
      detail:SetBackdropBorderColor(ink.hair[1], ink.hair[2], ink.hair[3], 1)
    end
  end
  if panel.HookScript then pcall(panel.HookScript, panel, "OnShow", function() PaintInks() end) end
  PaintInks()

  -- behaviour ---------------------------------------------------------------------------------------
  function view:SetAddLevel(level)
    self.addLevel = math.max(1, math.min(5, math.floor(tonumber(level) or 1)))
    local rgb, lname = LevelLook(self.addLevel)
    self.AddLevelButton:SetText("Level " .. self.addLevel .. " - " .. lname)
    local label = self.AddLevelButton.GetFontString and self.AddLevelButton:GetFontString()
    if label then label:SetTextColor(rgb[1], rgb[2], rgb[3]) end
  end

  -- name: filled in (target, /guildy bl); seen: { c, l, f } of a unit
  -- a page of the book with that name: the row becomes an edit (the button says Save)
  function view:OpenAdd(name, seen, level, reason)
    self:CloseDetail() -- a report while a page is open: the page goes, the add row shows
    self.addSeen = seen
    self.AddName:SetText(name or "")
    local existing = name and FindPage(name) or nil
    self.editing = existing and existing.name or nil
    self.AddSubmit:SetText(existing and L.BL_SAVE or L.BL_ADD)
    self.AddReason:SetText(reason or (existing and existing.reason or "") or "")
    self:SetAddLevel(level or (existing and existing.level) or 3)
    if seen and seen.l then
      self.AddFrom:SetText(L.BL_FROM_TARGET:format(seen.f == "H" and L.BL_HORDE or seen.f == "A" and L.BL_ALLIANCE or "?",
        seen.l))
    else
      self.AddFrom:SetText("")
    end
    self.AddRow:Show()
    self.List:SetPoint("TOPLEFT", 4, -58)
    if name then self.AddReason:SetFocus() else self.AddName:SetFocus() end
  end

  function view:CloseAdd()
    self.editing = nil
    self.AddRow:Hide()
    self.AddName:ClearFocus()
    self.AddReason:ClearFocus()
    self.addSeen = nil
    self.List:SetPoint("TOPLEFT", 4, -28)
  end

  function view:Submit()
    local name = ns.Names.Trim(self.AddName:GetText() or "")
    local om = rawget(_G, "OlympusMytikas")
    local book = om and type(om.BigBook) == "table" and om.BigBook
    if not (name ~= "" and book and book.Add) then
      ns.Print("the Big Book of Dickheads is not loaded.")
      return
    end
    local reason = ns.Names.Trim((self.AddReason:GetText() or ""):gsub("||", "|"))
    local seen = self.addSeen
    local existing = self.editing and FindPage(self.editing) or nil
    local okAdd, rec = pcall(book.Add, {
      name = name,
      level = self.addLevel or 3,
      class = (seen and seen.c) or (existing and existing.class) or "",
      where = (seen and (seen.f == "H" and "Horde" or seen.f == "A" and "Alliance")) or (existing and existing.where) or "",
      surname = existing and existing.surname or "",
      reason = reason ~= "" and reason or "no reason given",
      keepBy = existing and true or nil, -- an edit keeps the page's original reporter
    })
    if not okAdd or not rec then
      ns.Print("the book did not take that name.")
      return
    end
    self:CloseAdd()
    self:Refresh()
  end

  local function Matches(rec, query)
    if query == "" then return true end
    if ns.Names.Lower(rec.name):find(query, 1, true) then return true end
    local reason = rec.reason ~= "" and rec.reason or rec.short or ""
    return reason:lower():find(query, 1, true) ~= nil
  end

  function view:Refresh()
    PaintInks() -- static ink and the card's paper follow the mode in force
    local _, records = Book()
    local all = records or {}
    local query = ns.Names.Lower(self.query or "")
    local items = {}
    for _, rec in ipairs(all) do
      if Matches(rec, query) then items[#items + 1] = { rec = rec } end
    end
    self.List:SetItems(items)
    self.Empty:SetShown(#all == 0)
    self.Summary:SetText(#all .. (#all == 1 and " page" or " pages"))
    -- the open detail follows its page (a strike takes it away, a note keeps it current)
    if self.Detail:IsShown() then
      local rec = FindPage(self.detailKey)
      if rec then self:ShowDetail(rec) else self:CloseDetail() end
    end
  end

  -- our book's sync bursts do not fire Guildy's events: the tab watches the book's sorted list
  -- (the book drops its cache whenever its records change) while it is shown
  local watcher = ns.CreateFrame("Frame", nil, panel)
  watcher.elapsed = 0
  watcher:SetScript("OnUpdate", function(self, elapsed)
    self.elapsed = (self.elapsed or 0) + (elapsed or 0)
    if self.elapsed < 1 then return end
    self.elapsed = 0
    if not panel:IsShown() then return end
    local _, records = Book()
    if records ~= view.listShown then view:Refresh() end
  end)
  local rawRefresh = view.Refresh
  function view:Refresh(...)
    self.listShown = select(2, Book())
    return rawRefresh(self, ...)
  end

  return view
end

-- /guildy bl: the add row, filled in with the target (a player not in the guild) or the given name
function UI.BlacklistAdd(name)
  local seen
  if not name or name == "" then
    local unit = "target"
    if ns.Try(rawget(_G, "UnitIsPlayer"), unit) then
      name = ns.Names.FromUnit(ns.Try(UnitName, unit))
      local _, class = ns.Try(rawget(_G, "UnitClass"), unit)
      local faction = ns.Try(rawget(_G, "UnitFactionGroup"), unit)
      if not ns.AnySecret(class, faction) then
        seen = { c = class, l = ns.Try(rawget(_G, "UnitLevel"), unit),
          f = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil }
      end
    end
  end
  UI.Show()
  UI.SelectTab("blacklist")
  local view = UI.TabView("blacklist")
  if view then view:OpenAdd(name ~= "" and name or nil, seen) end
end

-- Olympus: our book's tab, named like the tab of our main window
UI.RegisterTab("blacklist", 10, "Dickheads", Build)
