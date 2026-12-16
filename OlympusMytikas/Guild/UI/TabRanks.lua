-- Ranks tab: every guild rank with its member count and, for the selected rank, which permissions it
-- has (read with C_GuildInfo.GuildControlGetRankFlags, allowed for everyone) and who holds it. The guild master edits
-- ranks and permissions in Blizzard's rank editor, which Guildy opens over the right half of this tab
-- (UI/Commands.lua explains why it has to be Blizzard's).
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
-- our own (the OlyStats pattern). W.Text froze the build-time mode's colours, so the title, the
-- rank names and counts, the Permissions/Members headings and the holder levels stayed
-- near-black on the dark cards (the class-coloured names read fine: their colour is inline).
-- These literals are the palette's heading/sub values (UI/Widgets.lua W.OLY), kept here so a
-- stale or corrupted shared table can never darken them; colours of their own stay untouched.
local function RankInkRGB(slot)
  if W and W.OlyDark and W.OlyDark() then
    if slot == "muted" then return 0.620, 0.650, 0.690 end
    if slot == "soft" then return 0.580, 0.600, 0.640 end
    return 0.840, 0.850, 0.870
  end
  if slot == "muted" then return 0.450, 0.470, 0.500 end
  if slot == "soft" then return 0.500, 0.520, 0.550 end
  return 0.078, 0.082, 0.090
end
local function RankInk(text, slot)
  if not text or type(text.SetTextColor) ~= "function" then return end
  pcall(text.SetTextColor, text, RankInkRGB(slot))
end

local UI = ns.UI

local NUM_FLAGS = 21
local OBSOLETE = { [14] = true }

-- { {index, name, count} } with index 1 = guild master
local function Ranks()
  local list = {}
  local num = ns.Try(rawget(_G, "GuildControlGetNumRanks")) or 0
  local counts = {}
  for _, m in ipairs(ns.Roster.Members()) do
    if type(m.rankIndex) == "number" then counts[m.rankIndex + 1] = (counts[m.rankIndex + 1] or 0) + 1 end
  end
  for i = 1, num do
    list[i] = { index = i, name = ns.Anon.Rank(ns.Try(rawget(_G, "GuildControlGetRankName"), i) or tostring(i), i - 1), count = counts[i] or 0 }
  end
  return list
end

-- { {label, on} } for rank index
local function Permissions(index)
  local getFlags = C_GuildInfo and C_GuildInfo.GuildControlGetRankFlags
  local flags = getFlags and ns.Try(getFlags, index)
  if type(flags) ~= "table" then return nil end
  local list = {}
  for i = 1, NUM_FLAGS do
    local label = rawget(_G, "GUILDCONTROL_OPTION" .. i)
    if label and not OBSOLETE[i] then list[#list + 1] = { label = label, on = flags[i] and true or false } end
  end
  return list
end

local function Build(panel)
  local L = ns.L
  ns.OlyTint.Watch(panel)
  local view = { selected = nil }

  -- rank list
  local page = W.Page(panel)
  panel = page.Body
  local ranks = W.Box(panel)
  ranks:SetPoint("TOPLEFT", 0, 0)
  ranks:SetPoint("BOTTOM", 0, 0)
  ranks:SetWidth(W.SIDE)
  local ranksTitle = W.Text(ranks, "GameFontNormal", L.RANKS)
  ranksTitle:SetPoint("TOPLEFT", 10, -8)
  view.List = W.ScrollList(ranks, 22, function(row)
    row.Selected = row:CreateTexture(nil, "BACKGROUND")
    row.Selected:SetAllPoints()
    row.Selected:SetColorTexture(0.620, 0.650, 0.690, 0.18)
    row.Name = W.Text(row, "GameFontHighlight")
    row.Name:SetPoint("LEFT", 6, 0)
    row.Name:SetPoint("RIGHT", -60, 0)
    row.Name:SetWordWrap(false)
    row.Count = W.Text(row, "GameFontDisableSmall")
    row.Count:SetPoint("RIGHT", -6, 0)
    row.Count:SetJustifyH("RIGHT")
    row:EnableMouse(true)
    row:SetScript("OnMouseUp", function(self)
      view.selected = self.rank and self.rank.index
      view:Refresh()
    end)
  end, function(row, rank)
    row.rank = rank
    row.Name:SetText(rank.index .. ". " .. rank.name)
    row.Count:SetText(rank.count == 1 and L.RANK_MEMBERS_ONE or L.RANK_MEMBERS:format(rank.count))
    RankInk(row.Name, "heading") -- the rank name follows the mode live, not the build-time one
    RankInk(row.Count, "soft")
    row.Selected:SetShown(view.selected == rank.index)
  end)
  view.List:SetPoint("TOPLEFT", 8, -28)
  view.List:SetPoint("BOTTOMRIGHT", -28, 8)

  -- permissions of the selected rank
  local perms = W.Box(panel)
  perms:SetPoint("TOPLEFT", ranks, "TOPRIGHT", 8, 0)
  perms:SetPoint("BOTTOMRIGHT", 0, 0)
  view.PermsBox = perms
  view.PermsTitle = W.Text(perms, "GameFontNormal")
  view.PermsTitle:SetPoint("TOPLEFT", 10, -8)
  view.PermsTitle:SetPoint("RIGHT", -10, 0)
  view.PermsTitle:SetWordWrap(false)
  view.Lines = {}
  for i = 1, NUM_FLAGS do
    local line = ns.CreateFrame("Frame", nil, perms)
    line:SetSize(240, 18)
    local column, rowIndex = (i - 1) % 2, math.floor((i - 1) / 2)
    line:SetPoint("TOPLEFT", 10 + column * 250, -30 - rowIndex * 20)
    line.Icon = line:CreateTexture(nil, "ARTWORK")
    line.Icon:SetSize(14, 14)
    line.Icon:SetPoint("LEFT", 0, 0)
    line.Text = W.Text(line, "GameFontHighlightSmall")
    line.Text:SetPoint("LEFT", line.Icon, "RIGHT", 4, 0)
    line.Text:SetPoint("RIGHT", 0, 0)
    line.Text:SetWordWrap(false)
    view.Lines[i] = line
  end
  view.NoPerms = W.Text(perms, "GameFontDisable", L.RANK_NO_PERMISSIONS)
  view.NoPerms:SetPoint("TOPLEFT", 10, -30)

  -- members of the selected rank (online first, then by name); a click opens them in the members tab
  view.MembersTitle = W.Text(perms, "GameFontNormal")
  view.MembersTitle:SetPoint("TOPLEFT", 10, -30 - math.ceil(NUM_FLAGS / 2) * 20 - 6)
  view.Members = W.ScrollList(perms, 18, function(row)
    row.Name = W.Text(row, "GameFontHighlightSmall")
    row.Name:SetPoint("LEFT", 4, 0)
    row.Name:SetWidth(180)
    row.Name:SetWordWrap(false)
    row.Level = W.Text(row, "GameFontHighlightSmall")
    row.Level:SetPoint("LEFT", 190, 0)
    row.Level:SetWidth(40)
    row.Zone = W.Text(row, "GameFontDisableSmall")
    row.Zone:SetPoint("LEFT", 236, 0)
    row.Zone:SetPoint("RIGHT", -90, 0)
    row.Zone:SetWordWrap(false)
    row.When = W.Text(row, "GameFontDisableSmall")
    row.When:SetPoint("RIGHT", -4, 0)
    row.When:SetJustifyH("RIGHT")
    row:EnableMouse(true)
    row.Highlight = row:CreateTexture(nil, "HIGHLIGHT")
    row.Highlight:SetAllPoints()
    row.Highlight:SetColorTexture(1, 1, 1, 0.08)
    row:SetScript("OnMouseUp", function(self) if self.member then UI.ShowMember(self.member) end end)
    row:SetScript("OnEnter", function(self) if self.member then UI.MemberTooltip(self, self.member) end end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end, function(row, m)
    row.member = m
    row.Name:SetText(W.ClassName(m.name, m.classFile))
    row.Level:SetText(m.level or "")
    row.Zone:SetText(m.online and (m.zone or "") or "")
    row.When:SetText(ns.Roster.LastOnlineText(m))
    RankInk(row.Level, "heading") -- plain texts (the level above all) follow the mode live
    RankInk(row.Zone, "soft")
    RankInk(row.When, "soft")
  end)
  view.Members:SetPoint("TOPLEFT", view.MembersTitle, "BOTTOMLEFT", -2, -6)
  view.Members:SetPoint("BOTTOMRIGHT", -28, 8)

  -- guild master: Blizzard's rank editor over this box
  view.Edit = W.Button(page.Bar, L.RANKS_EDIT, nil, 150, { small = true })
  page:Right(view.Edit)
  local function Place(editor)
    editor:ClearAllPoints()
    editor:SetPoint("TOPRIGHT", perms, "TOPRIGHT", 0, 0)
  end
  UI.SecureAction(view.Edit, function() return UI.Action.RankEditor(Place) end, L.RANKS_EDIT_TIP,
    function() ns.Print(L.BLIZZARD_PART_MISSING) end)
  -- who is not the guild master has no button in the toolbar: the reason stands there
  view.Hint = page:Left(W.Text(page.Bar, "GameFontDisableSmall", L.RANKS_READONLY), 2)

  function view:Refresh()
    RankInk(ranksTitle, "heading") -- the headings and hints follow the mode live
    RankInk(self.PermsTitle, "heading")
    RankInk(self.MembersTitle, "heading")
    RankInk(self.NoPerms, "soft")
    RankInk(self.Hint, "soft")
    local list = Ranks()
    if not self.selected or not list[self.selected] then
      -- the player's own rank (GetGuildInfo's index is 0-based)
      local _, _, myRank = ns.Try(GetGuildInfo, "player")
      self.selected = (type(myRank) == "number" and list[myRank + 1]) and (myRank + 1) or (list[1] and 1)
    end
    self.List:SetItems(list)
    local rank = self.selected and list[self.selected]
    self.PermsTitle:SetText(rank and L.RANK_PERMISSIONS:format(rank.name) or "")
    local permissions = rank and Permissions(rank.index)
    for i, line in ipairs(self.Lines) do
      local p = permissions and permissions[i]
      line:SetShown(p ~= nil)
      if p then
        line.Icon:SetTexture(p.on and W.ICON_YES or W.ICON_NO)
        line.Icon:SetDesaturated(not p.on)
        line.Icon:SetAlpha(p.on and 1 or 0.5)
        line.Text:SetText(p.label)
        RankInk(line.Text, p.on and "heading" or "soft") -- on = ink, off = soft, in the current mode (white vanished on light)
      end
    end
    self.NoPerms:SetShown(rank ~= nil and permissions == nil)

    local holders = {}
    for _, m in ipairs(ns.Roster.Members()) do
      if rank and m.rankIndex == rank.index - 1 then holders[#holders + 1] = m end
    end
    table.sort(holders, function(a, b)
      if a.online ~= b.online then return a.online end
      return (a.name or "") < (b.name or "")
    end)
    self.MembersTitle:SetText(rank and L.RANK_HOLDERS:format(rank.name, #holders) or "")
    self.Members:SetItems(holders)
    local leader = ns.Roster.Can().leader
    self.Edit:SetShown(leader)
    self.Hint:SetShown(not leader)
  end

  function view:OnHide()
    UI.Action.CloseRankEditor()
  end

  return view
end

UI.RegisterTab("ranks", 9, "TAB_RANKS", Build)
