-- The window after a login: what happened in the guild while the player was away (Core/Away.lua,
-- Game/Away.lua). Six tiles with the counts (joined, left, promoted, level 60, epic loot, the bank's gold),
-- under them who came and went with the rank changes, and what was reached and looted, then the bank in one
-- line. A click on a name opens that member's page in Guildy (with the guild window, J: Blizzard's window
-- cannot be opened from addon code). A window of its own under UIParent, like the options, shown whether or
-- not Guildy is open.
local _, ns = ...

local UI = ns.UI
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

-- Olympus Guild: the window's own ink, resolved LIVE at every show/fill with palette values
-- of our own (the OlyStats pattern). W.Text froze the build-time mode, so the tiles, the list
-- titles, heads and lines and the bank line stayed near-black on the dark window. Colours of
-- their own (class names, item quality, the green/red/gold marks) are inline and stay.
local function AwayInkRGB(slot)
  if W and W.OlyDark and W.OlyDark() then
    if slot == "muted" then return 0.620, 0.650, 0.690 end
    if slot == "soft" then return 0.580, 0.600, 0.640 end
    return 0.840, 0.850, 0.870
  end
  if slot == "muted" then return 0.450, 0.470, 0.500 end
  if slot == "soft" then return 0.500, 0.520, 0.550 end
  return 0.078, 0.082, 0.090
end
local function AwayInk(text, slot)
  if not text or type(text.SetTextColor) ~= "function" then return end
  pcall(text.SetTextColor, text, AwayInkRGB(slot))
end

local WIDTH, HEIGHT = 980, 600
local ROW = 24
local PAD = 14
local LIST_H = HEIGHT - 60 - 14 - 100 - 96 -- the lists' height: the window less title, tiles and bank line
local GREEN, RED, GOLD_HEX, GREY = "|cff5ae65a", "|cffff5050", "|cffffd100", "|cff999999"
local EPIC = "a335ee"
local win

local function Ago(at)
  return ns.Roster.LastOnlineText({ online = false, daysOffline = math.max(0, ns.Now() - (at or 0)) / 86400 })
end

local function NameText(name)
  local m = name and ns.Roster.Find(name)
  return m and W.ClassName(m.name, m.classFile) or ns.Anon.Name(name or "?")
end

-- A member's page in Guildy: at once when the guild window is open, else on the next J (UI.ShowMember
-- keeps the page; Guildy opens on it)
local function OpenMember(name)
  local m = name and ns.Roster.Find(name)
  if not m then return end
  local shown = UI.IsShown()
  UI.ShowMember(m)
  if not shown then ns.Print(ns.WithGuildKey(ns.L.AWAY_PRESS_J_MEMBER):format(W.ClassName(m.name, m.classFile))) end
end

-- One line of a list: a mark (Info & Log's) or an item icon, the name, what happened, how long ago.
-- A click opens the member's page; over an item its tooltip, and Shift or Ctrl click as on an item link.
local function Line(parent)
  local row = ns.CreateFrame("Button", nil, parent)
  row:SetHeight(ROW)
  local glow = row:CreateTexture(nil, "HIGHLIGHT")
  glow:SetAllPoints()
  glow:SetColorTexture(0.620, 0.650, 0.690, 0.08)
  row.Mark = UI.LogMark(row)
  row.Mark:SetPoint("LEFT", 6, 0)
  row.Icon = W.Icon(row, 18)
  row.Icon.Border:SetPoint("LEFT", 5, 0)
  row.Name = W.Text(row, "GameFontHighlightSmall")
  row.Name:SetPoint("LEFT", 30, 0)
  row.Name:SetWordWrap(false)
  row.When = W.Text(row, "GameFontDisableSmall")
  row.When:SetPoint("RIGHT", -8, 0)
  row.When:SetJustifyH("RIGHT")
  row.What = W.Text(row, "GameFontHighlightSmall")
  row.What:SetPoint("LEFT", row.Name, "RIGHT", 8, 0)
  row.What:SetPoint("RIGHT", row.When, "LEFT", -8, 0)
  row.What:SetWordWrap(false)
  row:SetScript("OnClick", function(self, button)
    -- with Shift or Ctrl held over an item the click is for the item, also when no chat line is open
    local modified = rawget(_G, "IsModifiedClick")
    if self.link and modified and (modified("CHATLINK") or modified("DRESSUP")) then
      UI.NewsLinkClick(self.link, button)
    else
      OpenMember(self.member)
    end
  end)
  row:SetScript("OnEnter", function(self)
    if not self.link then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if pcall(GameTooltip.SetHyperlink, GameTooltip, self.link) then GameTooltip:Show() end
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- e: { name, mark = kind | nil, icon = texture | nil, q = quality, what, at, link }
  function row:Set(e)
    self.member, self.link = e.name, e.link
    self.Mark:SetShown(e.mark ~= nil)
    if e.mark then self.Mark:SetKind(e.mark) end
    self.Icon:SetShown(e.icon ~= nil)
    self.Icon.Border:SetShown(e.icon ~= nil)
    if e.icon then
      self.Icon:SetTexture(e.icon)
      local r, g, b = UI.QualityColor(e.q or 4)
      self.Icon.Border:SetColorTexture(r, g, b, 1)
    end
    self.Name:SetText(NameText(e.name))
    self.What:SetText(e.what or "")
    self.When:SetText(e.at and Ago(e.at) or "")
    AwayInk(self.Name, "heading") -- the plain columns follow the mode live (their colours are inline)
    AwayInk(self.What, "heading")
    AwayInk(self.When, "soft")
    self:Show()
  end
  return row
end

-- A box with a title and lines; Fill(entries) shows as many as fit, the last line saying how many more
local function ListBox(parent, title, hint, empty)
  local box = W.Box(parent)
  box.Title = W.Text(box, "GameFontNormal", title)
  box.Title:SetPoint("TOPLEFT", PAD, -12)
  if hint then
    box.Hint = W.Text(box, "GameFontDisableSmall", hint)
    box.Hint:SetPoint("LEFT", box.Title, "RIGHT", 8, -1)
  end
  box.Empty = W.Text(box, "GameFontDisableSmall", empty)
  box.Empty:SetPoint("TOPLEFT", PAD, -42)
  box.Empty:SetPoint("RIGHT", -PAD, 0) -- a long line wraps inside the box instead of running past it
  box.Empty:SetJustifyH("LEFT")
  box.Rows, box.Heads = {}, {}
  box.More = W.Text(box, "GameFontDisableSmall")
  -- entries: { e, ... } and { head = text } for a heading between them
  function box:Fill(entries)
    AwayInk(self.Title, "heading") -- the box's texts follow the mode live at every fill
    if self.Hint then AwayInk(self.Hint, "soft") end
    AwayInk(self.Empty, "soft")
    AwayInk(self.More, "soft")
    -- (the window has one size: its lists' height is known before the first layout)
    local room = math.max(1, math.floor((LIST_H - 46) / ROW))
    local y, rows, heads = -38, 0, 0
    local total = 0
    for _, e in ipairs(entries) do if not e.head then total = total + 1 end end
    local shown = 0
    for index, e in ipairs(entries) do
      local left = room - (rows + heads)
      local needMore = (total - shown) > left
      if left <= 0 or (needMore and left <= 1) then break end
      if e.head then
        -- a heading only with a line after it
        if left <= 2 or not entries[index + 1] then break end
        heads = heads + 1
        local head = self.Heads[heads] or W.Text(self, "GameFontNormalSmall")
        self.Heads[heads] = head
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", PAD, y - 8)
        head:SetText(e.head)
        AwayInk(head, "muted") -- the heading follows the mode live
        head:Show()
      else
        rows = rows + 1
        shown = shown + 1
        local row = self.Rows[rows] or Line(self)
        self.Rows[rows] = row
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 6, y)
        row:SetPoint("RIGHT", -6, 0)
        row:Set(e)
      end
      y = y - ROW
    end
    for n = rows + 1, #self.Rows do self.Rows[n]:Hide() end
    for n = heads + 1, #self.Heads do self.Heads[n]:Hide() end
    self.Empty:SetShown(total == 0)
    local more = total - shown
    self.More:SetShown(more > 0)
    if more > 0 then
      self.More:ClearAllPoints()
      self.More:SetPoint("TOPLEFT", PAD, y - 6)
      self.More:SetText(ns.L.AWAY_MORE:format(more))
    end
  end
  return box
end

-- Big number tile, as on the character page
local function Tile(parent, label)
  local tile = W.Box(parent)
  tile.Label = W.Text(tile, "GameFontDisableSmall", label)
  tile.Label:SetPoint("TOPLEFT", 12, -10)
  tile.Value = W.Text(tile, "GameFontHighlightHuge")
  tile.Value:SetPoint("TOPLEFT", tile.Label, "BOTTOMLEFT", 0, -6)
  tile.Line = W.Text(tile, "GameFontNormalSmall")
  tile.Line:SetPoint("TOPLEFT", tile.Value, "BOTTOMLEFT", 0, -5)
  tile.Line:SetPoint("RIGHT", -10, 0)
  tile.Line:SetWordWrap(false)
  return tile
end

local function Build()
  local L = ns.L
  win = ns.CreateFrame("Frame", "GuildyAway", UIParent, "ButtonFrameTemplate")
  ns.OlyTint.Watch(win)
  win:Hide()
  ns.Pad.Popup(win)
  ns.Skin.Apply("Window", win)
  win:SetSize(WIDTH, HEIGHT)
  if win.SetScale then win:SetScale(UI.Scale()) end
  win:SetFrameStrata("DIALOG")
  if win.SetToplevel then win:SetToplevel(true) end
  win:EnableMouse(true)
  win:SetMovable(true)
  win:SetClampedToScreen(true)
  win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving)
  win:SetScript("OnDragStop", win.StopMovingOrSizing)
  win:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  if win.SetPortraitToAsset then pcall(win.SetPortraitToAsset, win, W.LOGO) end
  if rawget(_G, "ButtonFrameTemplate_HideButtonBar") then ButtonFrameTemplate_HideButtonBar(win) end
  if win.Inset then win.Inset:Hide() end
  if win.SetTitle then win:SetTitle(L.AWAY_TITLE) elseif win.TitleText then win.TitleText:SetText(L.AWAY_TITLE) end
  local close = win.CloseButton or rawget(_G, "GuildyAwayCloseButton")
  ns.Skin.Apply("CloseButton", close)
  if type(close) == "table" and close.SetScript then close:SetScript("OnClick", function() win:Hide() end) end
  tinsert(UISpecialFrames, "GuildyAway")

  local body = ns.CreateFrame("Frame", nil, win)
  body:SetPoint("TOPLEFT", 16, -60)
  body:SetPoint("BOTTOMRIGHT", -14, 14)
  win.Since = W.Text(win, "GameFontDisableSmall")
  win.Since:SetPoint("TOPLEFT", 70, -38)
  win.Since:SetPoint("RIGHT", -40, 0)
  win.Since:SetWordWrap(false)

  -- the tiles
  win.Tiles = {}
  local keys = { "joined", "left", "promoted", "levels", "loot", "gold" }
  local labels = { L.AWAY_TILE_JOINED, L.AWAY_TILE_LEFT, L.AWAY_TILE_PROMOTED, L.AWAY_TILE_LEVELS, L.AWAY_TILE_LOOT,
    L.AWAY_TILE_GOLD }
  local gap = 10
  local tileW = (WIDTH - 30 - gap * 5) / 6
  for i, key in ipairs(keys) do
    local tile = Tile(body, labels[i])
    tile:SetSize(tileW, 88)
    tile:SetPoint("TOPLEFT", (i - 1) * (tileW + gap), 0)
    win.Tiles[key] = tile
  end

  -- the two lists
  local listTop, listBottom = -100, 96
  win.People = ListBox(body, L.AWAY_PEOPLE, L.AWAY_CLICK_HINT, L.AWAY_PEOPLE_NONE)
  win.People:SetPoint("TOPLEFT", 0, listTop)
  win.People:SetPoint("BOTTOMRIGHT", body, "BOTTOM", -5, listBottom)
  win.Deeds = ListBox(body, L.AWAY_DEEDS, nil, L.AWAY_DEEDS_NONE)
  win.Deeds:SetPoint("TOPLEFT", body, "TOP", 5, listTop)
  win.Deeds:SetPoint("BOTTOMRIGHT", 0, listBottom)

  -- the bank in one line
  win.Bank = W.Box(body)
  win.Bank:SetPoint("BOTTOMLEFT", 0, 46)
  win.Bank:SetPoint("BOTTOMRIGHT", 0, 46)
  win.Bank:SetHeight(40)
  win.BankTitle = W.Text(win.Bank, "GameFontNormal", L.TAB_BANK)
  win.BankTitle:SetPoint("LEFT", PAD, 0)
  win.BankText = W.Text(win.Bank, "GameFontHighlightSmall")
  win.BankText:SetPoint("LEFT", win.BankTitle, "RIGHT", 16, 0)
  win.BankText:SetPoint("RIGHT", -PAD, 0)
  win.BankText:SetWordWrap(false)

  -- below: shown after every login, and the way to Info & Log
  win.ShowCheck = ns.Skin.Apply("Checkbox", ns.CreateFrame("CheckButton", nil, body, "UICheckButtonTemplate"))
  win.ShowCheck:SetSize(24, 24)
  win.ShowCheck:SetPoint("BOTTOMLEFT", -2, 6)
  win.ShowLabel = W.Text(body, "GameFontHighlightSmall", L.AWAY_SHOW_AFTER_LOGIN)
  win.ShowLabel:SetPoint("LEFT", win.ShowCheck, "RIGHT", 2, 0)
  win.ShowCheck:SetScript("OnClick", function(self)
    -- off here: the chat line instead (Options, General, for no summary at all)
    ns.Settings().awayMode = self:GetChecked() and "window" or "chat"
    if UI.RefreshOptions then UI.RefreshOptions() end
  end)
  W.Tooltip(win.ShowCheck, L.AWAY_SHOW_AFTER_LOGIN, L.AWAY_SHOW_TIP)
  win.Close = W.Button(body, L.BATCH_CLOSE, function() win:Hide() end, 120)
  win.Close:SetPoint("BOTTOMRIGHT", 0, 8)
  win.Log = W.Button(body, L.AWAY_OPEN_LOG, function()
    win:Hide()
    local shown = UI.IsShown()
    UI.SelectTabLater("info")
    if not shown then ns.Print(ns.WithGuildKey(L.AWAY_PRESS_J_LOG)) end
  end, 160)
  win.Log:SetPoint("RIGHT", win.Close, "LEFT", -8, 0)
  win.Test = W.Text(body, "GameFontDisableSmall")
  win.Test:SetPoint("LEFT", win.ShowLabel, "RIGHT", 16, 0)
  win.Test:SetPoint("RIGHT", win.Log, "LEFT", -12, 0)
  win.Test:SetWordWrap(false)
end

local function Count(tile, value, line, color)
  tile.Value:SetText(value > 0 and tostring(value) or (GREY .. "0|r"))
  tile.Line:SetText(line and ((color or "") .. line .. "|r") or "")
end

-- Shows summary s (Away.Summary) of the time since `since`. test: the test run (/guildy away test).
function UI.ShowAway(s, since, test)
  local L = ns.L
  if not win then Build() end
  win.shown = { since, test } -- worked out and drawn anew when news or bank data arrive (below)
  local money = UI.BankMoney
  local guild = ns.Try(rawget(_G, "GetGuildInfo"), "player")
  local date = rawget(_G, "date") or os.date
  local when = date(ns.DateFormat(true) .. ", %H:%M", since)
  -- (a test is no visit: it names the start of its 48 hours)
  win.Since:SetText((test and L.AWAY_SINCE_TEST or L.AWAY_SINCE):format(ns.Anon.Guild(guild or ""), when, Ago(since)))
  win.Test:SetText(test and L.AWAY_TEST_NOTE or "")

  local tiles = win.Tiles
  for _, tile in pairs(tiles) do -- the tiles and statics follow the mode live at every show
    AwayInk(tile.Label, "soft")
    AwayInk(tile.Value, "heading")
    AwayInk(tile.Line, "muted")
  end
  AwayInk(win.Since, "soft")
  AwayInk(win.Test, "soft")
  AwayInk(win.ShowLabel, "heading")
  AwayInk(win.BankTitle, "heading")
  AwayInk(win.BankText, "heading")
  Count(tiles.joined, s.joined, s.invited > 0 and L.AWAY_LINE_INVITED:format(s.invited) or nil, GREEN)
  local removed = 0
  for _, e in ipairs(s.list.left) do if e.kind == "remove" then removed = removed + 1 end end
  Count(tiles.left, s.left, removed > 0 and L.AWAY_LINE_REMOVED:format(removed) or nil, RED)
  Count(tiles.promoted, s.promoted, s.demoted > 0 and L.AWAY_LINE_DEMOTED:format(s.demoted) or nil, GOLD_HEX)
  local at60 = 0
  for _, m in ipairs(ns.Roster.Members()) do if (m.level or 0) >= 60 then at60 = at60 + 1 end end
  Count(tiles.levels, s.levels, L.AWAY_LINE_AT60:format(at60), GOLD_HEX)
  local zone, inZone = ns.Away.TopZone(s)
  Count(tiles.loot, s.loot, zone and L.AWAY_LINE_ZONE:format(inZone, zone) or nil,
    "|cff" .. EPIC)
  local net = s.goldIn - s.goldOut
  tiles.gold.Value:SetText((net == 0 and (s.goldIn == 0)) and (GREY .. "0|r")
    or ((net >= 0 and GREEN .. "+" or RED .. "-") .. "|r" .. money(math.abs(net))))
  tiles.gold.Line:SetText(s.repairs > 0 and (GREY .. L.AWAY_LINE_REPAIRS:format(money(s.repairs)) .. "|r") or "")

  -- who came and went, then the ranks
  local people = {}
  for _, e in ipairs(s.list.joined) do
    local m = ns.Roster.Find(e.name)
    people[#people + 1] = { name = e.name, mark = "join", at = e.at,
      what = m and m.level and (GREY .. L.AWAY_LEVEL:format(m.level) .. "|r") or nil }
  end
  for _, e in ipairs(s.list.left) do
    people[#people + 1] = { name = e.name, mark = e.kind, at = e.at,
      what = GREY .. (e.kind == "remove" and L.AWAY_REMOVED_BY:format(NameText(e.by)) .. GREY or L.AWAY_QUIT) .. "|r" }
  end
  if #s.list.ranks > 0 then
    people[#people + 1] = { head = L.AWAY_RANKS }
    for _, e in ipairs(s.list.ranks) do
      people[#people + 1] = { name = e.name, mark = e.up and "promote" or "demote", at = e.at,
        what = (e.up and L.AWAY_PROMOTED_TO or L.AWAY_DEMOTED_TO):format("|cffffff3c" .. ns.Anon.Rank(e.rank or "?") .. "|r") }
    end
  end
  win.People:Fill(people)

  -- what was reached and looted
  local deeds = {}
  for _, e in ipairs(s.list.levels) do
    deeds[#deeds + 1] = { name = e.name, mark = "level", at = e.at, what = L.AWAY_REACHED:format(e.i or 60) }
  end
  -- the loot before the legacy challenges: a guild completes many of those (in game 2026-12-05: eleven in two
  -- days pushed the one epic drop under "and 3 more")
  for _, e in ipairs(s.list.loot) do
    local item = ns.GameNews.ItemName(e.i) or ("item:" .. tostring(e.i))
    deeds[#deeds + 1] = { name = e.name, icon = ns.GameNews.ItemIcon(e.i) or "Interface\\Icons\\INV_Misc_QuestionMark",
      q = e.q, at = e.at, link = "item:" .. tostring(e.i),
      what = "|cff" .. UI.QualityHex(e.q or 4) .. "[" .. item .. "]|r" }
  end
  for _, e in ipairs(s.list.legacy) do
    local title = ns.GameNews.ChallengeName(e.i) or tostring(e.i)
    deeds[#deeds + 1] = { name = e.name, mark = "legacy", at = e.at, what = GOLD_HEX .. "[" .. title .. "]|r" }
  end
  win.Deeds:Fill(deeds)

  -- the bank
  local parts = {}
  if s.goldIn > 0 or s.goldOut > 0 then
    parts[#parts + 1] = GREEN .. "+|r" .. money(s.goldIn) .. "   " .. RED .. "-|r" .. money(s.goldOut)
  end
  if s.itemsIn > 0 or s.itemsOut > 0 then
    parts[#parts + 1] = L.AWAY_BANK_ITEMS:format(s.itemsIn, s.itemsOut)
  end
  if s.topItem and s.topItem.nm then
    parts[#parts + 1] = L.AWAY_BANK_TOP:format(s.topItem.nm, (s.topItem.net > 0 and "+" or "") .. s.topItem.net)
  end
  win.BankText:SetText(#parts > 0 and table.concat(parts, GREY .. "   ·   |r") or (GREY .. L.AWAY_BANK_NONE .. "|r"))

  win.ShowCheck:SetChecked(ns.Away.Mode(ns.Settings()) == "window")
  win:Show()
end

function UI.AwayWindow()
  return win
end

-- Anew while it is open: news other Guildy users still send after the login, the bank's logs, and the
-- name of an item the client did not have yet (Game/News.lua asks for it and fires "NEWS"; the window shows
-- it instead of "item:12345")
local function Redraw()
  if not (win and win:IsShown() and win.shown) then return end
  local since, test = win.shown[1], win.shown[2]
  UI.ShowAway(ns.GameAway.Summary(since), since, test)
end
ns.On("NEWS", Redraw)
ns.On("BANK", Redraw)
