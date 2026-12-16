-- One tile or one title card of a Hall of Fame page, changed where it stands: while the tab is
-- customized, a click on a tile opens this small list right under it (UI/TabFame.lua). A click on an
-- entry puts it in the tile's place; the buttons above the list move the tile or take it away. Opened
-- from the + of the box, a click adds at the end.
-- What a page shows is the player's own: settings.fameTiles[page.key] and settings.fameCards[page.key],
-- else the guild standard's (Core/FameStandard.lua, UI.Fame.Chosen). A change saves the whole row as the
-- player's own.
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
local S = ns.Stats

local WIDTH, HEIGHT = 300, 330

local P = {}
UI.FamePicker = P

local function PageOf(key)
  for _, page in ipairs(S.PAGES) do
    if page.key == key then return page end
  end
  return S.PAGES[1]
end

-- every title by its key, and the page a statistic or title comes from
local titleOf, homeOf
local function Index()
  if titleOf then return end
  titleOf, homeOf = {}, {}
  for _, page in ipairs(S.PAGES) do
    for _, id in ipairs(page.headline) do homeOf[id] = homeOf[id] or page end
    for _, fame in ipairs(page.titles) do
      titleOf[fame.key] = fame
      homeOf[fame.key] = page
      homeOf[fame.stat] = homeOf[fame.stat] or page
    end
  end
end

local function Saved(setting, page)
  return UI.Fame.Chosen(setting, page.key)
end

-- the two rows a page has: what it shows now (ids), what it could show, how an id reads
local KINDS = {
  tiles = {
    setting = "fameTiles", max = S.MAX_TILES, more = "OPTIONS_TILES_MORE",
    list = function(page)
      local list = {}
      for i, id in ipairs(S.Headline(page, Saved("fameTiles", page))) do list[i] = id end
      return list
    end,
    choices = function(page) return S.TileChoices(page) end,
    name = function(id) return UI.Fame.TileName(id) end,
  },
  cards = {
    setting = "fameCards", max = S.MAX_CARDS, more = "OPTIONS_CARDS_MORE",
    list = function(page)
      local list = {}
      for i, fame in ipairs(S.Titles(page, Saved("fameCards", page))) do
        if i <= S.MAX_CARDS then list[i] = fame.key end
      end
      return list
    end,
    choices = function(page)
      local list = {}
      for i, fame in ipairs(S.TitleChoices(page)) do list[i] = fame.key end
      return list
    end,
    name = function(key) return ns.L["FAME_TITLE_" .. key] or key end,
  },
}

local function IndexOf(list, id)
  for i, other in ipairs(list) do
    if other == id then return i end
  end
end

-- what is open: { page, kind, index (nil: adding), anchorOf(index) = the frame to stand under, query }
local state
local window

-- The tiles ("tiles") or title cards ("cards") a page shows, in their order
function P.List(pageKey, kind)
  return KINDS[kind].list(PageOf(pageKey))
end

-- Whether the row has no room for another entry
function P.Full(pageKey, kind)
  return #P.List(pageKey, kind) >= KINDS[kind].max
end

local function Save(page, kind, list)
  local settings = ns.Settings()
  if type(settings[kind.setting]) ~= "table" then settings[kind.setting] = {} end
  settings[kind.setting][page.key] = list
  local view = UI.TabView("fame")
  if view and view.Refresh then ns.SafeCall(view.Refresh, view) end -- the tab shows it at once
end

-- The page's tiles and title cards as the guild standard sets them, else as Guildy ships them
function P.Restore(pageKey)
  local settings = ns.Settings()
  for _, kind in pairs(KINDS) do
    if type(settings[kind.setting]) == "table" then
      settings[kind.setting][pageKey] = nil
      if next(settings[kind.setting]) == nil then settings[kind.setting] = nil end
    end
  end
end

-- The page's tiles and title cards as Guildy ships them, saved as the player's own (while the guild has a
-- standard, the only way back to them)
function P.Shipped(pageKey)
  local page = PageOf(pageKey)
  local settings = ns.Settings()
  local tiles, cards = {}, {}
  for i, id in ipairs(page.headline) do tiles[i] = id end
  for i, fame in ipairs(page.titles) do
    if i <= S.MAX_CARDS then cards[i] = fame.key end
  end
  if type(settings.fameTiles) ~= "table" then settings.fameTiles = {} end
  if type(settings.fameCards) ~= "table" then settings.fameCards = {} end
  settings.fameTiles[page.key], settings.fameCards[page.key] = tiles, cards
end

-- What can go into the place that is open: everything the row does not show yet that matches the
-- search (a part of its name, or of the page or category it comes from)
function P.Items()
  if not state then return {} end
  Index()
  local page, kind = PageOf(state.page), KINDS[state.kind]
  local list = kind.list(page)
  local query = (state.query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local items = {}
  for _, id in ipairs(kind.choices(page)) do
    if not IndexOf(list, id) then
      -- from: the other page it stands on, else its category among all statistics
      local home, from = homeOf[id], nil
      if home then
        if home ~= page then from = ns.L["FAME_PAGE_" .. home.key:upper()] end
      elseif state.kind == "tiles" then
        from = UI.Fame.CategoryName(id)
      end
      local name = kind.name(id)
      if query == "" or (name .. " " .. (from or "")):lower():find(query, 1, true) then
        items[#items + 1] = { id = id, name = name, from = from }
      end
    end
  end
  return items
end

-- Puts an entry into the open place (in the place of what stood there, or at the end when adding)
function P.Choose(id)
  if not state then return end
  local page, kind = PageOf(state.page), KINDS[state.kind]
  local list = kind.list(page)
  if IndexOf(list, id) then return end
  if state.index then
    if not list[state.index] then return end
    list[state.index] = id
  else
    if #list >= kind.max then return end
    list[#list + 1] = id
  end
  P.Hide()
  Save(page, kind, list)
end

-- Moves the open tile one place to the left (-1) or right (1); the list stays open with it
function P.Move(delta)
  if not (state and state.index) then return end
  local page, kind = PageOf(state.page), KINDS[state.kind]
  local list = kind.list(page)
  local to = state.index + delta
  if not list[state.index] or to < 1 or to > #list then return end
  list[state.index], list[to] = list[to], list[state.index]
  state.index = to
  Save(page, kind, list)
  P.Refresh()
end

-- Takes the open tile away (a row keeps at least one)
function P.Remove()
  if not (state and state.index) then return end
  local page, kind = PageOf(state.page), KINDS[state.kind]
  local list = kind.list(page)
  if not list[state.index] or #list <= 1 then return end
  table.remove(list, state.index)
  P.Hide()
  Save(page, kind, list)
end

-- Takes the tile or title card at a place away, whatever is open (the x of its handle)
function P.RemoveAt(pageKey, kind, index)
  local page, row = PageOf(pageKey), KINDS[kind]
  if not row then return end
  local list = row.list(page)
  if not list[index] or #list <= 1 then return end
  table.remove(list, index)
  P.Hide()
  Save(page, row, list)
end

-- Olympus Guild: the picker's own ink, resolved LIVE at every refresh/fill with palette
-- values of our own (the OlyStats pattern). W.Text froze the build-time mode, so the title,
-- the search hint and the list entries stayed near-black on the dark box, and the row
-- tooltip carried white/grey literals. The entry's own page note is inline and keeps its colour.
local function PickerInkRGB(slot)
  if W and W.OlyDark and W.OlyDark() then
    if slot == "muted" then return 0.620, 0.650, 0.690 end
    if slot == "soft" then return 0.580, 0.600, 0.640 end
    return 0.840, 0.850, 0.870
  end
  if slot == "muted" then return 0.450, 0.470, 0.500 end
  if slot == "soft" then return 0.500, 0.520, 0.550 end
  return 0.078, 0.082, 0.090
end
local function PickerInk(text, slot)
  if not text or type(text.SetTextColor) ~= "function" then return end
  pcall(text.SetTextColor, text, PickerInkRGB(slot))
end

local function Build()
  local L = ns.L
  window = ns.Pad.Popup(W.Box(UIParent, 0.05, 0.96))
  ns.OlyTint.Watch(window)
  window:Hide()
  window:SetSize(WIDTH, HEIGHT)
  window:SetFrameStrata("DIALOG")
  if window.SetToplevel then window:SetToplevel(true) end
  window:EnableMouse(true)
  window:SetClampedToScreen(true)
  window.Title = W.Text(window, "GameFontNormal")
  window.Title:SetPoint("TOPLEFT", 10, -10)
  window.Title:SetPoint("RIGHT", -34, 0)
  window.Title:SetJustifyH("LEFT")
  window.Title:SetWordWrap(false)
  window.Close = W.Button(window, "x", function() P.Hide() end, 24, { small = true, pad = 10 })
  window.Close:SetPoint("TOPRIGHT", -4, -4)
  -- what to do with the tile itself
  window.Left = W.Button(window, L.OPTIONS_TILE_LEFT, function() P.Move(-1) end, 80, { small = true })
  window.Left:SetPoint("TOPLEFT", 8, -32)
  window.Right = W.Button(window, L.OPTIONS_TILE_RIGHT, function() P.Move(1) end, 80, { small = true })
  window.Right:SetPoint("LEFT", window.Left, "RIGHT", 4, 0)
  window.RemoveButton = W.Button(window, L.OPTIONS_TILE_REMOVE, function() P.Remove() end, 80, { small = true })
  window.RemoveButton:SetPoint("LEFT", window.Right, "RIGHT", 4, 0)
  local search = W.EditBox(window, WIDTH - 28)
  search.Hint = W.Text(search, "GameFontDisableSmall", L.OPTIONS_TILES_SEARCH)
  search.Hint:SetPoint("LEFT", 2, 0)
  search:SetScript("OnTextChanged", function(self)
    if not state then return end
    state.query = self:GetText() or ""
    self.Hint:SetShown(state.query == "")
    P.Refresh()
  end)
  search:SetScript("OnEnterPressed", search.ClearFocus)
  window.Search = search
  local box = W.Box(window, 0.03, 0.4)
  window.ListBox = box
  window.List = W.ScrollList(box, 20, function(row)
    row:EnableMouse(true)
    row.Text = W.Text(row, "GameFontHighlightSmall")
    row.Text:SetPoint("LEFT", 6, 0)
    row.Text:SetPoint("RIGHT", -4, 0)
    row.Text:SetWordWrap(false)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(0.620, 0.650, 0.690, 0.1)
    row:SetScript("OnMouseUp", function(self) if self.id then P.Choose(self.id) end end)
    -- the page an entry comes from, and for a title its statistic
    row:SetScript("OnEnter", function(self)
      if not (self.id and state) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      local hr, hg, hb = PickerInkRGB("heading") -- the tooltip greys follow the mode live
      local mr, mg, mb = PickerInkRGB("muted")
      GameTooltip:SetText(self.name, hr, hg, hb)
      local fame = state.kind == "cards" and titleOf[self.id]
      if fame then GameTooltip:AddLine(UI.Fame.TileName(fame.stat), hr, hg, hb, true) end
      if self.from then GameTooltip:AddLine(self.from, mr, mg, mb) end
      GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end, function(row, item)
    row.id, row.name, row.from = item.id, item.name, item.from
    row.Text:SetText(item.name .. (item.from and ("  |cff8f8268" .. item.from .. "|r") or ""))
    PickerInk(row.Text, "heading") -- the entries follow the mode live (their page note is inline)
  end)
  window.List:SetPoint("TOPLEFT", 4, -4)
  window.List:SetPoint("BOTTOMRIGHT", -26, 4)
end

-- The list as what is open asks for
function P.Refresh()
  if not (state and window) then return end
  local L = ns.L
  local kind = KINDS[state.kind]
  local list = kind.list(PageOf(state.page))
  local current = state.index and list[state.index]
  if state.index and not current then return P.Hide() end -- (the tile is gone)
  window.Title:SetText(current and kind.name(current) or L[kind.more])
  PickerInk(window.Title, "heading") -- the window's texts follow the mode live
  PickerInk(window.Search.Hint, "soft")
  PickerInk(window.Search, "heading")
  for _, button in ipairs({ window.Left, window.Right, window.RemoveButton }) do button:SetShown(current ~= nil) end
  if current then
    window.Left:SetEnabled(state.index > 1)
    window.Right:SetEnabled(state.index < #list)
    window.RemoveButton:SetEnabled(#list > 1)
  end
  local top = current and -60 or -34
  window.Search:ClearAllPoints()
  window.Search:SetPoint("TOPLEFT", 14, top)
  window.ListBox:ClearAllPoints()
  window.ListBox:SetPoint("TOPLEFT", 8, top - 26)
  window.ListBox:SetPoint("BOTTOMRIGHT", -8, 8)
  window.List:SetItems(P.Items())
  -- right under what it changes (the tile may have moved)
  local anchor = state.anchorOf and state.anchorOf(state.index)
  window:ClearAllPoints()
  if anchor then
    window:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    -- as large as Guildy shows itself (the window hangs under the screen, not under Guildy)
    local own = anchor.GetEffectiveScale and anchor:GetEffectiveScale()
    local base = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
    if window.SetScale and type(own) == "number" and type(base) == "number" and own > 0 and base > 0 then window:SetScale(own / base) end
  else
    window:SetPoint("CENTER", UI.frame or UIParent, "CENTER", 0, 0)
  end
end

-- Opens the list for one tile or title card of a page (kind: "tiles" or "cards"; index: its place in
-- the row, nil to add one at the end). anchorOf(index) gives the frame it stands under.
-- A second click on what is open closes it.
function P.Open(pageKey, kind, index, anchorOf)
  if not KINDS[kind] then return end
  if state and state.page == pageKey and state.kind == kind and state.index == index then return P.Hide() end
  if not index and P.Full(pageKey, kind) then return end
  if not window then Build() end
  Index()
  state = { page = pageKey, kind = kind, index = index, anchorOf = anchorOf, query = "" }
  window.Search:SetText("")
  window.Search.Hint:Show()
  window:Show()
  P.Refresh()
end

function P.Hide()
  if not state then return end
  state = nil
  if window then window:Hide() end
  local view = UI.TabView("fame")
  if view and view.board then view.board:LayoutParts() end -- (no tile is marked as open any more)
end

-- The tab shows a page (nil: none to change tiles on): a list open for another one closes
function P.Follow(pageKey)
  if state and state.page ~= pageKey then P.Hide() end
end

-- What is open ({ page, kind, index }), nil while the list is closed; and the window once it was built
function P.State()
  return state, window
end
