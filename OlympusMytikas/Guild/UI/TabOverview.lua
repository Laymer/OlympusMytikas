-- Overview tab (census): activity window switch, then full-width stacked cards - the summary, class bars,
-- levels 1-60 stacked by class, profession bars with the highest known skill, last-online activity,
-- joins and departures of the last 30 days, and a class x level matrix - in one scrolling column.
-- Everything grows with the window. Clicks open the members tab filtered to the bar, bucket or cell.
-- That is the view of the level phase. Once the guild is at level 60 the tab shows the endgame view
-- (UI/OverviewEndgame.lua) instead; a switch in the toolbar changes between the two and the choice is
-- kept (settings.overviewPhase, unset = Guildy decides by the levels of the guild, Census.Phase).
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI

local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local CHANGE_DAYS = 30
-- the news list geometry, in one place: a row's pitch, the list's top offset in its card
-- (below the title) and its bottom inset. The card's height (in Build) is derived from
-- these, so the list's height is a whole number of rows: no row is sliced at the top or
-- bottom edge of the list, at rest at the top, at rest at the bottom, or after scrolling.
local NEWS_PITCH, NEWS_TOP, NEWS_BOTTOM = 18, 36, 12

local function ClassLabel(classFile)
  local male = rawget(_G, "LOCALIZED_CLASS_NAMES_MALE")
  return male and male[classFile] or classFile
end

-- Live title colours (our Whitepaper ink tokens), read from the mode on every repaint:
-- W.Text freezes its colour when a label is built and the shared palette slots are
-- mutated in place by the theme application, so a built-once title could keep the
-- other mode's ink (near-black on the dark card). Repainting from these live values
-- on every fill/refresh keeps headings readable in both modes without trusting any
-- shared slot.
local function HeadingRGB()
  if W.OlyDark() then return 0.840, 0.850, 0.870 end
  return 0.078, 0.082, 0.090
end
local function SoftRGB()
  if W.OlyDark() then return 0.580, 0.600, 0.640 end
  return 0.500, 0.520, 0.550
end
local function MutedRGB()
  if W.OlyDark() then return 0.620, 0.650, 0.690 end
  return 0.450, 0.470, 0.500
end
local function Ink(label) label:SetTextColor(HeadingRGB()) end
local function Soft(label) label:SetTextColor(SoftRGB()) end

-- { {kind, player1, player2, daysAgo} } from the guild event log
local function GuildEvents()
  local list = {}
  local count = ns.Try(rawget(_G, "GetNumGuildEvents")) or 0
  local getInfo = rawget(_G, "GetGuildEventInfo")
  for i = 1, count do
    local kind, player1, player2, _, years, months, days, hours = ns.Try(getInfo, i)
    if kind then
      list[#list + 1] = { kind = kind, player1 = ns.Anon.Name(ns.Names.Normalize(player1 or "?")),
        player2 = ns.Anon.Name(ns.Names.Normalize(player2 or "?")), daysAgo = ns.Census.DaysOffline(years, months, days, hours) }
    end
  end
  return list
end

-- { [skillLine] = rank } of a member (known ranks only)
local function RanksOf(m)
  local record = ns.TradeSkill.Record(m)
  local ranks = {}
  for skillLine, prof in pairs(record and record.profs or {}) do
    if type(prof.rank) == "number" then ranks[skillLine] = prof.rank end
  end
  return ranks
end

UI.OVERVIEW_CLASSES = CLASSES
UI.OverviewClassLabel = ClassLabel

-- The view the overview shows: "level" or "endgame". For the pictures of a screenshot run the endgame
-- can be shown without touching the setting (UI.SetShotPhase).
local shotPhase
function UI.OverviewPhase()
  return shotPhase or ns.Census.Phase(ns.Roster.Members(), ns.Settings().overviewPhase)
end

function UI.SetShotPhase(phase)
  shotPhase = phase
  local view = UI.TabView("overview")
  if view and view.Refresh then view:Refresh() end
end

-- Box "Last online": one bar per bucket of Census.ACTIVITY, a click shows who. :Arrange(height) spreads
-- the rows over the box, :Fill(counts) sets them.
function UI.OverviewOnlineBox(parent)
  local L = ns.L
  local box = W.Box(parent)
  local title = W.Text(box, "GameFontNormal", L.ACTIVITY)
  title:SetPoint("TOPLEFT", 16, -12)
  local hint = W.Text(box, "GameFontDisableSmall", L.ACTIVITY_HINT)
  hint:SetPoint("LEFT", title, "RIGHT", 8, 0)
  hint:SetPoint("RIGHT", -16, 0)
  hint:SetWordWrap(false)
  box.Rows = {}
  for bucket = 1, #ns.Census.ACTIVITY do
    local row = W.BarRow(box, 110)
    row:SetScript("OnClick", function() UI.FilterMembers({ activity = bucket }) end)
    box.Rows[bucket] = row
  end
  function box:Arrange(height)
    local step = math.min(28, math.max(16, (height - 46) / #self.Rows))
    step = math.min(step, math.max(10, (height - 40) / #self.Rows)) -- a short box: the rows squeeze inside it
    for i, row in ipairs(self.Rows) do
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", self, "TOPLEFT", 16, -34 - (i - 1) * step)
      row:SetPoint("RIGHT", self, "RIGHT", -16, 0)
    end
  end
  function box:Fill(counts)
    Ink(title)
    Soft(hint)
    local max = 1
    for _, count in ipairs(counts) do max = math.max(max, count) end
    for bucket, row in ipairs(self.Rows) do
      -- Olympus: flat ink bars (W.BarRow fills them from our BARFILL token), the label in the
      -- heading colour - the old green gradient is out
      row:SetData(L["ACTIVITY_" .. bucket], counts[bucket] or 0, max)
      row.Label:SetTextColor(HeadingRGB())
    end
  end
  return box
end

-- Box "News": joins and departures of the last CHANGE_DAYS days from the event log of the guild, with the
-- guild news of those days in between (loot, legacy challenges, level 60: Core/News.lua, the rows as in
-- Info & Log). :Fill() reads the log anew.
-- Olympus: the news marks in our own palette - the level-60 fanfare in our one green accent
-- (OM.LIVE's values, mode-aware), legacy items in the sub-text tone; the gold and cyan game
-- colours are out. Read at fill time, so the marks follow the dark-mode flip.
local NEWS_LIVE = { dark = { 0.25, 0.65, 0.30 }, light = { 0.05, 0.45, 0.12 } }
local function NewsMark(kind)
  local dark = W.OlyDark()
  local c = kind == "level" and NEWS_LIVE[dark and "dark" or "light"]
    or kind == "legacy" and { SoftRGB() } or nil
  if not c then return nil end
  return string.format("|cff%02x%02x%02x%s|r ", math.floor(c[1] * 255 + 0.5),
    math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5), kind == "level" and "^" or "*")
end
-- the rows' popups (the news link's flat item tooltip and the member score panel) close
-- together: a click on the row and every refill of the list (a scroll under a resting
-- mouse, where no OnLeave fires) put them away, so nothing stays floating over the cards
local function CloseRowPopups()
  UI.ScorePanel.Hide()
  if UI.ItemTips and UI.ItemTips.Hide then UI.ItemTips.Hide() end
  if GameTooltip then GameTooltip:Hide() end
end

function UI.OverviewChangesBox(parent)
  local L = ns.L
  local box = W.Box(parent)
  local title = W.Text(box, "GameFontNormal", L.CHANGES:format(CHANGE_DAYS))
  title:SetPoint("TOPLEFT", 16, -12)
  box.Summary = W.Text(box, "GameFontDisableSmall")
  box.Summary:SetPoint("LEFT", title, "RIGHT", 8, 0)
  box.Summary:SetPoint("RIGHT", -16, 0)
  box.Summary:SetWordWrap(false)
  -- the time column at the row's right: a fixed width ending inside the row, so the
  -- text column stops clear of it and neither can run past the card's right edge or
  -- under the list's scrollbar (the list's own right edge already keeps the bar's
  -- room inside the card: BOTTOMRIGHT -28 below)
  local WHEN_W, WHEN_PAD = 68, 6
  box.List = W.ScrollList(box, NEWS_PITCH, function(row)
    row.Text = W.Text(row, "GameFontHighlightSmall")
    row.Text:SetPoint("LEFT", 4, 0)
    row.Text:SetPoint("RIGHT", -(WHEN_W + WHEN_PAD), 0)
    row.Text:SetWordWrap(false)
    row.Text:SetMaxLines(1)
    row.When = W.Text(row, "GameFontDisableSmall")
    row.When:SetPoint("RIGHT", -WHEN_PAD, 0)
    row.When:SetWidth(WHEN_W)
    row.When:SetJustifyH("RIGHT")
    row.When:SetWordWrap(false)
    row.When:SetMaxLines(1)
    -- a long line clips at the row's edge instead of drawing over the scrollbar
    if row.SetClipsChildren then row:SetClipsChildren(true) end
    -- a member still in the guild: their activity score in the shared panel (UI/ScorePanel.lua)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
      if self.link then
        -- our flat item tooltip (UI.ItemTips: ink ground, hairline border, no Blizzard
        -- chrome), beside the row and flipped to its left where the row's right end has
        -- no room for it on the screen, so it never sits over the times column
        local tip = UI.ItemTips and UI.ItemTips.Get and UI.ItemTips.Get()
        if tip then
          UI.ItemTips.Hide()
          tip:SetOwner(self, "ANCHOR_NONE")
          tip:ClearAllPoints()
          tip:SetPoint("TOPLEFT", self, "TOPRIGHT", 4, 0)
          ns.Try(tip.SetHyperlink, tip, self.link)
          tip:Show()
          local right, width, screen = self:GetRight(), tip:GetWidth(), UIParent and UIParent:GetWidth()
          if type(right) == "number" and type(width) == "number" and type(screen) == "number"
            and right + 4 + width > screen then
            tip:ClearAllPoints()
            tip:SetPoint("TOPRIGHT", self, "TOPLEFT", -4, 0)
          end
        else
          GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
          ns.Try(GameTooltip.SetHyperlink, GameTooltip, self.link)
          GameTooltip:Show()
        end
      elseif self.memberKey then
        UI.ScorePanel.Show(self, self.memberKey, "right")
      end
    end)
    row:SetScript("OnLeave", function()
      UI.ScorePanel.Hide()
      if UI.ItemTips and UI.ItemTips.Hide then UI.ItemTips.Hide() end
      GameTooltip:Hide()
    end)
    row:SetScript("OnMouseUp", function(self, button)
      CloseRowPopups()
      UI.NewsLinkClick(self.link, button)
    end)
  end, function(row, change)
    CloseRowPopups()
    row.link = nil
    Ink(row.Text)
    Soft(row.When)
    if change.e then
      local e = change.e
      local m = ns.Roster.Find(e.p)
      row.memberKey = m and m.key or nil
      row.link = UI.NewsLink({ e = e })
      local mark = NewsMark(e.k)
      if e.k == "loot" then
        local icon = ns.GameNews.ItemIcon(e.i)
        mark = icon and ("|T" .. icon .. ":14:14|t ") or ""
      end
      row.Text:SetText(mark .. UI.NewsRowText({ row = "entry", e = e }))
      row.When:SetText(ns.Roster.LastOnlineText({ online = false, daysOffline = math.max(0, ns.Now() - e.at) / 86400 }))
      return
    end
    local m = ns.Roster.Find(change.name)
    row.memberKey = m and m.key or nil
    local name = m and W.ClassName(m.name, m.classFile) or change.name
    if change.kind == "join" then
      row.Text:SetText("|cff40e040+|r " .. L.CHANGE_JOIN:format(name))
    elseif change.kind == "quit" then
      row.Text:SetText("|cffff5a4a-|r " .. L.CHANGE_QUIT:format(name))
    else
      row.Text:SetText("|cffff5a4ax|r " .. L.CHANGE_REMOVE:format(name, change.by or "?"))
    end
    row.When:SetText(ns.Roster.LastOnlineText({ online = false, daysOffline = change.daysAgo }))
  end)
  box.List:SetPoint("TOPLEFT", 16, -NEWS_TOP)
  box.List:SetPoint("BOTTOMRIGHT", -28, -NEWS_BOTTOM)
  -- the rows stop at the list's own edges, never past them and never past the card's
  -- border: the scroll frame clips its child to its viewport, the card clips all in it
  if box.List.SetClipsChildren then box.List:SetClipsChildren(true) end
  local scrollChild = box.List.GetScrollChild and box.List:GetScrollChild()
  if scrollChild and scrollChild.SetClipsChildren then scrollChild:SetClipsChildren(true) end
  if box.SetClipsChildren then box:SetClipsChildren(true) end
  -- resting scroll positions are whole rows: a wheel notch or a scrollbar drag can
  -- leave the offset mid-row, slicing the first visible row at the top edge and the
  -- last at the bottom - snap back to the pitch (Fill does the same across refills)
  local snapping
  if box.List.HookScript then
    box.List:HookScript("OnVerticalScroll", function(list)
      if snapping then return end
      local off = list:GetVerticalScroll() or 0
      local snapped = math.floor(off / NEWS_PITCH + 0.5) * NEWS_PITCH
      if snapped ~= off then
        snapping = true
        list:SetVerticalScroll(snapped)
        snapping = false
      end
    end)
  end
  box.Empty = W.Text(box, "GameFontDisable", L.CHANGES_EMPTY)
  box.Empty:SetPoint("TOPLEFT", 16, -(NEWS_TOP + 2))
  box.Empty:SetPoint("RIGHT", -16, 0)
  box.Empty:SetWordWrap(false)
  function box:Fill()
    Ink(title)
    Soft(box.Summary)
    Soft(box.Empty)
    local list = ns.Census.Changes(GuildEvents(), CHANGE_DAYS)
    local joins, gone = 0, 0
    local now = ns.Now()
    for _, change in ipairs(list) do
      if change.kind == "join" then joins = joins + 1 else gone = gone + 1 end
      change.at = now - change.daysAgo * 86400
    end
    for _, entry in ipairs(ns.News.Sorted(ns.GameNews.Fresh() or {})) do
      if entry.at >= now - CHANGE_DAYS * 86400 then list[#list + 1] = { e = entry, at = entry.at } end
    end
    for n, item in ipairs(list) do item.order = n end
    table.sort(list, function(a, b)
      if a.at ~= b.at then return a.at > b.at end
      return a.order < b.order
    end)
    self.Summary:SetText(L.CHANGES_SUMMARY:format(joins, gone))
    self.items = list
    -- keep the resting offset on a whole row across refills (the snap hook above):
    -- SetItems keeps the scroll position, so a mid-row offset would slice the first
    -- visible row at the top edge and the last at the bottom on every refresh
    local offset = self.List.GetVerticalScroll and self.List:GetVerticalScroll() or 0
    local snapped = math.floor((offset or 0) / NEWS_PITCH + 0.5) * NEWS_PITCH
    if snapped ~= offset and self.List.SetVerticalScroll then self.List:SetVerticalScroll(snapped) end
    self.List:SetItems(list)
    self.Empty:SetShown(#list == 0)
  end
  return box
end

local function Build(panel)
  local L = ns.L
  local view = {}

  local page = W.Page(panel)
  -- the boxes live in the body, one frame per view; the toolbar holds the switch and the time window
  view.Level = ns.CreateFrame("Frame", nil, page.Body)
  view.Level:SetAllPoints()
  view.Endgame = ns.CreateFrame("Frame", nil, page.Body)
  view.Endgame:SetAllPoints()
  view.Endgame:Hide()
  panel = view.Level
  view.Phase = W.Segmented(page.Bar, {
    { value = "level", text = L.PHASE_LEVEL }, { value = "endgame", text = L.PHASE_ENDGAME },
  }, function(value)
    ns.Settings().overviewPhase = value
    view:Refresh()
  end)
  page:Left(view.Phase, 2)
  local activeIn = W.Text(page.Bar, "GameFontNormalSmall", L.ACTIVE_IN)
  page:Left(activeIn, 16)
  view.Window = W.Segmented(page.Bar, {
    { value = 30, text = L.WINDOW_1M }, { value = 90, text = L.WINDOW_3M },
    { value = 180, text = L.WINDOW_6M }, { value = false, text = L.WINDOW_ALL },
  }, function(value)
    ns.Settings().activityDays = value
    view:Refresh()
  end)
  page:Left(view.Window, 8)

  -- Olympus: the stacked-card column - the census reads as full-width cards now (our design
  -- tokens: 12px between the cards, 16px inner padding), one scrolling column like the stats
  -- tab's, with the toolbar's switches above it.
  local GAP, PAD = 12, 16
  local scroll = ns.CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
  for _, region in ipairs({ scroll:GetRegions() }) do
    if type(region) == "table" and region.GetObjectType and region:GetObjectType() == "Texture" then
      pcall(region.Hide, region)
    end
  end
  if W.SlimScrollBar then W.SlimScrollBar(scroll, 4) end -- our slim track, as the board's list
  local content = ns.CreateFrame("Frame", nil, scroll)
  content:SetSize(1, 1)
  scroll:SetScrollChild(content)

  -- the summary card: the big active count over its sub line, the four stat lines under
  local summary = W.Box(content)
  view.Summary = summary
  view.Big = W.Text(summary, "GameFontNormalHuge")
  view.Big:SetPoint("TOPLEFT", 16, -14)
  view.BigSub = W.Text(summary, "GameFontDisableSmall")
  view.BigSub:SetPoint("TOPLEFT", view.Big, "BOTTOMLEFT", 0, -2)
  view.BigSub:SetPoint("RIGHT", -16, 0)
  view.BigSub:SetWordWrap(false)
  view.Stats = W.Text(summary, "GameFontHighlightSmall")
  view.Stats:SetPoint("TOPLEFT", view.BigSub, "BOTTOMLEFT", 0, -12)
  view.Stats:SetPoint("RIGHT", -16, 0)
  view.Stats:SetWordWrap(true)
  view.Stats:SetSpacing(5)

  -- the classes card: one bar per class, a click opens the members filtered to the class
  local classes = W.Box(content)
  local classTitle = W.Text(classes, "GameFontNormal", L.CLASSES)
  classTitle:SetPoint("TOPLEFT", 16, -12)
  view.ClassRows = {}
  for _, classFile in ipairs(CLASSES) do
    local row = W.BarRow(classes, 90)
    row:SetScript("OnClick", function() UI.FilterMembers({ classFile = classFile, activeDays = ns.Settings().activityDays or nil }) end)
    view.ClassRows[#view.ClassRows + 1] = row
    row.classFile = classFile
  end

  -- the levels card: one column per level, stacked by class in class colours
  local levels = W.Box(content)
  local levelTitle = W.Text(levels, "GameFontNormal", L.LEVELS)
  levelTitle:SetPoint("TOPLEFT", 16, -12)
  -- one column per level, stacked by class in class colours
  view.Columns = {}
  view.Axis = {}
  for level = 1, ns.Census.MAX_LEVEL do
    local column = ns.CreateFrame("Button", nil, levels)
    column.level = level
    column.Segments = {}
    for i, classFile in ipairs(CLASSES) do
      local segment = column:CreateTexture(nil, "ARTWORK")
      local cr, cg, cb = W.ClassColor(classFile)
      segment:SetColorTexture(cr, cg, cb, 0.9)
      segment:Hide()
      column.Segments[i] = segment
    end
    column.Glow = column:CreateTexture(nil, "HIGHLIGHT")
    column.Glow:SetAllPoints()
    column.Glow:SetColorTexture(1, 1, 1, 0.12)
    column:SetScript("OnClick", function(self)
      UI.FilterMembers({ level = self.level, activeDays = ns.Settings().activityDays or nil })
    end)
    column:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(L.LEVEL_TIP:format(self.level, self.total or 0))
      for _, classFile in ipairs(CLASSES) do
        local count = self.counts and self.counts[classFile]
        if count and count > 0 then
          local cr, cg, cb = W.ClassColor(classFile)
          GameTooltip:AddDoubleLine(ClassLabel(classFile), count, cr, cg, cb, 1, 1, 1)
        end
      end
      GameTooltip:AddLine(L.LEVEL_CLICK, 0.6, 0.6, 0.6)
      GameTooltip:Show()
    end)
    column:SetScript("OnLeave", function() GameTooltip:Hide() end)
    view.Columns[level] = column
  end
  for i, level in ipairs({ 1, 10, 20, 30, 40, 50, 60 }) do
    local tick = W.Text(levels, "GameFontDisableSmall", tostring(level))
    tick:SetJustifyH("CENTER")
    tick.level = level
    view.Axis[i] = tick
  end
  view.LevelMax = W.Text(levels, "GameFontDisableSmall")
  view.LevelMax:SetPoint("TOPRIGHT", -16, -12)
  view.LevelMax:SetWordWrap(false)

  -- the professions card: one bar per skill line, stacked (count and highest known skill)
  local profs = W.Box(content)
  local profTitle = W.Text(profs, "GameFontNormal", L.PROFESSIONS)
  profTitle:SetPoint("TOPLEFT", 16, -12)
  local profHint = W.Text(profs, "GameFontDisableSmall", L.PROF_OVERVIEW_HINT)
  profHint:SetPoint("LEFT", profTitle, "RIGHT", 8, 0)
  profHint:SetPoint("RIGHT", -16, 0)
  profHint:SetWordWrap(false)
  view.ProfRows = {}
  for i, skillLine in ipairs(ns.Professions.ORDER) do
    local row = W.BarRow(profs, 100)
    row.Count:SetWidth(64)
    row.skillLine = skillLine
    row:SetScript("OnClick", function() UI.FilterMembers({ skillLine = skillLine, activeDays = ns.Settings().activityDays or nil }) end)
    view.ProfRows[i] = row
  end

  -- the activity card, the news card (joins and departures) and the class x level matrix card
  local activity = UI.OverviewOnlineBox(content)

  local changes = UI.OverviewChangesBox(content)

  local matrix = W.Box(content)
  local matrixTitle = W.Text(matrix, "GameFontNormal", L.CLASS_LEVEL)
  matrixTitle:SetPoint("TOPLEFT", 16, -12)
  view.MatrixHeads = {}
  for bracket = 1, ns.Census.BRACKETS do
    local head = W.Text(matrix, "GameFontDisableSmall", ns.Census.BracketLabel(bracket))
    head:SetJustifyH("CENTER")
    head:SetWordWrap(false)
    view.MatrixHeads[bracket] = head
  end
  view.MatrixNames, view.Cells = {}, {}
  for i, classFile in ipairs(CLASSES) do
    local name = W.Text(matrix, "GameFontHighlightSmall", ClassLabel(classFile))
    name:SetTextColor(W.ClassColor(classFile))
    name:SetWordWrap(false)
    view.MatrixNames[i] = name
    view.Cells[i] = {}
    for bracket = 1, ns.Census.BRACKETS do
      local cell = ns.CreateFrame("Button", nil, matrix)
      cell.Bg = cell:CreateTexture(nil, "BACKGROUND")
      cell.Bg:SetAllPoints()
      cell.Text = W.Text(cell, "GameFontHighlightSmall")
      cell.Text:SetPoint("CENTER")
      W.OlyHover(cell)
      cell:SetScript("OnClick", function()
        UI.FilterMembers({ classFile = classFile, bracket = bracket, activeDays = ns.Settings().activityDays or nil })
      end)
      view.Cells[i][bracket] = cell
    end
  end

  -- layout ----------------------------------------------------------------------------------------
  -- the seven cards of the column, each with its own height (the drawings keep their room,
  -- the card widths follow the window). The heights are content-driven: a stacked card is its
  -- heading (34px) plus its rows (18px pitch) plus the 14px foot, so a card that grows a row can
  -- never run over its neighbour - the old fixed table gave the professions card nine rows' room
  -- while Professions.ORDER carries twelve lines, and the last rows drew over the changes card
  -- and its title.
  local cards = { summary, classes, levels, profs, activity, changes, matrix }
  for _, card in ipairs(cards) do
    if card.SetClipsChildren then card:SetClipsChildren(true) end -- no card content draws past its border
  end
  local ROW, HEAD, FOOT = 18, 34, 14
  local function StackedHeight(rows) return HEAD + rows * ROW + FOOT end
  -- the news card's height comes from the list geometry (NEWS_TOP / NEWS_PITCH /
  -- NEWS_BOTTOM): 36 + 11 rows at 18px + a 12px foot = 246, so the list is exactly
  -- 11 whole rows tall (198px) with the first row fully below the title. The old
  -- fixed 240 left a 194px list: 10 whole rows and 14px of an eleventh sliced at
  -- the card's bottom edge (content height stays rows x pitch in W.ScrollList)
  local HEIGHTS = { 140, StackedHeight(#CLASSES), 130, StackedHeight(#view.ProfRows),
    StackedHeight(#activity.Rows), NEWS_TOP + 11 * NEWS_PITCH + NEWS_BOTTOM, HEAD + 20 + #CLASSES * 20 + FOOT }
  function view:LayoutLevel()
    local width, height = panel:GetWidth() or 0, panel:GetHeight() or 0
    if width < 100 or height < 100 then return end
    local w = width - 26 -- the scroll bar's room, as the stats tab keeps
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -24, 0)
    content:SetSize(w, 1)
    local y = 0
    for i, card in ipairs(cards) do
      local h = HEIGHTS[i] or 140
      card:ClearAllPoints()
      card:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
      card:SetSize(w, h)
      y = y + h + GAP
    end
    content:SetHeight(y - GAP)
    local innerW = w - PAD * 2
    -- classes: one bar per class, 18px apart under the card heading
    local step = 18
    for i, row in ipairs(self.ClassRows) do
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", classes, "TOPLEFT", 16, -34 - (i - 1) * step)
      row:SetPoint("RIGHT", classes, "RIGHT", -16, 0)
    end
    -- level columns: 60 slim columns over the card, level ticks below
    self.columnHeight = math.max(40, HEIGHTS[3] - 66)
    local columnStep = innerW / ns.Census.MAX_LEVEL
    for level, column in ipairs(self.Columns) do
      column:ClearAllPoints()
      column:SetPoint("BOTTOMLEFT", levels, "BOTTOMLEFT", 16 + (level - 1) * columnStep, 22)
      column:SetSize(math.max(1, columnStep - 1), self.columnHeight)
    end
    for _, tick in ipairs(self.Axis) do
      tick:ClearAllPoints()
      tick:SetPoint("BOTTOM", levels, "BOTTOMLEFT", 16 + (tick.level - 0.5) * columnStep, 6)
    end
    -- professions: nine stacked rows under the card heading
    for i, row in ipairs(self.ProfRows) do
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", profs, "TOPLEFT", 16, -34 - (i - 1) * step)
      row:SetPoint("RIGHT", profs, "RIGHT", -16, 0)
    end
    -- activity: the buckets spread over the card's height
    activity:Arrange(HEIGHTS[5])
    -- matrix: class names + 6 cells per row, the cell height fixed to the card
    local nameWidth = 82
    local cellWidth = math.max(18, (innerW - nameWidth) / ns.Census.BRACKETS)
    local cellHeight = 20
    for bracket, head in ipairs(self.MatrixHeads) do
      head:ClearAllPoints()
      head:SetPoint("TOPLEFT", matrix, "TOPLEFT", 16 + nameWidth + (bracket - 1) * cellWidth, -34)
      head:SetWidth(cellWidth)
    end
    for i, name in ipairs(self.MatrixNames) do
      local y2 = -54 - (i - 1) * cellHeight
      name:ClearAllPoints()
      name:SetPoint("TOPLEFT", matrix, "TOPLEFT", 16, y2 - (cellHeight - 12) / 2)
      name:SetWidth(nameWidth - 4)
      for bracket, cell in ipairs(self.Cells[i]) do
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", matrix, "TOPLEFT", 16 + nameWidth + (bracket - 1) * cellWidth + 1, y2)
        cell:SetSize(cellWidth - 2, cellHeight - 2)
      end
    end
  end

  function view:Layout()
    if self.EndgameView and UI.OverviewPhase() == "endgame" then self.EndgameView:Layout() else self:LayoutLevel() end
  end

  function view:Refresh()
    local phase = UI.OverviewPhase()
    self.Phase:SetValue(phase)
    self.Window:SetValue(ns.Settings().activityDays)
    self.Level:SetShown(phase == "level")
    self.Endgame:SetShown(phase == "endgame")
    if phase == "endgame" then
      self.EndgameView = self.EndgameView or UI.BuildOverviewEndgame(self.Endgame)
      self.EndgameView:Refresh()
    else
      self:RefreshLevel()
    end
  end

  function view:RefreshLevel()
    self:LayoutLevel()
    -- the built-once headings and hints: repaint in the current mode's ink (see HeadingRGB)
    activeIn:SetTextColor(MutedRGB())
    Ink(view.Big)
    Soft(view.BigSub)
    Ink(view.Stats)
    Ink(classTitle)
    Ink(levelTitle)
    Ink(profTitle)
    Soft(profHint)
    Ink(matrixTitle)
    Soft(self.LevelMax)
    for _, tick in ipairs(self.Axis) do Soft(tick) end
    for _, head in ipairs(self.MatrixHeads) do Soft(head) end
    local settings = ns.Settings()
    local windowDays = settings.activityDays
    local r = ns.Census.Compute(ns.Roster.Members(), windowDays, ns.TradeSkill.ProfsOf, RanksOf)
    self.Big:SetText(r.active)
    self.BigSub:SetText(windowDays and L.ACTIVE_OF:format(r.total) or L.MEMBERS_TOTAL)
    self.Stats:SetText(table.concat({
      L.STAT_ONLINE:format(r.online),
      L.STAT_AVG_LEVEL:format(r.avgLevel),
      L.STAT_NEW:format(r.newCount),
      L.STAT_PROFS_KNOWN:format(r.withProfessions, r.active),
    }, "\n"))

    local maxClass = 1
    for _, count in pairs(r.classes) do maxClass = math.max(maxClass, count) end
    for _, row in ipairs(self.ClassRows) do
      local cr, cg, cb = W.ClassColor(row.classFile)
      row:SetData(ClassLabel(row.classFile), r.classes[row.classFile] or 0, maxClass, cr, cg, cb)
    end

    local maxLevel = 1
    for _, total in pairs(r.levelTotals) do maxLevel = math.max(maxLevel, total) end
    self.LevelMax:SetText(L.LEVEL_MAX:format(maxLevel))
    for level, column in ipairs(self.Columns) do
      local counts = r.levels[level] or {}
      column.counts, column.total = counts, r.levelTotals[level] or 0
      local y = 0
      for i, classFile in ipairs(CLASSES) do
        local segment = column.Segments[i]
        local count = counts[classFile] or 0
        if count > 0 then
          local h = self.columnHeight * count / maxLevel
          segment:ClearAllPoints()
          segment:SetPoint("BOTTOMLEFT", column, "BOTTOMLEFT", 0, y)
          segment:SetPoint("BOTTOMRIGHT", column, "BOTTOMRIGHT", 0, y)
          segment:SetHeight(h)
          segment:Show()
          y = y + h
        else
          segment:Hide()
        end
      end
    end

    local maxProf = 1
    for _, count in pairs(r.professions) do maxProf = math.max(maxProf, count) end
    for _, row in ipairs(self.ProfRows) do
      local name = "|T" .. ns.Professions.ICONS[row.skillLine] .. ":14|t " .. ns.TradeSkill.Name(row.skillLine)
      local count = r.professions[row.skillLine] or 0
      -- Olympus: the fill comes from our BARFILL token through W.BarRow (the gold was a leftover),
      -- the label in the heading colour
      row:SetData(name, count, maxProf)
      row.Label:SetTextColor(HeadingRGB())
      local best = r.maxRank[row.skillLine]
      row.Count:SetText(count .. (best and ("|cff999999" .. ns.L.SEP .. best .. "|r") or ""))
    end

    activity:Fill(r.activity)
    changes:Fill()

    local maxCell = 1
    for _, row in pairs(r.matrix) do
      for _, count in pairs(row) do maxCell = math.max(maxCell, count) end
    end
    for i, classFile in ipairs(CLASSES) do
      local cr, cg, cb = W.ClassColor(classFile)
      for bracket, cell in ipairs(self.Cells[i]) do
        local count = r.matrix[classFile] and r.matrix[classFile][bracket] or 0
        if count > 0 then
          cell.Bg:SetColorTexture(cr, cg, cb, 0.15 + 0.6 * count / maxCell)
          cell.Text:SetText(count)
          Ink(cell.Text)
        else
          cell.Bg:SetColorTexture(1, 1, 1, 0.03)
          cell.Text:SetText("")
        end
      end
    end
  end

  function view:OnShow()
    ns.Roster.RequestEventLog()
  end

  function view:OnResize() self:Refresh() end

  return view
end

UI.RegisterTab("overview", 4, "TAB_OVERVIEW", Build)
