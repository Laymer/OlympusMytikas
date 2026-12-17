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

local ink = W.OLY.dark
local book = ns.BigBook
local FindPage = book.Find

local function LevelLook(level)
  local def = book.Levels[level]
  return def.rgb, def.name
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
  cells.reason:SetPoint("RIGHT", cells.by, "LEFT", -8, 0)
end

local function Build(panel)
  local L = ns.L
  local view = { query = "", filter = 0 }
  function view:IsVisible() return panel:IsVisible() end

  -- toolbar ----------------------------------------------------------------------------------------
  local page = W.Page(panel)
  local main, bar = page.Body, page.Bar

  -- header: the book's name, our bold heading face
  local title = W.Heading(bar, "The Big Book of Dickheads", 12)
  if title.Divider then title.Divider:Hide() end
  page:Left(title)
  view.Title = title

  local search = page:Left(W.EditBox(bar, 170), 10)
  search.Hint = W.Text(search, "GameFontDisableSmall", L.BL_SEARCH)
  search.Hint:SetPoint("LEFT", 2, 0)
  search:SetScript("OnTextChanged", function(self)
    view.query = (self:GetText() or ""):lower()
    self.Hint:SetShown(view.query == "")
    view:Refresh()
  end)
  view.Search = search

  view.Filter = page:Left(W.MenuButton(bar, "All levels", function()
    local items = {}
    for i = 0, 5 do
      local label = i == 0 and "All levels" or "Level " .. i
      items[#items + 1] = { text = i == 0 and label or label .. " - " .. book.Levels[i].name,
        checked = view.filter == i, onClick = function()
          view.filter = i
          view.Filter:SetText(label)
          view:CloseDetail()
          view:Refresh()
        end }
    end
    return items
  end, 108))

  view.AddButton = page:Right(W.Button(bar, "New report", function()
    local name = ns.Names.Trim(search:GetText() or "")
    if name ~= "" then
      search:SetText("")
      view.query = ""
      search.Hint:Show()
    end
    UI.BlacklistAdd(name)
  end, 100, { small = true }))
  view.SyncButton = page:Right(W.Button(bar, "Sync book", function()
    book.Command("sync")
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
  headerLine:SetColorTexture(ink.accent[1], ink.accent[2], ink.accent[3], 0.3)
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
  add:SetHeight(58)
  local addBack = add:CreateTexture(nil, "BACKGROUND")
  addBack:SetAllPoints()
  addBack:SetColorTexture(ink.muted[1], ink.muted[2], ink.muted[3], 0.1)
  add:Hide()
  view.AddRow = add
  view.AddName = W.EditBox(add, 160)
  view.AddName:SetPoint("TOPLEFT", 12, -5)
  view.AddName:SetMaxLetters(32)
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
  end, 190)
  view.AddLevelButton:SetPoint("LEFT", view.AddName, "RIGHT", 10, 0)
  view.AddSurname = W.EditBox(add, 170)
  view.AddSurname:SetPoint("LEFT", view.AddLevelButton, "RIGHT", 10, 0)
  view.AddSurname:SetMaxLetters(28)
  view.AddSurname.Hint = W.Text(view.AddSurname, "GameFontDisableSmall", "Surname (optional)")
  view.AddSurname.Hint:SetPoint("LEFT", 2, 0)
  view.AddWhere = W.EditBox(add, 170)
  view.AddWhere:SetPoint("LEFT", view.AddSurname, "RIGHT", 10, 0)
  view.AddWhere:SetMaxLetters(28)
  view.AddWhere.Hint = W.Text(view.AddWhere, "GameFontDisableSmall", "Where (optional)")
  view.AddWhere.Hint:SetPoint("LEFT", 2, 0)
  view.AddReason = W.EditBox(add, 300)
  view.AddReason:SetPoint("BOTTOMLEFT", 12, 5)
  view.AddReason:SetMaxLetters(200)
  view.AddReason.Hint = W.Text(view.AddReason, "GameFontDisableSmall", "What they did")
  view.AddReason.Hint:SetPoint("LEFT", 2, 0)
  for _, box in ipairs({ view.AddName, view.AddReason, view.AddWhere, view.AddSurname }) do
    BlInk(box.Hint, ink.soft)
    box:SetScript("OnTextChanged", function(self) self.Hint:SetShown((self:GetText() or "") == "") end)
    box:SetScript("OnEnterPressed", function() view:Submit() end)
  end
  view.AddCancel = W.Button(add, L.BL_CANCEL, function() view:CloseAdd() end, 90, { small = true })
  view.AddCancel:SetPoint("BOTTOMRIGHT", -4, 5)
  view.AddSubmit = W.Button(add, L.BL_ADD, function() view:Submit() end, 100, { small = true })
  view.AddSubmit:SetPoint("RIGHT", view.AddCancel, "LEFT", -6, 0)
  view.AddFrom = W.Text(add, "GameFontDisableSmall")
  local canShoot = type(Screenshot) == "function"
  if canShoot then
    view.AddShot = W.Button(add, "Save + screenshot", function() view:Submit(true) end, 132, { small = true })
    view.AddShot:SetPoint("RIGHT", view.AddSubmit, "LEFT", -6, 0)
  end
  view.AddReason:SetPoint("RIGHT", view.AddShot or view.AddSubmit, "LEFT", -12, 0)
  view.AddFrom:SetPoint("LEFT", view.AddWhere, "RIGHT", 12, 0)
  view.AddFrom:SetPoint("RIGHT", add, "RIGHT", -4, 0)
  view.AddFrom:SetWordWrap(false)

  -- the detail card: the full page of one name, over the list --------------------------------------
  local detail = ns.CreateFrame("Frame", nil, listBox, BackdropTemplateMixin and "BackdropTemplate" or nil)
  detail:SetAllPoints()
  if detail.SetBackdrop then
    -- the page is opaque: our paper ground with a hairline edge (W.OLY). Nothing of the list
    -- shows through, and it is raised above the list's rows once the list is built (below)
    detail:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8",
      edgeSize = 1, insets = { left = 0, right = 0, top = 0, bottom = 0 } })
    detail:SetBackdropColor(ink.ground[1], ink.ground[2], ink.ground[3], 1)
    detail:SetBackdropBorderColor(ink.hair[1], ink.hair[2], ink.hair[3], 1)
  end
  detail:Hide()
  view.Detail = detail
  detail.Back = W.Button(detail, L.BL_BACK, function() view:CloseDetail() end, 70, { small = true })
  detail.Back:SetPoint("TOPLEFT", 8, -8)
  local quips = {
    "On probation. May still be trusted with the campfire.",
    "Bring a witness. Preferably one who can resurrect.",
    "The loot council has requested a word. Several, actually.",
    "Even the summoning stone says they're out of range.",
    "The guild voted to send them a hearthstone. One way.",
  }
  -- Flavour text stays separate from the guild's actual statement.
  local function aside(rec)
    local reason = (rec.reason or ""):lower()
    if reason:find("ninja", 1, true) then
      return "Vanished with the loot. Oddly, nobody remembers inviting a rogue."
    elseif reason:find("afk", 1, true) then
      return "Last seen typing 'brb'. The raid has since celebrated two birthdays."
    elseif reason:find("loot", 1, true) then
      return "The chest is empty. The witness log, on the other hand..."
    elseif reason:find("pull", 1, true) then
      return "The tank was ready. Unfortunately, it was the next dungeon's tank."
    end
    return quips[rec.level]
  end
  local function label(parent, text, x, y, colour)
    local t = W.Text(parent, "GameFontHighlightSmall", text)
    t:SetPoint("TOPLEFT", x, y)
    BlInk(t, colour or ink.muted)
    return t
  end
  local card = W.Box(detail)
  card:SetPoint("TOPLEFT", 10, -40)
  card:SetPoint("BOTTOMLEFT", 10, 42)
  card:SetWidth(224)
  label(card, "ROGUES' GALLERY", 14, -12, ink.heading)
  local face = card:CreateTexture(nil, "ARTWORK")
  face:SetPoint("TOP", 0, -37)
  face:SetSize(108, 108)
  local caption = label(card, "", 14, -154)
  local profile = label(card, "", 14, -175, ink.heading)
  local advice = label(card, "", 14, -202)
  for _, t in ipairs({ caption, profile, advice }) do
    t:SetWidth(196)
    t:SetJustifyH("CENTER")
  end
  advice:SetWordWrap(true)
  local function capture()
    if not canShoot or not view.detailKey or not detail:IsVisible() then return end
    GameTooltip:Hide()
    if not pcall(Screenshot) then ns.Print("Screenshot unavailable.") end
  end
  if canShoot then
    detail.Shot = W.Button(detail, "Screenshot", capture, 108, { small = true })
    detail.Shot:SetPoint("BOTTOMLEFT", 10, 8)
    local hint = W.Text(detail, "GameFontDisableSmall", "Local file only")
    hint:SetPoint("LEFT", detail.Shot, "RIGHT", 8, 0)
  end

  -- Keep the rendered portrait on its texture when the target changes.
  -- Only the current page and pending form own a portrait; no image data goes on the wire.
  local faceKey, faceClass, faceInfo
  local function portrait(name, unit)
    local key = book.Key(name)
    if key == "" or not unit or unit == "" or not ns.Try(UnitIsPlayer, unit) then return end
    local who = ns.Try(UnitName, unit)
    if ns.AnySecret(who) or not who or book.Key(who) ~= key then return end
    local class, token = ns.Try(UnitClass, unit)
    local race = ns.Try(UnitRace, unit)
    local lvl = ns.Try(UnitLevel, unit)
    if ns.AnySecret(class, token, race, lvl) then return end
    if type(SetPortraitTexture) ~= "function" then return end
    local ok, result = pcall(SetPortraitTexture, face, unit)
    if not ok or result == false then return end
    faceKey, faceClass = key, token
    faceInfo = (tonumber(lvl) and tonumber(lvl) > 0 and ("Lv " .. lvl .. "   ") or "")
      .. (race and race .. " " or "") .. (class or "")
  end
  local function showFace(rec)
    local key = book.Key(rec.name)
    if faceKey ~= key then portrait(rec.name, "target") end
    if faceKey == key then
      caption:SetText("Local portrait")
      profile:SetText(faceInfo)
    else
      faceKey = nil
      face:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
      caption:SetText("Camera shy")
      profile:SetText(rec.class ~= "" and rec.class or "Class unknown")
    end
    advice:SetText(aside(rec))
  end
  detail:SetScript("OnEvent", function()
    local rec = FindPage(view.detailKey)
    if rec and detail:IsVisible() then showFace(rec) end
  end)
  detail:RegisterEvent("PLAYER_TARGET_CHANGED")
  detail.Meta = label(detail, "", 250, -14)
  detail.Meta:SetPoint("RIGHT", detail, "RIGHT", -14, 0)
  detail.Meta:SetWordWrap(false)
  detail.Name = W.Text(detail, "GameFontNormalLarge")
  detail.Name:SetPoint("TOPLEFT", 250, -42)
  detail.Name:SetWidth(550)
  if W.OLY_BOLD then
    local size = select(2, detail.Name:GetFont())
    pcall(detail.Name.SetFont, detail.Name, W.OLY_BOLD, size or 15)
  end
  BlInk(detail.Name, ink.heading)
  detail.Level = W.Text(detail, "GameFontHighlightSmall")
  detail.Level:SetPoint("TOPLEFT", 250, -67)
  detail.Level:SetWidth(500)
  detail.Reason = W.Text(detail, "GameFontHighlight")
  label(detail, "THE CHARGE", 250, -96)
  detail.Reason:SetPoint("TOPLEFT", 250, -116)
  detail.Reason:SetWordWrap(true)
  detail.Witnesses = label(detail, "", 250, -180, ink.heading)
  detail.Reason:SetPoint("RIGHT", detail, "RIGHT", -8, 0)
  detail.Notes = W.ScrollList(detail, 50, function(row)
    row.Text = W.Text(row, "GameFontDisableSmall")
    row.Text:SetPoint("LEFT", 0, 0)
    row.Text:SetPoint("RIGHT", -4, 0)
    row.Text:SetWordWrap(true)
    BlInk(row.Text, ink.muted)
  end, function(row, text) row.Text:SetText(text) end)
  detail.Notes:SetPoint("TOPLEFT", 250, -202)
  detail.Notes:SetPoint("BOTTOMRIGHT", -26, 68)
  detail.NoteBox = W.EditBox(detail, 300)
  detail.NoteBox:SetPoint("BOTTOMLEFT", 250, 38)
  detail.NoteBox:SetPoint("RIGHT", detail, "RIGHT", -116, 0)
  detail.NoteBox.Hint = W.Text(detail.NoteBox, "GameFontDisableSmall", "What did you see? Add your side of the story.")
  detail.NoteBox.Hint:SetPoint("LEFT", 2, 0)
  detail.NoteBox:SetMaxLetters(160)
  detail.NoteBox:SetScript("OnTextChanged", function(self) self.Hint:SetShown(self:GetText() == "") end)
  detail.NoteBox:SetScript("OnEnterPressed", function()
    local rec = FindPage(view.detailKey)
    local text = ns.Names.Trim(detail.NoteBox:GetText() or "")
    if rec and text ~= "" and book.Note(rec.name, text) then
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
    UI.Confirm("Strike " .. rec.name .. " from the book? The page is torn out for everyone and cannot come back.",
      { run = function()
          book.Forgive(rec.name)
          view:CloseDetail()
          view:Refresh()
        end }, "Strike page", true)
  end, 100, { small = true })
  detail.Strike:SetPoint("BOTTOMRIGHT", -8, 8)
  local function ChangeLevel(delta)
    local rec = FindPage(view.detailKey)
    if rec then book.SetLevel(rec.name, rec.level + delta); view:Refresh() end
  end
  detail.Up = W.Button(detail, "+ Level", function() ChangeLevel(1) end, 80, { small = true })
  detail.Up:SetPoint("RIGHT", detail.Strike, "LEFT", -6, 0)
  detail.Down = W.Button(detail, "- Level", function() ChangeLevel(-1) end, 80, { small = true })
  detail.Down:SetPoint("RIGHT", detail.Up, "LEFT", -6, 0)
  detail.Edit = W.Button(detail, "Edit report", function()
    if FindPage(view.detailKey) then view:OpenAdd(view.detailKey) end
  end, 106, { small = true })
  detail.Edit:SetPoint("RIGHT", detail.Down, "LEFT", -6, 0)

  local function DisplayName(rec)
    local suffix = rec.surname and rec.surname ~= "" and " - " .. rec.surname or ""
    return ClassIcon(rec.class) .. W.ClassName(rec.name, rec.class) .. suffix
  end

  -- Back from a page: the card goes and the list rows come back under it
  function view:CloseDetail()
    self.detailKey, book.State.selected = nil, nil
    self.Detail.NoteBox:ClearFocus()
    self.Detail:Hide()
    if self.List then self.List:Show() end
    GameTooltip:Hide()
  end

  function view:ShowDetail(rec)
    local d = self.Detail
    if not rec then self:CloseDetail() return end
    if self.AddRow:IsShown() then self:CloseAdd() end
    if self.detailKey ~= rec.name then
      d.NoteBox:SetText("")
      d.Notes:SetVerticalScroll(0)
    end
    book.State.selected = book.Key(rec.name)
    self.detailKey = rec.name
    local pin = OnOurKosBoard(rec.name) and KOS_PIN or ""
    showFace(rec)
    d.Name:SetText(pin .. DisplayName(rec))
    d.Up:SetEnabled(rec.level < 5)
    d.Down:SetEnabled(rec.level > 1)
    local rgb, lname = LevelLook(rec.level)
    d.Level:SetText("Strike level " .. rec.level .. " - " .. lname)
    d.Level:SetTextColor(rgb[1], rgb[2], rgb[3])
    d.Reason:SetText(rec.reason ~= "" and rec.reason or "no reason given")
    local meta = {}
    if rec.by ~= "" then meta[#meta + 1] = "Added by " .. rec.by end
    if rec.date ~= "" then meta[#meta + 1] = rec.date end
    if rec.where ~= "" then meta[#meta + 1] = rec.where end
    local notes = type(rec.notes) == "table" and rec.notes or {}
    d.Meta:SetText(table.concat(meta, "   /   "))
    d.Witnesses:SetText("WITNESS LOG   /   " .. #notes .. (#notes == 1 and " entry" or " entries"))
    local lines = {}
    if #notes == 0 then
      lines[1] = "The witnesses are still rolling for who speaks first."
    else
      for i = #notes, 1, -1 do
        local note = notes[i]
        local sec = tonumber(note.ts)
        local stamp = sec and sec > 0 and sec < 1e10 and ns.Try(date, "%d %b %Y, %H:%M", math.floor(sec))
        local author = note.by and note.by ~= "" and note.by or "Anonymous"
        lines[#lines + 1] = author .. (stamp and "   /   " .. stamp or "") .. "\n" .. note.text
      end
    end
    d.Notes:SetItems(lines)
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
    highlight:SetColorTexture(ink.muted[1], ink.muted[2], ink.muted[3], 0.1)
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
      GameTooltip:SetText(rec.name, ink.heading[1], ink.heading[2], ink.heading[3])
      if rec.reason ~= "" then GameTooltip:AddLine(rec.reason, 1, 1, 1, true) end
      GameTooltip:AddLine("Click for the full page, margin notes and actions.", ink.muted[1], ink.muted[2], ink.muted[3])
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end, function(row, item)
    row.item = item
    local c = row.Cells
    local rec = item.rec
    local pin = OnOurKosBoard(rec.name) and KOS_PIN or ""
    c.name:SetText(pin .. DisplayName(rec))
    c.reason:SetText(rec.short ~= "" and rec.short or rec.reason)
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
  view.Empty:SetPoint("TOP", 0, -110)
  view.Empty:SetWidth(520)
  BlInk(title, ink.heading)
  BlInk(search.Hint, ink.soft)
  BlInk(view.Summary, ink.soft)
  for _, head in pairs(heads) do BlInk(head, ink.heading) end
  BlInk(view.AddFrom, ink.soft)
  BlInk(detail.Reason, ink.heading)
  BlInk(detail.NoteBox.Hint, ink.soft)
  BlInk(view.Empty, ink.soft)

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
  function view:OpenAdd(name, seen, level, reason, fields)
    self:CloseDetail()
    fields = fields or {}
    self.addSeen = seen
    self.seenKey = book.Key(name)
    portrait(name, fields.unit or "target")
    local existing = FindPage(name)
    self.editing = existing and existing.name
    self.AddName:SetEnabled(not existing)
    self.AddName:SetText(self.editing or name or "")
    self.AddSurname:SetText(fields.surname or (existing and existing.surname) or "")
    local zone = name and name ~= "" and faceKey == self.seenKey and ns.Try(GetRealZoneText)
    self.AddWhere:SetText(fields.where or (existing and existing.where) or zone or "")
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
    self.List:SetPoint("TOPLEFT", 4, -92)
    if name and name ~= "" then self.AddReason:SetFocus() else self.AddName:SetFocus() end
  end

  function view:CloseAdd()
    self.editing = nil
    self.AddRow:Hide()
    self.AddName:ClearFocus()
    self.AddReason:ClearFocus()
    self.AddSurname:ClearFocus()
    self.AddWhere:ClearFocus()
    self.addSeen = nil
    self.List:SetPoint("TOPLEFT", 4, -28)
  end

  function view:Submit(withShot)
    local name = ns.Names.Trim(self.AddName:GetText() or "")
    if name == "" then self.AddFrom:SetText("Name required"); self.AddName:SetFocus(); return end
    local reason = ns.Names.Trim((self.AddReason:GetText() or ""):gsub("||", "|"))
    if reason == "" then self.AddFrom:SetText("Reason required"); self.AddReason:SetFocus(); return end
    if not self.editing and FindPage(name) then
      self:OpenAdd(name, self.addSeen, self.addLevel, reason)
      self.AddFrom:SetText("Review existing report")
      return
    end
    local key = book.Key(name)
    if faceKey ~= key then portrait(name, "target") end
    local rec = book.SaveReport({
      name = name, reason = reason, level = self.addLevel,
      surname = self.AddSurname:GetText(), where = self.AddWhere:GetText(),
      class = faceKey == key and faceClass or self.seenKey == key and self.addSeen and self.addSeen.c or "",
    }, self.editing)
    if not rec then self.AddFrom:SetText("Could not save"); return end
    self:CloseAdd()
    self:Refresh()
    self:ShowDetail(rec)
    if withShot and canShoot then
      C_Timer.After(0.25, function()
        if view.detailKey == rec.name then capture() end
      end)
    end
  end

  local function Matches(rec, query)
    if query == "" then return true end
    if ns.Names.Lower(rec.name):find(query, 1, true) then return true end
    if ns.Names.Lower(rec.surname or ""):find(query, 1, true) then return true end
    local reason = rec.reason ~= "" and rec.reason or rec.short or ""
    for _, value in ipairs({ reason, rec.by or "", rec.where or "", rec.class or "" }) do
      if ns.Names.Lower(value):find(query, 1, true) then return true end
    end
    for _, note in ipairs(rec.notes or {}) do
      if ns.Names.Lower(note.text or ""):find(query, 1, true) then return true end
    end
    return false
  end

  function view:Refresh()
    local all = book.Sorted()
    local query = ns.Names.Lower(self.query or "")
    local items = {}
    for _, rec in ipairs(all) do
      if (self.filter == 0 or rec.level == self.filter) and Matches(rec, query) then
        items[#items + 1] = { rec = rec }
      end
    end
    self.List:SetItems(items)
    self.Empty:SetText(#all == 0 and "No pages yet" or "No matching reports")
    self.Empty:SetShown(#items == 0)
    local count = #items == #all and #all or (#items .. " / " .. #all)
    self.Summary:SetText(count .. (#all == 1 and " page" or " pages"))
    -- the open detail follows its page (a strike takes it away, a note keeps it current)
    if self.Detail:IsShown() then
      local rec = FindPage(self.detailKey)
      if rec then self:ShowDetail(rec) else self:CloseDetail() end
    end
  end

  panel:HookScript("OnShow", function() view:Refresh() end)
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
  UI.OpenGuildTab("blacklist")
  local view = UI.TabView("blacklist")
  if view then view:OpenAdd(name ~= "" and name or nil, seen) end
end

UI.RegisterTab("blacklist", 10, "Dickheads", Build)
