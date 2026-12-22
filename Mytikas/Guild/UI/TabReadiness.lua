-- Raid Readiness tab: the guild's members with their score for The Barrow Deeps on the left, the selected
-- member (the own character at first) with what the score is made of on the right. Scores: Core/RaidReadiness.lua,
-- Game/RaidReadiness.lua. Nothing here sends anything or changes anything for others; the score is information
-- only, no list or invitation uses it.
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI
local RR, DATA = ns.RaidReadiness, ns.RaidProfiles

local LIST_W, ROW = 504, 20
local NAME_X, SPEC_X, SCORE_X, LABEL_X, AGE_X = 8, 129, 238, 302, 414
local LEFT_W = 310
local COLORS = { { 0.72, 0.72, 0.72 }, { 0.35, 0.75, 0.95 }, { 0.35, 0.85, 0.4 }, { 0.78, 0.5, 0.95 } }
local OPEN = { 0.95, 0.75, 0.3 } -- a score that is not certain
local STATUS = { sparse = "RR_SPARSE", nodata = "RR_NODATA", level = "RR_LEVEL", loading = "RR_LOADING" }
local SLOT_NAMES = {
  [1] = { "HEADSLOT", "Head" }, [2] = { "NECKSLOT", "Neck" }, [3] = { "SHOULDERSLOT", "Shoulder" },
  [15] = { "BACKSLOT", "Back" }, [5] = { "CHESTSLOT", "Chest" }, [9] = { "WRISTSLOT", "Wrist" },
  [10] = { "HANDSSLOT", "Hands" }, [6] = { "WAISTSLOT", "Waist" }, [7] = { "LEGSSLOT", "Legs" }, [8] = { "FEETSLOT", "Feet" },
  [11] = { "FINGER0SLOT", "Finger" }, [12] = { "FINGER1SLOT", "Finger" }, [13] = { "TRINKET0SLOT", "Trinket" },
  [14] = { "TRINKET1SLOT", "Trinket" }, [16] = { "MAINHANDSLOT", "Main Hand" }, [17] = { "SECONDARYHANDSLOT", "Off Hand" },
  [18] = { "RANGEDSLOT", "Ranged" },
}

local function SlotName(slot)
  local text = rawget(_G, SLOT_NAMES[slot][1])
  return type(text) == "string" and text or SLOT_NAMES[slot][2]
end

local function Hex(c) return ("|cff%02x%02x%02x"):format(c[1] * 255, c[2] * 255, c[3] * 255) end
local function Ink(label, slot) label:SetTextColor(W.InkRGB(slot)) end

-- "Protection", "Feral Combat (bear)": the talent tree's name in the client's language
local function ProfileName(name)
  local L, p = ns.L, DATA.profiles[name]
  local text = ns.GameTalents.TreeName(p.class, p.tree) or L.TALENT_TREE:format(p.tree)
  if name == "DRUID_CAT" then return L.RR_CAT:format(text) elseif name == "DRUID_BEAR" then return L.RR_BEAR:format(text) end
  return text
end

local function AgeText(age)
  local L = ns.L
  if not age then return L.RR_AGE_UNKNOWN end
  local days = math.floor(age / 86400)
  return days < 1 and L.TODAY or L.DAYS_AGO:format(days)
end

local function SourceText(src)
  local L = ns.L
  if src == "self" then return L.SRC_SELF elseif src == "seen" then return L.RR_SRC_SEEN elseif src == "api" then return "Battle.net" end
  return L.SRC_RELAY
end

-- What a list row says about an entry: score text (a range while slots are not known), label text, color
local function Summary(entry)
  local L = ns.L
  if not entry then return "", L.RR_LOADING, OPEN end
  if entry.status ~= "score" and entry.status ~= "range" then return "–", L[STATUS[entry.status]], COLORS[1] end
  local r = entry.r
  local low, high = RR.Shown(r.low), RR.Shown(r.high)
  local text = low == high and tostring(low) or ("%d-%d"):format(low, high)
  if entry.status == "range" then return text, L.RR_RANGE, OPEN end
  return text, L["RR_LABEL_" .. r.label], COLORS[r.label]
end

-- Filters ---------------------------------------------------------------------------------------------------

local function StatusKey(entry)
  if not entry then return nil end
  return entry.status == "score" and entry.r.label or entry.status == "range" and "range" or "none"
end

-- The entries shown: members of the list that pass the filter, sorted
local function Collect(view, entries)
  local query, out = ns.Search.Normalize(view.query), {}
  for _, m in ipairs(ns.Roster.Members()) do
    local entry = entries[m]
    local keep = not view.class or m.classFile == view.class
    if keep and query ~= "" then keep = ns.Names.Lower(ns.DisplayName(m.name) or ""):find(query, 1, true) ~= nil end
    if keep and view.role then keep = entry ~= nil and entry.r ~= nil and DATA.profiles[entry.r.profile].role == view.role end
    if keep and view.status then keep = StatusKey(entry) == view.status end
    if keep then
      local known = entry and (entry.status == "score" or entry.status == "range")
      out[#out + 1] = { m = m, entry = entry, name = ns.Names.Lower(ns.DisplayName(m.name) or ""), score = known and entry.r.low or -1,
        age = entry and entry.age or math.huge }
    end
  end
  local sort = view.sort
  table.sort(out, function(a, b)
    if sort == "score" and a.score ~= b.score then return a.score > b.score end
    if sort == "age" and a.age ~= b.age then return a.age < b.age end
    if a.name ~= b.name then return a.name < b.name end
    return a.m.key < b.m.key
  end)
  return out
end

-- Texts of the detail page ----------------------------------------------------------------------------------

local function ItemName(view, id)
  local info, gone = ns.GameGear.ItemInfo(id, ns.GameReadiness.RequestGate(view.member))
  if info then return info.name end
  if gone then return ns.L.RR_GONE:format(id) end
  view.waiting = true
  return ns.L.RR_ITEM_LOADING
end

local function StepText(view, step)
  local L = ns.L
  if step.kind == "enchant" then
    local name, pending = ns.GameGear.EnchantText(step.id, step.enchant, ns.GameReadiness.RequestGate(view.member))
    if pending then view.waiting = true end
    return L.RR_STEP_ENCHANT:format(SlotName(step.slot), name or L.RR_ENCHANT_BETTER)
  end
  local text = ItemName(view, step.id)
  if step.with then text = text .. " + " .. ItemName(view, step.with) end
  return L.RR_STEP_ITEM:format(SlotName(step.slot), text)
end

-- Why the score is what it is, in the order it is worked out
local function Explain(entry)
  local L, r, lines = ns.L, entry.r, {}
  local p = DATA.profiles[r.profile]
  local below = 0
  for i, a in ipairs(p.anchors) do if r.points >= a then below = i end end
  if below == #p.anchors then
    lines[1] = L.RR_WHY_TOP:format(r.points, ProfileName(r.profile), p.anchors[below])
  else
    lines[1] = L.RR_WHY_GEAR:format(r.points, ProfileName(r.profile), r.gear, L["RR_REF_" .. below], p.anchors[below] or 0,
      L["RR_REF_" .. below + 1], p.anchors[below + 1])
  end
  if p.tank then
    local swings, facts = RR.Survival(p.tank, r.x, entry.input.anticipation)
    lines[#lines + 1] = L.RR_WHY_TANK:format(swings, facts.health, facts.armor, facts.defense)
  end
  lines[#lines + 1] = (r.limited and L.RR_WHY_LIMIT or L.RR_WHY_FREE):format(r.limit)
  if #r.unknown > 0 then
    lines[#lines + 1] = L.RR_UNKNOWN
    lines[#lines + 1] = r.minimum and L.RR_MINIMUM:format(RR.Shown(r.low))
      or L.RR_WHY_RANGE:format(#r.unknown, RR.Shown(r.low), RR.Shown(r.high))
  end
  lines[#lines + 1] = L.RR_WHY_CUTS:format(unpack(RR.CUTS))
  local resist = {}
  for i, stat in ipairs(RR.RESISTANCES) do
    local name = rawget(_G, "RESISTANCE" .. ({ 6, 2, 4, 3, 5 })[i] .. "_NAME")
    if r.x[stat] > 0 then resist[#resist + 1] = (type(name) == "string" and name or stat:sub(2)) .. " " .. r.x[stat] end
  end
  if #resist > 0 then lines[#lines + 1] = L.RR_WHY_RESIST:format(table.concat(resist, ", ")) end
  return lines
end

local function Gaps(entry, detail)
  local L, lines, bySort = ns.L, {}, {}
  for _, gap in ipairs(detail.gaps) do
    if gap.slot and gap.code ~= "shield" then
      if not bySort[gap.code] then
        bySort[gap.code] = {}
        lines[#lines + 1] = gap.code
      end
      table.insert(bySort[gap.code], SlotName(gap.slot))
    else
      lines[#lines + 1] = L["RR_GAP_" .. gap.code]:format(math.floor(gap.have or 0), math.floor(gap.want or 0))
    end
  end
  for i, line in ipairs(lines) do
    if bySort[line] then lines[i] = L["RR_GAP_" .. line]:format(table.concat(bySort[line], ", ")) end
  end
  if entry.unscored and #entry.unscored > 0 then
    local names = {}
    for i, piece in ipairs(entry.unscored) do names[i] = SlotName(piece.slot) end
    lines[#lines + 1] = L.RR_GAP_effect:format(table.concat(names, ", "))
  end
  return lines
end

local function Reasons(entry)
  local lines = {}
  for _, reason in ipairs(entry.why or {}) do lines[#lines + 1] = ns.L["RR_CONF_" .. reason.code]:format(reason.value or 0) end
  return lines
end

local function Section(out, title, lines)
  if #lines == 0 then return end
  local hr, hg, hb = W.InkRGB("heading")
  out[#out + 1] = Hex({ hr, hg, hb }) .. title .. "|r\n" .. table.concat(lines, "\n")
end

-- The tab ---------------------------------------------------------------------------------------------------

local function Build(panel)
  local L = ns.L
  local Game = ns.GameReadiness
  Game.panel = panel
  local page = W.Page(panel)
  local view = { query = "", sort = "score" }

  -- toolbar: search, the three filters, the order; the own character on the right
  local search = W.EditBox(page.Bar, 150)
  search.Hint = W.Text(search, "GameFontDisableSmall", L.RR_SEARCH)
  search.Hint:SetPoint("LEFT", 6, 0)
  search:SetScript("OnTextChanged", function(self)
    view.query = ns.Anon.on and "" or self:GetText() or ""
    self.Hint:SetShown(view.query == "")
    view:Refresh()
  end)
  search:SetScript("OnEscapePressed", function(self)
    self:SetText("")
    self:ClearFocus()
  end)
  page:Left(search)
  view.Search = search

  local function Filter(field, all, options)
    local button
    button = W.MenuButton(page.Bar, all, function()
      local items = {}
      local function Add(text, value)
        items[#items + 1] = { text = text, checked = view[field] == value, onClick = function()
          view[field] = value
          button:SetText(text)
          view:Refresh()
        end }
      end
      Add(all, nil)
      for _, option in ipairs(options()) do Add(option[2], option[1]) end
      return items
    end, 90, 150)
    page:Left(button)
    return button
  end
  view.ClassFilter = Filter("class", L.RR_ALL_CLASSES, function()
    local list, seen = {}, {}
    for _, m in ipairs(ns.Roster.Members()) do
      if m.classFile and not seen[m.classFile] and #RR.Profiles(m.classFile) > 0 then
        seen[m.classFile] = true
        list[#list + 1] = { m.classFile, (LOCALIZED_CLASS_NAMES_MALE or {})[m.classFile] or m.className or m.classFile }
      end
    end
    table.sort(list, function(a, b) return a[2] < b[2] end)
    return list
  end)
  view.RoleFilter = Filter("role", L.RR_ALL_ROLES, function()
    return { { "tank", L.RR_TANK }, { "heal", L.RR_HEAL }, { "dps", L.RR_DPS } }
  end)
  view.StatusFilter = Filter("status", L.RR_ALL_STATUS, function()
    return { { 4, L.RR_LABEL_4 }, { 3, L.RR_LABEL_3 }, { 2, L.RR_LABEL_2 }, { 1, L.RR_LABEL_1 }, { "range", L.RR_RANGE },
      { "none", L.RR_NO_SCORE } }
  end)
  view.Sort = W.Segmented(page.Bar, { { value = "score", text = L.RR_SORT_SCORE }, { value = "name", text = L.RR_SORT_NAME },
    { value = "age", text = L.RR_SORT_AGE } }, function(value)
    view.sort = value
    view:Refresh()
  end)
  view.Sort:SetValue(view.sort)
  page:Left(view.Sort, 12)
  view.Mine = W.Button(page.Bar, L.RR_ME, function()
    view.key = nil
    view:Refresh()
  end, 90, { small = true })
  page:Right(view.Mine)

  -- the members -----------------------------------------------------------------------------------------------
  local box = W.Box(page.Body)
  box:SetPoint("TOPLEFT", 0, 0)
  box:SetPoint("BOTTOMLEFT", 0, 0)
  box:SetWidth(LIST_W)
  view.Count = W.Text(box, "GameFontDisableSmall")
  view.Count:SetPoint("TOPLEFT", 12, -8)
  view.Count:SetPoint("RIGHT", -12, 0)
  view.Count:SetWordWrap(false)
  view.List = W.ScrollList(box, ROW, function(row)
    row:EnableMouse(true)
    row.Selected = row:CreateTexture(nil, "BACKGROUND")
    row.Selected:SetAllPoints()
    row.Selected:SetColorTexture(0.620, 0.650, 0.690, 0.18)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(0.620, 0.650, 0.690, 0.08)
    local function Cell(x, width, right)
      local text = W.Text(row, "GameFontHighlightSmall")
      text:SetPoint("LEFT", x, 0)
      text:SetWidth(width)
      text:SetWordWrap(false)
      if right then text:SetJustifyH("RIGHT") end
      return text
    end
    row.Name = Cell(NAME_X, SPEC_X - NAME_X - 6)
    row.Spec = Cell(SPEC_X, SCORE_X - SPEC_X - 6)
    row.Score = Cell(SCORE_X, LABEL_X - SCORE_X - 6, true)
    row.Label = Cell(LABEL_X, AGE_X - LABEL_X - 6)
    row.Age = Cell(AGE_X, LIST_W - AGE_X - 34)
    row:SetScript("OnEnter", function(self)
      if not self.item or not Game.Active() then return end
      local m = self.item.m
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(W.ClassName(m.name, m.classFile))
      GameTooltip:AddLine(L.RR_CLICK, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnMouseUp", function(self, button)
      if not self.item or not Game.Active() then return end
      local m = self.item.m
      if ns.Roster.Find(m.name) ~= m then return end
      if button == "RightButton" then UI.MemberMenu(m, self) return end
      if IsShiftKeyDown() then UI.Whisper(m.fullName or m.name) return end
      view.key = m.key
      view:Refresh()
    end)
  end, function(row, item)
    row.item = item
    local m, entry = item.m, item.entry
    -- a row in view is worked out at once; the rest follows a few at a time
    if not entry and ns.Try(rawget(_G, "InCombatLockdown")) ~= true then
      entry = Game.Get(m)
      item.entry = entry
    end
    local score, label, color = Summary(entry)
    row.Selected:SetShown(m.key == view.shown)
    row.Name:SetText(W.ClassName(m.name, m.classFile))
    row.Name:SetAlpha(m.online and 1 or 0.7)
    row.Spec:SetText(entry and entry.r and ProfileName(entry.r.profile) or "")
    row.Score:SetText(score)
    row.Label:SetText(label)
    row.Score:SetTextColor(color[1], color[2], color[3])
    row.Label:SetTextColor(color[1], color[2], color[3])
    row.Age:SetText(entry and entry.r and AgeText(entry.age) or "")
    Ink(row.Spec, "muted")
    Ink(row.Age, "soft")
  end)
  view.List:Place(4, -24, -4, 4)
  view.Empty = W.Text(box, "GameFontDisable", L.RR_EMPTY)
  view.Empty:SetPoint("TOPLEFT", 14, -34)
  view.Empty:SetPoint("RIGHT", -14, 0)

  -- the selected member -----------------------------------------------------------------------------------------
  local detail = W.Box(page.Body)
  detail:SetPoint("TOPLEFT", box, "TOPRIGHT", W.GAP, 0)
  detail:SetPoint("BOTTOMRIGHT", 0, 0)
  view.Message = W.Text(detail, "GameFontDisable")
  view.Message:SetPoint("TOPLEFT", 14, -80)
  view.Message:SetPoint("RIGHT", -14, 0)
  local function Line(template, y, width)
    local text = W.Text(detail, template)
    text:SetPoint("TOPLEFT", 14, y)
    text:SetWidth(width or LEFT_W)
    text:SetWordWrap(false)
    return text
  end
  view.Name = Line("GameFontNormalLarge", -10)
  view.Who = Line("GameFontHighlightSmall", -32)
  view.Raid = Line("GameFontDisableSmall", -47)
  view.Score = W.Heading(detail, "", 30, 1)
  view.Score:SetPoint("TOPLEFT", 14, -66)
  view.Score.Divider:Hide()
  view.Label = W.Text(detail, "GameFontNormalLarge")
  view.Label:SetPoint("LEFT", view.Score, "RIGHT", 12, 0)
  view.Label:SetWidth(170)
  view.Label:SetWordWrap(false)
  -- the scale, with marks where the labels change
  local bar = ns.CreateFrame("Frame", nil, detail)
  bar:SetPoint("TOPLEFT", 14, -102)
  bar:SetSize(LEFT_W, 8)
  bar.Track = bar:CreateTexture(nil, "BACKGROUND")
  bar.Track:SetAllPoints()
  bar.Track:SetColorTexture(0, 0, 0, 0.75)
  bar.High = bar:CreateTexture(nil, "BORDER")
  bar.Low = bar:CreateTexture(nil, "ARTWORK")
  for _, part in ipairs({ bar.High, bar.Low }) do
    part:SetPoint("TOPLEFT")
    part:SetPoint("BOTTOMLEFT")
  end
  for _, cut in ipairs(RR.CUTS) do
    local tick = bar:CreateTexture(nil, "OVERLAY")
    tick:SetSize(1, 12)
    tick:SetPoint("LEFT", LEFT_W * cut / 100, 0)
    tick:SetColorTexture(1, 1, 1, 0.45)
  end
  view.Bar = bar
  view.Trust = Line("GameFontHighlightSmall", -116)
  view.Data = Line("GameFontDisableSmall", -131)
  view.Role = W.MenuButton(detail, L.RR_ROLE_AUTO, function()
    local m, items = view.member, {}
    if not m then return items end
    local chosen = Game.Role(m)
    local function Add(text, profile)
      items[#items + 1] = { text = text, checked = chosen == profile, onClick = function()
        if Game.SetRole(m, profile) then view:Refresh() end
      end }
    end
    Add(L.RR_ROLE_AUTO, nil)
    for _, name in ipairs(RR.Profiles(m.classFile)) do Add(ProfileName(name), name) end
    return items
  end, 150, 200)
  view.Role:SetPoint("TOPLEFT", 14, -148)
  W.Tooltip(view.Role, L.RR_ROLE, L.RR_ROLE_TIP)
  view.Open = W.Button(detail, L.RR_OPEN, function()
    if view.member and Game.Active() and ns.Roster.Find(view.member.name) == view.member then UI.ShowMember(view.member) end
  end, 90, { small = true })
  view.Open:SetPoint("LEFT", view.Role, "RIGHT", 6, 0)
  view.BarsTitle = Line("GameFontNormalSmall", -178)
  view.BarsTitle:SetText(L.RR_BARS)
  view.Bars = {}
  for i = 1, 5 do
    local row = W.BarRow(detail, 100)
    row:SetPoint("TOPLEFT", 14, -178 - i * 17)
    row:SetWidth(LEFT_W)
    row.Count:SetWidth(44)
    view.Bars[i] = row
  end
  view.StepsTitle = Line("GameFontNormalSmall", -288)
  view.StepsTitle:SetText(L.RR_NEXT)
  view.Steps = {}
  for i = 1, RR.TOP do
    local row = ns.CreateFrame("Frame", nil, detail)
    row:SetPoint("TOPLEFT", 14, -288 - i * 19)
    row:SetSize(LEFT_W, 18)
    row:EnableMouse(true)
    row.Gain = W.Text(row, "GameFontHighlightSmall")
    row.Gain:SetPoint("LEFT", 0, 0)
    row.Gain:SetWidth(36)
    row.Gain:SetTextColor(COLORS[3][1], COLORS[3][2], COLORS[3][3])
    row.Text = W.Text(row, "GameFontHighlightSmall")
    row.Text:SetPoint("LEFT", 40, 0)
    row.Text:SetPoint("RIGHT", 0, 0)
    row.Text:SetWordWrap(false)
    row:SetScript("OnEnter", function(self)
      if not self.id or not Game.Active() or ns.GameGear.IsGone(self.id) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      ns.Try(GameTooltip.SetHyperlink, GameTooltip, self.link)
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    view.Steps[i] = row
  end
  view.NoSteps = W.Text(detail, "GameFontDisableSmall", L.RR_NOTHING)
  view.NoSteps:SetPoint("TOPLEFT", 14, -306)
  view.NoSteps:SetWidth(LEFT_W)

  -- the explanation, scrolling
  local scroll = ns.CreateFrame("ScrollFrame", nil, detail, "UIPanelScrollFrameTemplate")
  W.StyleScroll(scroll, 8)
  scroll:SetPoint("TOPLEFT", LEFT_W + 34, -10)
  scroll:SetPoint("BOTTOMRIGHT", -26, 10)
  local content = ns.CreateFrame("Frame", nil, scroll)
  content:SetSize(1, 1)
  scroll:SetScrollChild(content)
  view.Text = W.Text(content, "GameFontHighlightSmall")
  view.Text:SetPoint("TOPLEFT", 0, 0)
  view.Text:SetWordWrap(true)
  if view.Text.SetSpacing then view.Text:SetSpacing(3) end
  local function Fit(width)
    width = math.max(60, width or scroll:GetWidth() or 60)
    content:SetWidth(width)
    view.Text:SetWidth(width)
    content:SetHeight(math.max(1, (view.Text:GetStringHeight() or 0) + 8))
  end
  scroll:SetScript("OnSizeChanged", function(_, width) Fit(width) end)
  view.Scroll = scroll

  local parts = { view.Score, view.Label, view.Bar, view.Trust, view.Data, view.BarsTitle, view.StepsTitle, view.NoSteps, view.Scroll }

  function view:Clear()
    self.member, self.key, self.shown, self.waiting = nil, nil, nil, nil
    W.CloseMenu()
    self.List:SetItems({})
    for _, row in pairs(self.List.rows) do
      row.item = nil
      for _, cell in ipairs({ row.Name, row.Spec, row.Score, row.Label, row.Age }) do cell:SetText("") end
    end
    for _, part in ipairs(parts) do part:Hide() end
    for _, row in ipairs(self.Bars) do row:Hide() end
    for _, row in ipairs(self.Steps) do row:Hide() end
    self.Name:SetText("")
    self.Who:SetText("")
    self.Raid:SetText("")
    self.Text:SetText("")
    self.Role:Hide()
    self.Open:Hide()
    self.Message:Hide()
    self.Count:SetText("")
    self.Empty:SetText(Game.Supported() and L.RR_EMPTY or L.RR_UNSUPPORTED)
    self.Empty:Show()
    self.Search:SetShown(not ns.Anon.on)
    self.query = ""
    self.clearing = true
    if (self.Search:GetText() or "") ~= "" then self.Search:SetText("") end
    self.clearing = nil
  end

  function view:RenderDetail()
    if not Game.Active() then return end
    local me = ns.Roster.Me()
    local m
    for _, member in ipairs(ns.Roster.Members()) do
      if self.key and member.key == self.key then m = member break end
    end
    m = m or me
    self.member, self.shown, self.waiting = m, m and m.key, false
    local entry = m and Game.Get(m, true) or nil
    local r = entry and entry.r
    self.Name:SetText(m and W.ClassName(m.name, m.classFile) or "")
    self.Who:SetText(m and L.LEVEL_CLASS:format(m.level or 0, m.className or "") .. (r and L.SEP .. ProfileName(r.profile)
      .. " (" .. L["RR_" .. DATA.profiles[r.profile].role:upper()] .. ")" or "") or "")
    self.Raid:SetText(L.RR_RAID:format(DATA.size))
    self.Role:SetShown(m ~= nil and Game.CanSetRole(m) and #RR.Profiles(m.classFile) > 1 and (m.level or 0) >= DATA.level)
    local chosen = m and entry and entry.basis == "chosen" and r and r.profile
    self.Role:SetText(chosen and L.RR_ROLE_SET:format(ProfileName(chosen)) or L.RR_ROLE_AUTO)
    self.Open:SetShown(m ~= nil)
    local shown = r ~= nil and r.enough
    for _, part in ipairs(parts) do part:SetShown(shown) end
    self.Message:SetShown(not shown)
    for _, row in ipairs(self.Bars) do row:Hide() end
    for _, row in ipairs(self.Steps) do row:Hide() end
    if not shown then
      self.Message:SetText(not m and L.RR_SELECT or not entry and L.RR_UNSUPPORTED
        or L["RR_ABOUT_" .. (entry.status == "range" and "sparse" or entry.status)])
      return
    end
    local found = Game.Detail(entry)
    if not found then return end
    local score, label, color = Summary(entry)
    self.Score:SetText(score)
    self.Score:SetTextColor(color[1], color[2], color[3])
    self.Label:SetText(label)
    self.Label:SetTextColor(color[1], color[2], color[3])
    bar.Low:SetWidth(math.max(1, LEFT_W * r.low / 100))
    bar.Low:SetColorTexture(color[1], color[2], color[3], 0.9)
    bar.High:SetWidth(math.max(1, LEFT_W * r.high / 100))
    bar.High:SetColorTexture(color[1], color[2], color[3], 0.35)
    self.Trust:SetText(L.RR_TRUST:format(L["RR_TRUST_" .. entry.confidence], entry.known + #r.empty, entry.slots))
    self.Data:SetText(L.RR_DATA:format(AgeText(entry.age), SourceText(entry.src)))
    for i, c in ipairs(found.categories) do
      local row = self.Bars[i]
      if row then
        local percent = math.max(0, math.floor(c.percent + 0.5))
        row:SetData(L["RR_BAR_" .. c.key], math.min(percent, 100), 100)
        row.Count:SetText(percent .. "%")
        row:Show()
      end
    end
    for i, step in ipairs(found.improvements) do
      local row = self.Steps[i]
      row.id = step.id
      local item = step.key and DATA.items[step.key]
      local stored = step.stored or {}
      row.link = ns.Gear.ItemString({ id = step.id, e = step.enchant or 0, s = stored.s or item and item.suffix or 0,
        u = stored.u, b = stored.b })
      row.Gain:SetText(("+%.1f"):format(step.gain))
      row.Text:SetText(StepText(self, step))
      row:Show()
    end
    self.NoSteps:SetText(#r.unknown > 0 and L.RR_PARTIAL or L.RR_NOTHING)
    self.NoSteps:SetShown(#found.improvements == 0)
    local out = {}
    Section(out, L.RR_WHY, Explain(entry))
    Section(out, L.RR_GAPS, Gaps(entry, found))
    Section(out, L.RR_TRUST_WHY:format(L["RR_TRUST_" .. entry.confidence]), Reasons(entry))
    Section(out, L.RR_ABOUT, { L.RR_NOTE, L.RR_MODEL:format(DATA.date, DATA.commit), L.RR_CREDIT })
    self.Text:SetText(table.concat(out, "\n\n"))
    Fit()
  end

  function view:Refresh(event)
    if self.clearing then return end
    if event and event ~= "READINESS" and event ~= "ROSTER" and event ~= "GUILD" and event ~= "NAMES" then return end
    if not panel:IsVisible() then return end
    local guild = Game.Check()
    if not guild or not Game.Supported() then
      Game.Stop()
      self:Clear()
      return
    end
    self.Search:Show()
    if self.guild ~= guild then
      self.guild = guild
      self:Clear()
    end
    if not Game.Active() then
      if event == "ROSTER" or event == "GUILD" then self:Clear() end
      if not self.resume then
        self.resume = true
        C_Timer.After(Game.COMBAT, function()
          self.resume = nil
          if panel:IsVisible() then self:Refresh() end
        end)
      end
      return
    end
    self:RenderDetail()
    local entries = Game.Start(ns.Roster.Members(), self.member)
    local items = Collect(self, entries or {})
    self.List:SetItems(items)
    self.Empty:SetText(L.RR_EMPTY)
    self.Empty:SetShown(#items == 0)
    local left = Game.Running()
    self.Count:SetText(L.RR_COUNT:format(#items) .. (left and left > 0 and L.SEP .. L.RR_SCORING:format(left) or ""))
  end

  -- names of suggested items come in later than the scores
  ns.On("GEAR_INFO", function()
    if view.waiting and panel:IsVisible() then view:Refresh() end
  end)
  ns.On("GUILD", function()
    if not Game.Check() or view.guild ~= Game.guild then
      view:Clear()
      GameTooltip:Hide()
    end
  end)
  -- the guild-wide work ends with the tab, also when the window closes
  local watch = ns.CreateFrame("Frame", nil, panel)
  watch:SetScript("OnHide", function() Game.Stop() end)

  return view
end

UI.RegisterTab("readiness", 5.5, "TAB_READINESS", Build)
