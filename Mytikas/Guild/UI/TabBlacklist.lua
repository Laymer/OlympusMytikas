-- Dickheads tab: OUR Big Book of Dickheads (the addon's own BigBook.lua, reached through the
-- Mytikas table like the dragons/marks integrations) read inside the guild window. One book,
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
local KOS_PIN = "|TInterface\\AddOns\\Mytikas\\Media\\bounty:12:12|t "
local kosCache, kosAt

local function OlyKey(name)
  return type(name) == "string" and name:lower():gsub("%s+", "") or nil
end

local function OnOurKosBoard(name)
  local om = rawget(_G, "Mytikas")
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

-- Report pictures are local: real unit portraits last for this session; only
-- identity/race/class metadata survives reload. Screenshots cannot be loaded as
-- addon textures. Never substitute the viewer's body for an unavailable player.
local function ReportPortrait(parent, caption, profile)
  local host = ns.CreateFrame("Frame", nil, parent)
  host:SetPoint("TOP", 0, -37)
  host:SetSize(108, 108)
  local fallback = UI.CharParts.Portrait(host, 108)
  fallback:SetAllPoints()
  local cache, serial, current, currentUnit = {}, 0
  local model, modelKey, modelUnit
  local ok, frame = pcall(ns.CreateFrame, "PlayerModel", nil, host)
  if ok and frame and type(frame.SetUnit) == "function" and type(frame.ClearModel) == "function" then
    model = frame
    model:SetAllPoints()
    model:Hide()
  elseif ok and frame then
    frame:Hide()
  end

  local function Store()
    MytikasDB = MytikasDB or {}
    if type(MytikasDB.reportPortraits) ~= "table" then MytikasDB.reportPortraits = {} end
    return MytikasDB.reportPortraits
  end
  local function Matches(unit, key)
    if type(unit) ~= "string" or unit == "" or ns.Try(UnitIsPlayer, unit) ~= true then return false end
    local name = ns.Try(UnitName, unit)
    return not ns.AnySecret(name) and type(name) == "string" and book.Key(name) == key
  end
  local function Resolve(key, preferred)
    if Matches(preferred, key) then return preferred end
    for _, unit in ipairs({ "target", "mouseover", "focus", "player" }) do
      if Matches(unit, key) then return unit end
    end
    for i = 1, 4 do
      local unit = "party" .. i
      if Matches(unit, key) then return unit end
    end
  end
  local function Ready(unit)
    for _, name in ipairs({ "UnitIsVisible", "UnitIsConnected", "IsUnitModelReadyForUI" }) do
      local fn = rawget(_G, name)
      if type(fn) == "function" then
        local value = ns.Try(fn, unit)
        if ns.AnySecret(value) or value ~= true then return false end
      end
    end
    return true
  end
  local function Remember(name, preferred)
    local key = book.Key(name)
    if key == "" then return end
    local unit = Resolve(key, preferred)
    if not unit then return Store()[key] end
    local class, token = ns.Try(UnitClass, unit)
    local race, raceFile = ns.Try(UnitRace, unit)
    local level, sex, guid = ns.Try(UnitLevel, unit), ns.Try(UnitSex, unit), ns.Try(UnitGUID, unit)
    if ns.AnySecret(class, token, race, raceFile, level, sex, guid) then return Store()[key] end
    local old = Store()[key]
    local info = type(old) == "table" and old or {}
    if type(class) == "string" then info.className = class end
    if type(token) == "string" then info.classFile = token end
    if type(race) == "string" then info.raceName = race end
    if type(raceFile) == "string" then info.raceFile = raceFile end
    if type(level) == "number" and level > 0 then info.level = level end
    if sex == 2 or sex == 3 then info.sex = sex end
    if type(guid) == "string" then info.guid = guid end
    info.seen = ns.Now()
    Store()[key] = info
    -- Limit persistent metadata independently of the much smaller texture cache.
    local count, oldest, oldestAt = 0, nil, math.huge
    for k, v in pairs(Store()) do
      count = count + 1
      local at = type(v) == "table" and tonumber(v.seen) or 0
      if k ~= key and (at or 0) < oldestAt then oldest, oldestAt = k, at or 0 end
    end
    if count > 256 and oldest then Store()[oldest] = nil end
    currentUnit = unit
    return info, unit
  end
  local function Texture(key)
    local entry = cache[key]
    if not entry then
      local count, oldest, age = 0, nil, math.huge
      for k, v in pairs(cache) do
        count = count + 1
        if v.used < age then oldest, age = k, v.used end
      end
      if count >= 24 then
        entry, cache[oldest] = cache[oldest], nil
        entry.texture:Hide()
        entry.ready = nil
      else
        entry = { texture = host:CreateTexture(nil, "ARTWORK") }
        entry.texture:SetAllPoints()
      end
      cache[key] = entry
    end
    serial = serial + 1
    entry.used = serial
    return entry
  end
  local function HideModel()
    if model then model:Hide() end
    modelKey, modelUnit = nil, nil
  end
  local function Show(rec, preferred, refresh)
    current = rec
    local key = book.Key(rec.name)
    local info, unit = Remember(rec.name, preferred or currentUnit)
    info = type(info) == "table" and info or {}
    local member = { key = key, guid = info.guid, classFile = info.classFile or rec.class,
      level = info.level, raceFile = info.raceFile, raceName = info.raceName, sex = info.sex }
    local race = fallback:SetMember(member)
    fallback:Show()
    for _, entry in pairs(cache) do entry.texture:Hide() end
    profile:SetText((info.level and ("Lv " .. info.level .. "   ") or "")
      .. (info.raceName and (info.raceName .. " ") or "")
      .. (info.className or (rec.class ~= "" and rec.class) or "Class unknown"))
    caption:SetText(race and "Saved race portrait" or "Class portrait")
    local entry = cache[key]
    if host:IsVisible() and unit and Ready(unit) then
      -- Rendering while the detail is hidden yields blank portraits on some
      -- clients. Always show the texture/model before asking the engine.
      entry = Texture(key)
      entry.texture:Show()
      if type(SetPortraitTexture) == "function" and (not entry.ready or refresh) then
        local rendered, result = pcall(SetPortraitTexture, entry.texture, unit)
        entry.ready = rendered and result ~= false
      end
      if model then
        if modelKey ~= key or modelUnit ~= unit or refresh then
          model:Show()
          pcall(model.ClearModel, model)
          if model.SetCamDistanceScale then pcall(model.SetCamDistanceScale, model, 1) end
          if model.SetPortraitZoom then pcall(model.SetPortraitZoom, model, 1) end
          if model.SetPosition then pcall(model.SetPosition, model, 0, 0, 0) end
          local loaded, result = pcall(model.SetUnit, model, unit)
          if loaded and result ~= false then modelKey, modelUnit = key, unit else HideModel() end
        end
        if modelKey == key then
          fallback:Hide()
          entry.texture:Hide()
          model:Show()
          caption:SetText("Live character portrait")
          return
        end
      end
    else
      HideModel()
    end
    if entry and entry.ready then
      entry.texture:Show()
      fallback:Hide()
      caption:SetText("Portrait from this session")
    elseif entry then
      entry.texture:Hide()
    end
  end
  host:SetScript("OnHide", HideModel)
  return { Remember = Remember, Show = Show, Hide = function() current = nil; HideModel() end,
    Current = function() return current end }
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
  local caption = label(card, "", 14, -154)
  local profile = label(card, "", 14, -175, ink.heading)
  local advice = label(card, "", 14, -202)
  for _, t in ipairs({ caption, profile, advice }) do
    t:SetWidth(196)
    t:SetJustifyH("CENTER")
  end
  advice:SetWordWrap(true)
  local shotPending, shotSerial = false, 0
  local function shotStatus(text)
    if detail.ShotStatus then detail.ShotStatus:SetText(text) end
  end
  local function capture()
    if not canShoot or not view.detailKey or not detail:IsVisible() or shotPending then return end
    GameTooltip:Hide()
    shotPending = true
    shotSerial = shotSerial + 1
    local request = shotSerial
    if detail.Shot then detail.Shot:SetEnabled(false) end
    shotStatus("Saving screenshot...")
    -- Keep this on the real button click, including Save + screenshot.
    local ok, result = pcall(Screenshot)
    if not ok or result == false then
      shotPending = false
      if detail.Shot then detail.Shot:SetEnabled(true) end
      shotStatus("Screenshot failed")
      ns.Print("Screenshot unavailable.")
    elseif C_Timer and type(C_Timer.After) == "function" then
      C_Timer.After(5, function()
        if shotPending and shotSerial == request then
          shotPending = false
          if detail.Shot then detail.Shot:SetEnabled(true) end
          shotStatus("No confirmation; check Screenshots")
        end
      end)
    end
  end
  if canShoot then
    detail.Shot = W.Button(detail, "Screenshot", capture, 108, { small = true })
    detail.Shot:SetPoint("BOTTOMLEFT", 10, 8)
    detail.ShotStatus = W.Text(detail, "GameFontDisableSmall", "Saves to WoW Screenshots")
    detail.ShotStatus:SetPoint("LEFT", detail.Shot, "RIGHT", 8, 0)
    detail.ShotStatus:SetWidth(200)
    detail.ShotStatus:SetWordWrap(true)
  end

  local picture = ReportPortrait(card, caption, profile)
  detail.PortraitCaption, detail.PortraitProfile = caption, profile
  local faceKey, faceClass
  local function portrait(name, unit)
    local info, found = picture.Remember(name, unit)
    if found then faceKey, faceClass = book.Key(name), info.classFile end
  end
  local function showFace(rec, unit, refresh)
    picture.Show(rec, unit, refresh)
    advice:SetText(aside(rec))
  end
  detail:SetScript("OnEvent", function(_, event, unit)
    if event == "SCREENSHOT_SUCCEEDED" or event == "SCREENSHOT_FAILED" then
      if shotPending then
        shotPending = false
        if detail.Shot then detail.Shot:SetEnabled(true) end
        shotStatus(event == "SCREENSHOT_SUCCEEDED" and "Saved in WoW Screenshots" or "Screenshot failed")
      end
      return
    end
    local rec = FindPage(view.detailKey)
    if rec and type(unit) == "string" and unit ~= "" then
      local name = ns.Try(UnitName, unit)
      if ns.AnySecret(name) or type(name) ~= "string" or book.Key(name) ~= book.Key(rec.name) then return end
    end
    if rec and detail:IsVisible() then showFace(rec, unit, true) end
  end)
  for _, event in ipairs({ "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED",
    "UNIT_PORTRAIT_UPDATE", "PORTRAITS_UPDATED", "UNIT_MODEL_CHANGED", "UNIT_CONNECTION",
    "SCREENSHOT_SUCCEEDED", "SCREENSHOT_FAILED" }) do
    pcall(detail.RegisterEvent, detail, event)
  end
  -- Allow the first visible frame to render, then retry briefly while a model
  -- is streaming. Late model/portrait events continue to refresh the page.
  detail:SetScript("OnShow", function()
    local elapsed, nextTry = 0, 0
    detail:SetScript("OnUpdate", function(_, dt)
      elapsed = elapsed + dt
      if elapsed >= nextTry then
        nextTry = elapsed + 0.25
        local rec = FindPage(view.detailKey)
        if rec then showFace(rec, nil, true) end
      end
      if elapsed >= 1 then detail:SetScript("OnUpdate", nil) end
    end)
  end)
  detail:SetScript("OnHide", function()
    detail:SetScript("OnUpdate", nil)
    picture.Hide()
  end)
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
    showFace(rec)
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
    if withShot and canShoot then capture() end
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
