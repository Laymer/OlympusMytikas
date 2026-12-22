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
  if def then return def.rgb, def.name, level end
  -- Keep the old number visible without treating it as a valid strike count.
  return ink.muted, UNKNOWN or "Unknown", tonumber(level) or "?"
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

-- Report pictures are local: a face captured from a live unit stays drawn in
-- its texture for this session; only identity/race/class metadata survives a
-- reload (the game gives addons no way to save the drawn face as a file, and
-- no internet access to fetch an armory portrait). Never substitute the
-- viewer's body for an unavailable player. The 2D portrait is captured first;
-- the character page's ModelScene path (actor:SetModelByUnit) replaces it
-- only once the actor reports loaded, so a blank model never covers the face.
local function ReportPortrait(parent, caption, profile)
  local host = ns.CreateFrame("Frame", nil, parent)
  local fallback = UI.CharParts.Portrait(host, 256)
  fallback:SetAllPoints()
  local cache, serial, current, currentUnit = {}, 0
  local scene, sceneKey, sceneUnit, scenePendingKey, scenePendingKind, scenePendingUnit
  local okScene, createdScene = pcall(ns.CreateFrame, "ModelScene", nil, host, "ModelSceneMixinTemplate")
  if okScene and createdScene and type(createdScene.TransitionToModelSceneID) == "function"
    and type(createdScene.GetPlayerActor) == "function" then
    scene = createdScene
    scene:SetAllPoints()
    if scene.EnableMouse then pcall(scene.EnableMouse, scene, false) end
    if scene.EnableMouseWheel then pcall(scene.EnableMouseWheel, scene, false) end
    scene:Hide()
  elseif okScene and createdScene then
    createdScene:Hide()
  end

  -- Keep the bars above both the model and the cached or fallback face.
  local bars = ns.CreateFrame("Frame", nil, host)
  bars:SetPoint("CENTER", host, "CENTER", 0, 0)
  local function Size(size)
    local face = math.floor(size * 0.90)
    host:ClearAllPoints()
    host:SetPoint("TOP", parent, "TOP", 0, -31 - (size - face) / 2)
    host:SetSize(face, face)
    bars:SetSize(size, size)
  end
  bars:SetFrameLevel(math.max(fallback:GetFrameLevel(), (scene or host):GetFrameLevel()) + 2)
  bars:EnableMouse(false)
  local art = bars:CreateTexture(nil, "OVERLAY")
  art:SetAllPoints()
  art:SetTexture("Interface\\AddOns\\Mytikas\\Media\\report-bars")

  local function Store()
    MytikasDB = MytikasDB or {}
    if type(MytikasDB.reportPortraits) ~= "table" then MytikasDB.reportPortraits = {} end
    return MytikasDB.reportPortraits
  end
  local function UnitFirstName(unit)
    if type(book.UnitName) == "function" then return book.UnitName(unit) end
    local name = ns.Try(UnitFullName, unit)
    if ns.AnySecret(name) then return nil end
    if type(name) ~= "string" or name == "" then name = ns.Try(UnitName, unit) end
    if ns.AnySecret(name) then return nil end
    return name
  end
  local function Matches(unit, key)
    if type(unit) ~= "string" or unit == "" or ns.Try(UnitIsPlayer, unit) ~= true then return false end
    local name = UnitFirstName(unit)
    return not ns.AnySecret(name) and type(name) == "string" and book.Key(name) == key
  end
  local function Candidates()
    local list = { "target", "mouseover", "focus", "player" }
    for i = 1, 4 do list[#list + 1] = "party" .. i end
    if ns.Try(IsInRaid) == true then
      for i = 1, 40 do list[#list + 1] = "raid" .. i end
    end
    ns.AppendPlateUnits(list)
    return list
  end
  local function Resolve(key, preferred)
    if Matches(preferred, key) then return preferred end
    local units = Candidates()
    for _, unit in ipairs(units) do
      if Matches(unit, key) then return unit end
    end
    -- A unit whose name the client will not give up (secret values) can still
    -- be the same player by the GUID remembered when they were seen clearly.
    local info = Store()[key]
    local guid = type(info) == "table" and info.guid or nil
    if type(guid) == "string" and guid ~= "" then
      for _, unit in ipairs(units) do
        local unitGuid = ns.Try(UnitGUID, unit)
        if not ns.AnySecret(unitGuid) and ns.Try(UnitIsPlayer, unit) == true and unitGuid == guid then
          return unit
        end
      end
    end
  end
  local function MergeIdentity(key, values)
    local info = Store()[key]
    if type(info) ~= "table" then info = {} end
    for _, field in ipairs({ "guid", "className", "classFile", "raceName", "raceFile" }) do
      local value = values[field]
      if not ns.AnySecret(value) and type(value) == "string" and value ~= "" then info[field] = value end
    end
    local sex, level = values.sex, values.level
    if not ns.AnySecret(sex) and (sex == 2 or sex == 3) then info.sex = sex end
    if not ns.AnySecret(level) and type(level) == "number" and level > 0 then info.level = level end
    if next(info) then Store()[key] = info end
    return info
  end
  local function Remember(name, preferred, identity)
    local key = book.Key(name)
    if key == "" then return end
    if type(identity) == "table" then MergeIdentity(key, identity) end
    local unit = Resolve(key, preferred)
    if not unit then return Store()[key] end
    local class, token = ns.Try(UnitClass, unit)
    local race, raceFile = ns.Try(UnitRace, unit)
    local level, sex, guid = ns.Try(UnitLevel, unit), ns.Try(UnitSex, unit), ns.Try(UnitGUID, unit)
    local info = MergeIdentity(key, { className = class, classFile = token,
      raceName = race, raceFile = raceFile, level = level, sex = sex, guid = guid })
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
    if scene then scene:Hide() end
    sceneKey, sceneUnit, scenePendingKey, scenePendingKind, scenePendingUnit = nil, nil, nil, nil, nil
  end
  local function ActorLoaded(actor)
    if actor and type(actor.IsLoaded) == "function" then
      local ok, yes = pcall(actor.IsLoaded, actor)
      return ok and yes == true
    end
    return true -- the client cannot say; LoadModel accepted the unit
  end
  local function LoadScene(key, route)
    if not scene or not ns.GameGear or type(route) ~= "table" or not route.unit then return false end
    if sceneKey == key then
      scene:Show()
      return true
    end
    local kind, unit = route.kind or "unit", route.unit
    if scenePendingKey == key and scene.actor then
      if not ActorLoaded(scene.actor) then
        scene:Hide()
        return false
      end
      kind, unit = scenePendingKind or kind, scenePendingUnit or unit
    else
      scene:Show()
      pcall(scene.TransitionToModelSceneID, scene, 596, 1, 1, true)
      local actor = ns.GameGear.PlayerActor(scene, route)
      local loaded = false
      if actor then
        scene.actor = actor
        loaded = ns.GameGear.LoadModel(actor, route)
      end
      if not loaded then
        scene:Hide()
        sceneKey, sceneUnit, scenePendingKey, scenePendingKind, scenePendingUnit = nil, nil, nil, nil, nil
        return false
      end
      if not ActorLoaded(actor) then
        scenePendingKey, scenePendingKind, scenePendingUnit = key, kind, unit
        scene:Hide()
        return false
      end
    end
    sceneKey, sceneUnit, scenePendingKey, scenePendingKind, scenePendingUnit = key, unit, nil, nil, nil
    if kind == "donor" and scene.actor and type(scene.actor.Undress) == "function" then
      pcall(scene.actor.Undress, scene.actor) -- a borrowed body: never wear the donor's clothes as theirs
    end
    local camera = type(scene.GetActiveCamera) == "function" and ns.Try(scene.GetActiveCamera, scene) or nil
    local distance = camera and ns.Try(camera.GetZoomDistance, camera) or nil
    if type(distance) == "number" and not ns.IsSecret(distance)
      and type(camera.SetZoomDistance) == "function" then
      pcall(camera.SetZoomDistance, camera, distance * 0.85)
    end
    if scene.actor and type(scene.actor.SetYaw) == "function" then
      pcall(scene.actor.SetYaw, scene.actor, -math.pi / 2)
    end
    scene:Show()
    return true
  end
  local function RaceID(file)
    local map = ns.GameGear and ns.GameGear.RACE_FILES
    if type(map) ~= "table" or type(file) ~= "string" then return nil end
    for id, name in pairs(map) do
      if name == file then return id end
    end
  end
  -- The character page's donor trick, for a report whose player is not here:
  -- any nearby player of the right sex lends the body, re-raced to theirs.
  local function LoadDonor(key, info)
    if not (scene and ns.GameGear and type(ns.GameGear.FindDonor) == "function") then return false end
    local raceID = RaceID(info.raceFile)
    if not raceID or (info.sex ~= 2 and info.sex ~= 3) then return false end
    local donor = ns.GameGear.FindDonor(info.sex)
    if not donor then return false end
    return LoadScene(key, { kind = "donor", unit = donor, race = raceID, sex = info.sex })
  end
  -- Fill what the book does not know from what the guild already knows: the
  -- roster (a member's GUID, class and level, as the character page uses for
  -- portraits without targeting), the Kill on Sight board (a killer's class,
  -- level and GUID from the death recap), and the client's cached player
  -- info for that GUID (race and sex). This gives the race/class fallback an
  -- identity even for a player never targeted here; it cannot invent a face
  -- for a player nobody has seen, and it needs a GUID from one of those
  -- sources before the client can name a race at all.
  local function Enrich(key, info, recName)
    local filled = false
    if ns.Roster and type(ns.Roster.Find) == "function" then
      local m = ns.Roster.Find(recName or key)
      if type(m) == "table" then
        if not info.classFile and type(m.classFile) == "string" and m.classFile ~= "" then
          info.classFile, filled = m.classFile, true
        end
        if not info.className and type(m.className) == "string" and m.className ~= "" then
          info.className, filled = m.className, true
        end
        if not info.level and type(m.level) == "number" and m.level > 0 then
          info.level, filled = m.level, true
        end
        if not info.guid and type(m.guid) == "string" and m.guid ~= "" then
          info.guid, filled = m.guid, true
        end
      end
    end
    local om = rawget(_G, "Mytikas")
    if om and type(om.KosList) == "function" then
      local ok, list = pcall(om.KosList)
      if ok and type(list) == "table" then
        for _, e in ipairs(list) do
          if type(e) == "table" and book.Key(e.name) == key then
            if not info.classFile and type(e.class) == "string" and e.class ~= "" then
              info.classFile, filled = e.class, true
            end
            if not info.level and type(e.level) == "number" and e.level > 0 then
              info.level, filled = e.level, true
            end
            if not info.guid and type(e.guid) == "string" and e.guid ~= "" then
              info.guid, filled = e.guid, true
            end
            break
          end
        end
      end
    end
    if type(info.guid) == "string" and info.guid ~= "" then
      local gi = rawget(_G, "GetPlayerInfoByGUID")
      if gi then
        local ok, locClass, engClass, locRace, engRace, sex, _, _, level =
          pcall(gi, info.guid)
        if ok then
          Store()[key] = info
          info = MergeIdentity(key, { className = locClass, classFile = engClass,
            raceName = locRace, raceFile = engRace, sex = sex, level = level })
        end
      end
    end
    if filled then Store()[key] = info end
    return info
  end
  local function Show(rec, preferred, refresh)
    current = rec
    local key = book.Key(rec.name)
    local info, unit = Remember(rec.name, preferred or currentUnit)
    info = Enrich(key, type(info) == "table" and info or {}, rec.name)
    unit = unit or Resolve(key, preferred)
    if sceneKey ~= key or (sceneUnit and not unit) then HideModel() end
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
    if host:IsVisible() then
      if unit then
        -- The 2D face first: SetPortraitTexture for a matched unit, with no
        -- readiness gate (the method OneForAll uses on this client). Rendering
        -- while the detail is hidden yields blank portraits, so it happens here,
        -- on the shown texture. The 3D scene only replaces it once its actor
        -- reports loaded; reloading a model on every retry kept it blank.
        entry = Texture(key)
        entry.texture:Show()
        if type(SetPortraitTexture) == "function" and not entry.ready then
          local rendered, result = pcall(SetPortraitTexture, entry.texture, unit)
          entry.ready = rendered and result ~= false
          if entry.ready then entry.unit = unit end
        end
        if LoadScene(key, { kind = "unit", unit = unit }) then
          fallback:Hide()
          if entry then entry.texture:Hide() end
          caption:SetText("Live character portrait")
          return
        end
        entry = cache[key]
        if entry and entry.ready then
          entry.texture:Show()
          fallback:Hide()
          caption:SetText("Portrait from this session")
          return
        end
        if entry then entry.texture:Hide() end
        caption:SetText("Loading portrait...")
      end
      entry = cache[key]
      if entry and entry.ready then
        entry.texture:Show()
        fallback:Hide()
        caption:SetText("Portrait from this session")
        return
      end
      -- Not here (or their own model would not load): the character page's
      -- donor trick — a nearby player's body re-raced to theirs, undressed.
      if LoadDonor(key, info) then
        fallback:Hide()
        entry = cache[key]
        if entry then entry.texture:Hide() end
        caption:SetText("Race model")
        return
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
  local function CaptureSeen(unit)
    if type(unit) ~= "string" or unit == "" or ns.Try(UnitIsPlayer, unit) ~= true then return end
    local name = UnitFirstName(unit)
    if ns.AnySecret(name) or type(name) ~= "string" or name == "" then return end
    -- Remember every seen player's identity, book entry or not: a report is
    -- often written moments after the sighting (right-click their name), and
    -- the GUID/race/class captured here is what lets the page resolve them.
    local _, found = Remember(name, unit)
    if not found then return end
    if type(book.Find) ~= "function" or not book.Find(name) then return end
    local key = book.Key(name)
    if current and book.Key(current.name) == key and host:IsVisible() then
      Show(current, found, true)
    end
  end
  host:SetScript("OnHide", HideModel)
  return { Size = Size, Remember = Remember, Show = Show, CaptureSeen = CaptureSeen,
    Hide = function() current = nil; HideModel() end, Current = function() return current end }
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
  view.AddReason:SetPoint("RIGHT", view.AddSubmit, "LEFT", -12, 0)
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
    return quips[rec.level] or ""
  end
  local function label(parent, text, x, y, colour)
    local t = W.Text(parent, "GameFontHighlightSmall", text)
    t:SetPoint("TOPLEFT", x, y)
    BlInk(t, colour or ink.muted)
    return t
  end
  local card = W.Box(detail)
  card:SetPoint("TOPLEFT", 10, -40)
  card:SetPoint("BOTTOMLEFT", 10, 10)
  local amber = { 1, 0.76, 0.22 }
  local function headline(parent, text, size, colour)
    local t = W.Text(parent, "GameFontNormal", text)
    pcall(t.SetFont, t, W.OLY_BOLD or W.HEADER_FONT, size)
    BlInk(t, colour or ink.heading)
    return t
  end
  local gallery = headline(card, "ROGUES' GALLERY", 14, amber)
  gallery:SetPoint("TOP", 0, -10)
  local caption = W.Text(card, "GameFontDisableSmall")
  local profile = headline(card, "", 14)
  local advice = W.Text(card, "GameFontHighlight")
  for _, t in ipairs({ caption, profile, advice }) do t:SetJustifyH("CENTER") end
  advice:SetWordWrap(true)
  local picture = ReportPortrait(card, caption, profile)
  local function Fit(_, width, height)
    if not width or width < 700 then width = 1080 end
    if not height or height < 250 then height = 420 end
    local size = math.floor(math.max(116, math.min(height - 168, width * 0.36, width - 710)))
    local column = math.max(244, size + 24)
    card:SetWidth(column)
    picture.Size(size)
    for _, t in ipairs({ caption, profile, advice }) do
      t:ClearAllPoints()
      t:SetWidth(column - 22)
    end
    profile:SetPoint("TOP", card, "TOP", 0, -size - 34)
    caption:SetPoint("TOP", card, "TOP", 0, -size - 54)
    advice:SetPoint("TOP", card, "TOP", 0, -size - 75)
  end
  detail:SetScript("OnSizeChanged", Fit)
  Fit(detail, detail:GetWidth(), detail:GetHeight())
  detail.PortraitCaption, detail.PortraitProfile = caption, profile
  detail.CaptureSeen = picture.CaptureSeen
  local faceKey, faceClass
  local function portrait(name, unit, identity)
    local info = picture.Remember(name, unit, identity)
    if info then faceKey, faceClass = book.Key(name), info.classFile end
  end
  local function showFace(rec, unit, refresh)
    picture.Show(rec, unit, refresh)
    advice:SetText(aside(rec))
  end
  detail:SetScript("OnEvent", function(_, event, unit)
    local rec = FindPage(view.detailKey)
    if rec and detail:IsVisible() then showFace(rec, unit, true) end
  end)
  for _, event in ipairs({ "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED",
    "UNIT_PORTRAIT_UPDATE", "PORTRAITS_UPDATED", "UNIT_MODEL_CHANGED", "UNIT_CONNECTION" }) do
    pcall(detail.RegisterEvent, detail, event)
  end
  -- Capture portraits in the background whenever a listed player is seen, so
  -- the face is already drawn when their page opens later.
  local watcher = ns.CreateFrame("Frame")
  watcher:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_TARGET_CHANGED" then
      picture.CaptureSeen("target")
      picture.CaptureSeen("mouseover")
      picture.CaptureSeen("focus")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
      picture.CaptureSeen("mouseover")
    elseif event == "GROUP_ROSTER_UPDATE" then
      for i = 1, 4 do picture.CaptureSeen("party" .. i) end
      if ns.Try(IsInRaid) == true then
        for i = 1, 40 do picture.CaptureSeen("raid" .. i) end
      end
    elseif type(unit) == "string" and unit ~= "" then
      picture.CaptureSeen(unit)
    end
  end)
  for _, event in ipairs({ "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED",
    "UNIT_PORTRAIT_UPDATE", "GROUP_ROSTER_UPDATE" }) do
    pcall(watcher.RegisterEvent, watcher, event)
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
      if elapsed >= 3 then detail:SetScript("OnUpdate", nil) end
    end)
  end)
  detail:SetScript("OnHide", function()
    detail:SetScript("OnUpdate", nil)
    picture.Hide()
  end)
  -- The clerk's record and the silly sentences are deliberately separate.
  local sentences = {
    "Count every grain of sand in Tanaris. Twice.",
    "Escort the slowest NPC in Azeroth back to where they started.",
    "Spend a week explaining to mages why the portal goes to Darnassus.",
    "Return every stolen candle to its rightful kobold.",
    "Walk to the dungeon and summon the warlock.",
    "Teach a murloc to pronounce the raid leader's name.",
    "Polish forty pairs of raid boots. The tauren brought spares.",
    "Fish up the guild bank's missing gold. No bait provided.",
    "Apologise to every mob in the last accidental pull.",
    "Stand in the fire until the healer says the lesson is over.",
  }
  local sentenceIndex = 1
  local file = ns.CreateFrame("Frame", nil, detail)
  file:SetPoint("TOPLEFT", card, "TOPRIGHT", 12, 0)
  file:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -10, 68)
  detail.Meta = label(detail, "", 90, -14)
  detail.Meta:SetPoint("RIGHT", detail, "RIGHT", -14, 0)
  detail.Meta:SetJustifyH("RIGHT")
  detail.Meta:SetWordWrap(false)
  detail.Name = headline(file, "", 20)
  detail.Name:SetPoint("TOPLEFT", 2, -2)
  detail.Name:SetPoint("RIGHT", file, "RIGHT", -205, 0)
  detail.Name:SetWordWrap(false)
  detail.Level = headline(file, "", 13)
  detail.Level:SetPoint("TOPRIGHT", -2, -1)
  local strikes = {}
  for i = 1, 5 do
    local segment = file:CreateTexture(nil, "ARTWORK")
    segment:SetSize(30, 6)
    segment:SetPoint("TOPRIGHT", file, "TOPRIGHT", -2 - (5 - i) * 34, -21)
    strikes[i] = segment
  end
  local charge = W.Box(file)
  charge:SetPoint("TOPLEFT", 0, -37)
  charge:SetPoint("RIGHT", file, "RIGHT")
  charge:SetHeight(93)
  headline(charge, "THE CHARGE", 13, amber):SetPoint("TOPLEFT", 14, -10)
  detail.Reason = W.Text(charge, "GameFontHighlight")
  detail.Reason:SetPoint("TOPLEFT", 14, -31)
  detail.Reason:SetPoint("RIGHT", charge, "RIGHT", -14, 0)
  detail.Reason:SetWordWrap(true)
  local ruling = W.Box(file)
  ruling:SetPoint("TOPLEFT", charge, "BOTTOMLEFT", 0, -8)
  ruling:SetPoint("RIGHT", file, "RIGHT")
  ruling:SetHeight(68)
  local dice = ruling:CreateTexture(nil, "ARTWORK")
  dice:SetTexture("Interface\\Buttons\\UI-GroupLoot-Dice-Up")
  dice:SetSize(40, 40)
  dice:SetPoint("LEFT", 10, 0)
  headline(ruling, "THE SENTENCE  /  JUST FOR LAUGHS", 12, amber):SetPoint("TOPLEFT", 58, -9)
  detail.Sentence = W.Text(ruling, "GameFontHighlight")
  detail.Sentence:SetPoint("TOPLEFT", 58, -28)
  detail.Sentence:SetPoint("RIGHT", ruling, "RIGHT", -137, 0)
  detail.Sentence:SetWordWrap(true)
  detail.Reroll = W.Button(ruling, "Roll again", function()
    sentenceIndex = sentenceIndex % #sentences + 1
    detail.Sentence:SetText(sentences[sentenceIndex])
  end, 110)
  detail.Reroll:SetPoint("RIGHT", -12, 0)
  detail.Witnesses = headline(file, "", 13)
  detail.Witnesses:SetPoint("TOPLEFT", ruling, "BOTTOMLEFT", 2, -12)
  detail.Notes = W.ScrollList(file, 56, function(row)
    row.Text = W.Text(row, "GameFontHighlight")
    row.Text:SetPoint("LEFT", 0, 0)
    row.Text:SetPoint("RIGHT", -4, 0)
    row.Text:SetWordWrap(true)
    BlInk(row.Text, ink.muted)
  end, function(row, text) row.Text:SetText(text) end)
  detail.Notes:SetPoint("TOPLEFT", ruling, "BOTTOMLEFT", 2, -30)
  detail.Notes:SetPoint("BOTTOMRIGHT", file, "BOTTOMRIGHT", -18, 0)
  local silence = W.Text(file, "GameFontHighlight", "All witnesses rolled Greed. Nobody rolled Speak.")
  silence:SetPoint("CENTER", detail.Notes, "CENTER", 0, 0)
  BlInk(silence, ink.muted)
  detail.NoteBox = W.EditBox(detail, 300)
  detail.NoteBox:SetPoint("BOTTOMLEFT", file, "BOTTOMLEFT", 0, -30)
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
  detail.Delete = W.Button(detail, "Delete entry", function()
    local rec = FindPage(view.detailKey)
    if not rec then return end
    UI.Confirm("Delete " .. rec.name .. " from the book? This removes the report and older copies for everyone. Newer reports stay.",
      { run = function()
          if FindPage(rec.name) == rec and book.Forgive(rec.name) then view:CloseDetail() end
          view:Refresh()
        end }, "Delete entry", true)
  end, 108, { small = true })
  detail.Delete:SetPoint("BOTTOMRIGHT", -8, 8)
  local function ChangeLevel(delta)
    local rec = FindPage(view.detailKey)
    if rec and book.Levels[rec.level] then
      book.SetLevel(rec.name, rec.level + delta)
      view:Refresh()
    end
  end
  detail.Up = W.Button(detail, "+ Level", function() ChangeLevel(1) end, 80, { small = true })
  detail.Up:SetPoint("RIGHT", detail.Delete, "LEFT", -6, 0)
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
      local seed = 0
      for i = 1, #rec.name do seed = seed + rec.name:byte(i) end
      sentenceIndex = seed % #sentences + 1
      d.Sentence:SetText(sentences[sentenceIndex])
      d.NoteBox:SetText("")
      d.Notes:SetVerticalScroll(0)
    end
    book.State.selected = book.Key(rec.name)
    self.detailKey = rec.name
    local pin = OnOurKosBoard(rec.name) and KOS_PIN or ""
    d.Name:SetText(pin .. DisplayName(rec))
    local rgb, lname, number = LevelLook(rec.level)
    local known = book.Levels[rec.level] ~= nil
    d.Up:SetEnabled(known and rec.level < 5)
    d.Down:SetEnabled(known and rec.level > 1)
    d.Level:SetText(number .. "/5  -  " .. lname)
    for i, mark in ipairs(strikes) do
      local active = known and i <= rec.level
      local c = active and rgb or ink.hair
      mark:SetColorTexture(c[1], c[2], c[3], active and 1 or 0.4)
    end
    d.Level:SetTextColor(rgb[1], rgb[2], rgb[3])
    d.Reason:SetText(rec.reason ~= "" and rec.reason or "no reason given")
    local meta = {}
    if rec.by and rec.by ~= "" then meta[#meta + 1] = "Added by " .. rec.by end
    if rec.date ~= "" then meta[#meta + 1] = rec.date end
    if rec.where ~= "" then meta[#meta + 1] = rec.where end
    local notes = type(rec.notes) == "table" and rec.notes or {}
    d.Meta:SetText(table.concat(meta, "   /   "))
    d.Witnesses:SetText("WITNESS LOG   /   " .. #notes .. (#notes == 1 and " entry" or " entries"))
    local lines = {}
    silence:SetShown(#notes == 0)
    if #notes > 0 then
      for i = #notes, 1, -1 do
        local note = notes[i]
        local sec = tonumber(note.ts)
        local stamp = sec and sec > 0 and sec < 1e10 and ns.Try(date, "%d %b %Y, %H:%M", math.floor(sec))
        local author = note.by and note.by ~= "" and note.by or "Anonymous"
        lines[#lines + 1] = author .. (stamp and "   /   " .. stamp or "") .. "\n" .. note.text
      end
    end
    d.Notes:SetItems(lines)
    d.Notes:SetShown(#notes > 0)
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
      if rec.reason and rec.reason ~= "" then GameTooltip:AddLine(rec.reason, 1, 1, 1, true) end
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
    local rgb, lname, number = LevelLook(rec.level)
    c.level:SetText(number .. " - " .. lname)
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
    portrait(name, (type(fields.unit) == "string" and fields.unit ~= "") and fields.unit or "target", fields.portrait)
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

  function view:Submit()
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
function UI.BlacklistAdd(name, fields)
  local seen
  if not name or name == "" then
    local unit = "target"
    if ns.Try(rawget(_G, "UnitIsPlayer"), unit) then
      name = type(book.UnitName) == "function" and book.UnitName(unit)
        or ns.Names.FromUnit(ns.Try(UnitName, unit))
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
  if view then view:OpenAdd(name ~= "" and name or nil, seen, nil, nil, fields) end
end

UI.RegisterTab("blacklist", 10, "Dickheads", Build)
