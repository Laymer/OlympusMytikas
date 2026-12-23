-- The Guildy window: ButtonFrameTemplate with portrait, side tabs, the tab content area and bottom
-- tabs. Resizable via a grip; size and position are saved. Opening selects the tab that was open last
-- in this session; every login or reload starts on the chat tab.
--
-- Guildy lives inside Blizzard's guild window (CommunitiesFrame): J, the guild micro button and
-- Escape open and close Blizzard's window as always, and Guildy's window is a child of it, drawn on
-- top while Blizzard's own drawing is at alpha 0. Blizzard's window lies under Guildy's (same top left
-- corner, covered by it) at a lower frame level. So Blizzard's own frames (note boxes, invite button, text
-- editor) are part of the same window and can be laid over Guildy's controls: on Forever the parts of
-- a window are drawn and hit at the strata of the window itself, so a Blizzard frame could never lie
-- over a separate Guildy window (found in game 2026-11-09). Blizzard's window is only ever opened and
-- closed by Blizzard's own code (key binding, micro button, its close button), so it stays untainted.
local _, ns = ...
local W = ns.Widgets

local UI = {}
ns.UI = UI

-- Guildy's frame level above Blizzard's window: above all of its parts (its chat edit box sits at 1200,
-- the member panel at 1000), so none of them catches a click meant for Guildy
local LEVEL_ABOVE_HOST = 1300
local HOST_DIALOGS = { "NotificationSettingsDialog", "EditStreamDialog" }

local tabs = {}      -- {key, label, builder, button, panel, view}
local byKey = {}
local frame
local current
local openingGuide -- SelectTab will activate it once after the frame is visible
local blizzardMode -- the player asked for Blizzard's own window (UI.ShowBlizzard) until it closes
local placingHost  -- Guildy itself is moving Blizzard's window (its hooks ignore that)
local hostGeometry -- Blizzard's window's anchors and size before Guildy moved it
local returnTab    -- side tab on Blizzard's own window back to Guildy (UI.ShowBlizzard)
local lockdownTold -- the hint for Blizzard's window in battlegrounds was printed (HookHost)
local lastTab -- this session's; the first opening after a login or reload goes to UI.StartTab()
local noGuild, forcedCommunities -- without a guild only the communities (UpdateGuildState)
local directMode -- command/minimap opening, without a Blizzard parent
local bankMode, tabBeforeBank    -- shown at the guild banker without Blizzard's window (UI.ShowAtBank)

local page    -- a page shown instead of a tab (UI.ShowPage); kept while the window is closed, so
              -- opening it again in this session comes back to the page

-- overview needs ~520 px height; the Hall of Fame's dungeon table needs ~1130 px width for all 32
-- dungeons and raids at 26 px each (UI/TabFame.lua)
-- no fixed upper limit: the window may be as large as the screen (the grip stops there, UI/Widgets.lua),
-- which gives the boards of the tabs more room on a large monitor
UI.MIN_W, UI.MIN_H, UI.MAX_W, UI.MAX_H = 1130, 560, 4000, 2400

-- Tab modules call this at load time; builder(panel) returns a view with Refresh(event) and optional
-- OnShow() / OnHide(). side: no button in the bottom row (reached by a side tab, the communities)
-- label: the key of the tab's name (the text is read when the window is built, in the language then in force)
function UI.RegisterTab(key, order, label, builder, side)
  local tab = { key = key, order = order, label = label, builder = builder, side = side }
  tabs[#tabs + 1] = tab
  byKey[key] = tab
  table.sort(tabs, function(a, b) return a.order < b.order end)
end

-- The tab the first opening after a login or reload shows (settings.startTab, Options, General): a tab's
-- key, or "last" for the tab the window was left on, also in an earlier session (settings.leftTab, kept
-- only while "last" is chosen; settings.lastTab of older versions is dropped by Core/Store.lua).
-- Chat when nothing (else that exists) is chosen. Opening the window again in a session comes back to
-- where it was left, whatever is chosen.
function UI.StartTab()
  local settings = ns.Settings()
  local key = settings.startTab
  if key == "last" then key = settings.leftTab end
  local tab = type(key) == "string" and byKey[key]
  return (tab and not tab.side) and key or "chat"
end

-- Selects tab key: at once while the window is shown, else Guildy opens on it with the next J (the window
-- after a login, UI/Away.lua: Blizzard's guild window cannot be opened from addon code)
function UI.SelectTabLater(key)
  if not byKey[key] then return end
  if frame and frame:IsVisible() then
    UI.SelectTab(key)
    return
  end
  if page then
    page:Hide()
    page = nil
  end
  lastTab = key
end

-- The tabs of the bottom row in their order: { key, label } (label: the key of the name)
function UI.GuildTabs()
  local list = {}
  for _, tab in ipairs(tabs) do
    if not tab.side then list[#list + 1] = { key = tab.key, label = tab.label } end
  end
  return list
end

-- Blizzard's guild window, Guildy's host (load on demand: nil until the player opened it once)
local function Host()
  return rawget(_G, "CommunitiesFrame")
end
UI.Host = Host

-- Blizzard's window under Guildy's top left corner. Its size stays Blizzard's (814 x 426, always
-- smaller than Guildy's minimum): it is one of Blizzard's managed panels, which lay out by width. By
-- coordinates, never anchored to Guildy's frame (Guildy is its child).
-- A few units below Guildy's top edge: Blizzard's close and minimize buttons stand 3 units above its
-- window and, invisible at alpha 0, took clicks just above Guildy's title bar (GitHub issue #5,
-- measured with /guildy holes 2026-12-07). Guildy is taller than Blizzard's window by far.
UI.HOST_DROP = 8
local function PlaceHost()
  local host = Host()
  if directMode or bankMode or not (host and frame) or blizzardMode then return end
  local left, top = frame:GetLeft(), frame:GetTop()
  if not (left and top) then return end
  -- Guildy's corner is in its own units: with a size of its own (UI.SetScale) they differ from the host's
  local scale = frame.GetScale and frame:GetScale()
  if type(scale) == "number" and scale > 0 then left, top = left * scale, top * scale end
  placingHost = true
  host:ClearAllPoints()
  host:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top - UI.HOST_DROP)
  placingHost = false
  if UI.Notes and UI.Notes.Follow then UI.Notes.Follow() end -- Blizzard's member panel beside Guildy
  UI.ScheduleHostCheck()
end
UI.PlaceHost = PlaceHost

-- An addon that moves windows (EnhanceQoL's Mover, GitHub issue #5, 2026-12-09) puts Blizzard's window
-- back where the player once dragged it, after Guildy placed it. Under Guildy nothing shows; once Guildy
-- is dragged elsewhere the invisible window swallows the clicks there. One frame after each placing
-- Guildy looks (UI.Holes): what sticks out is placed once more, and what still sticks out after that
-- takes no mouse until Blizzard's window shows itself or closes (UI.RestoreHostMouse).
local hostCheckDue, hostRetried = false, false
local mutedHost = {} -- frame -> true: mouse switched off by Guildy
function UI.MuteHostHoles(found)
  if InCombatLockdown() then return end
  for _, hole in ipairs(found) do
    local f = hole.frame
    if f.IsMouseEnabled and f:IsMouseEnabled() and not (f.IsProtected and f:IsProtected()) then
      f:EnableMouse(false)
      mutedHost[f] = true
    end
  end
end

function UI.RestoreHostMouse()
  if InCombatLockdown() then return end
  for f in pairs(mutedHost) do
    f:EnableMouse(true)
    mutedHost[f] = nil
  end
end

function UI.CheckHost()
  hostCheckDue = false
  if directMode or bankMode or blizzardMode or not (frame and frame:IsVisible()) or not UI.Holes then return end
  local found = UI.Holes()
  if not found or #found == 0 then
    hostRetried = false
    return
  end
  if not hostRetried then
    hostRetried = true
    PlaceHost() -- checks again one frame later
    return
  end
  hostRetried = false
  UI.MuteHostHoles(found)
end

function UI.ScheduleHostCheck()
  if hostCheckDue then return end
  hostCheckDue = true
  C_Timer.After(0, function() ns.SafeCall(UI.CheckHost) end)
end

local function SavePosition()
  local settings = ns.Settings()
  local point, _, relPoint, x, y = frame:GetPoint(1)
  settings.point = { point, relPoint, x, y }
  settings.width, settings.height = frame:GetWidth(), frame:GetHeight()
end

-- Size of the whole window, texts included ---------------------------------------------------------------
-- Guildy's texts are the game's own small fonts in a layout made for them, so "larger text" is the
-- window as a whole made larger (settings.scale, nil: as the game draws it). Only sizes at which the
-- smallest window still fits the screen can be chosen (the slider in the options ends there).
UI.SCALE_MIN, UI.SCALE_MAX, UI.SCALE_STEP = 0.8, 1.5, 0.02

function UI.Scale()
  local scale = ns.Settings().scale
  if type(scale) ~= "number" or scale < 0.5 or scale > 2 then return 1 end
  return scale
end

-- Screen units (UIParent's) per unit of Guildy's window at scale 1: its host may have a scale of its own
local function HostScale()
  local own = frame and frame.GetEffectiveScale and frame:GetEffectiveScale()
  local set = frame and frame.GetScale and frame:GetScale()
  local base = UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
  if type(own) ~= "number" or type(set) ~= "number" or type(base) ~= "number" or set <= 0 or base <= 0 then return 1 end
  return own / set / base
end

-- The largest scale at which the window at its smallest size still fits the screen (at least 1)
function UI.MaxScale()
  local screenW, screenH = UIParent:GetWidth(), UIParent:GetHeight()
  if type(screenW) ~= "number" or type(screenH) ~= "number" then return 1 end
  local host = HostScale()
  return math.max(1, math.min((screenW - 80) / (UI.MIN_W * host), (screenH - 20) / (UI.MIN_H * host)))
end

-- The window no larger than the screen at the scale in force
local function FitScreen()
  local screenW, screenH = UIParent:GetWidth(), UIParent:GetHeight()
  if type(screenW) ~= "number" or type(screenH) ~= "number" then return end
  local unit = HostScale() * UI.Scale()
  local maxW, maxH = math.max(UI.MIN_W, (screenW - 80) / unit), math.max(UI.MIN_H, (screenH - 20) / unit)
  local width, height = frame:GetWidth(), frame:GetHeight()
  if width > maxW or height > maxH then frame:SetSize(math.min(width, maxW), math.min(height, maxH)) end
end

local function ApplyBounds()
  if frame.SetResizeBounds then
    frame:SetResizeBounds(UI.MIN_W, UI.MIN_H, UI.MAX_W, UI.MAX_H)
  else
    if frame.SetMinResize then frame:SetMinResize(UI.MIN_W, UI.MIN_H) end
    if frame.SetMaxResize then frame:SetMaxResize(UI.MAX_W, UI.MAX_H) end
  end
end

-- Side tab exactly like the ones on Blizzard's profession window (LargeSideTabButtonTemplate: rounded tab
-- art, gold frame when selected, hover art), sitting outside the right edge. Falls back to the classic
-- spellbook side tab when the template is missing. tab.sideTab marks it for tooltips beside the tab.
local function SideTab(parent, texture, tooltip, onClick)
  local ok, tab = pcall(ns.CreateFrame, "Frame", nil, parent, "LargeSideTabButtonTemplate")
  if ok and tab and tab.Icon then
    tab.tooltipText = tooltip
    if tab.SetFillToInterior then tab:SetFillToInterior(true) end
    if texture then tab.Icon:SetTexture(texture) end
    if tab.SetCustomOnMouseUpHandler then
      tab:SetCustomOnMouseUpHandler(function(self, button, upInside)
        if button == "LeftButton" and upInside ~= false and onClick then onClick(self) end
      end)
    end
    -- (Blizzard's tab art also with EllesmereUI's look: it leaves the side tabs of its own windows as they are)
    -- lit from the outside while the secure overlay covers it (UI/Commands.lua)
    function tab:SetHover(on)
      if not self.HighlightTexture then return end
      self.HighlightTexture:SetDrawLayer(on and "OVERLAY" or "HIGHLIGHT")
      self.HighlightTexture:SetShown(true)
    end
  else
    tab = ns.CreateFrame("CheckButton", nil, parent)
    tab:SetSize(32, 32)
    local back = tab:CreateTexture(nil, "BACKGROUND")
    back:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
    back:SetSize(64, 64)
    back:SetPoint("TOPLEFT", -3, 11)
    tab.Icon = tab:CreateTexture(nil, "ARTWORK")
    tab.Icon:SetAllPoints()
    if texture then tab.Icon:SetTexture(texture) end
    tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    tab:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight", "ADD")
    tab:SetScript("OnClick", function(self)
      self:SetChecked(self.keepChecked or false)
      if onClick then onClick(self) end
    end)
    W.Tooltip(tab, tooltip)
  end
  ns.Skin.Apply("SideTab", tab) -- Mytikas: our flat side-tab look (UI/Skin.lua)
  tab.sideTab = true
  return tab
end

-- Icon of the communities side tab: the first one this client has
local COMMUNITIES_ICONS = {
  "Interface\\Icons\\Achievement_GuildPerk_HaveGroup WillTravel",
  "Interface\\Icons\\INV_Misc_GroupLooking",
  "Interface\\Icons\\INV_Letter_15",
}
function UI.CommunitiesIcon()
  for _, icon in ipairs(COMMUNITIES_ICONS) do
    if W.TextureExists(icon) then return icon end
  end
  return COMMUNITIES_ICONS[#COMMUNITIES_ICONS]
end

-- Mytikas: the side tab's icon spot carries OUR badge too (W.LOGO, the roundel with the
-- guild's mountain art), clipped by the tab's own mask where one exists. The drawn tabard crops
-- are out: one flat full-square texture, no tabard art anywhere in it.
local function TabEmblem(tab)
  local size = 46
  local bg = tab:CreateTexture(nil, "ARTWORK", nil, 2)
  bg:SetTexture(W.LOGO)
  bg:SetSize(size, size)
  bg:SetPoint("CENTER", tab.Icon, "CENTER")
  if tab.Mask then bg:AddMaskTexture(tab.Mask) end
  local holder = { Background = bg, Emblem = bg, Border = bg }
  function holder:Update()
    self.ok = true -- (our badge shows whatever the guild's tabard is: it IS our look)
    for _, texture in ipairs({ self.Background, self.Emblem, self.Border }) do texture:SetShown(true) end
    tab.Icon:SetShown(false)
  end
  holder:Update()
  return holder
end

-- Mytikas: the drawn guild tabard is out - the portrait spot carries OUR badge instead
-- (W.LOGO, the roundel with the guild's mountain art the addon list uses). One flat full-square
-- texture behind the portrait's round mask; no tabard crops, no drawn emblem over it, no slicing. holder.ok stays true for good (the badge is ours whatever the guild's tabard is).
function UI.GuildEmblem(parent, size)
  local holder = ns.CreateFrame("Frame", nil, parent)
  holder:SetSize(size, size)
  holder.Background = holder:CreateTexture(nil, "BACKGROUND", nil, 1)
  holder.Background:SetTexture(W.LOGO)
  holder.Background:SetAllPoints()
  local mask = holder.CreateMaskTexture and holder:CreateMaskTexture()
  if mask then
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints()
    holder.Background:AddMaskTexture(mask)
  end
  function holder:Update()
    self.ok = true
    self:SetShown(self.ok)
  end
  holder:Update()
  return holder
end

local function UpdateTitle()
  -- Mytikas: one clean line of branding - the guild name in the title bar doubled the
  -- brand (the window reads "Mytikas" twice, side by side); the emblem in the portrait
  -- already carries the guild's own crest
  local title = "Mytikas"
  if frame.SetTitle then frame:SetTitle(title) elseif frame.TitleText then frame.TitleText:SetText(title) end
  -- Mytikas: the token header (emblem mode, Whitepaper.lua) in this one-line title bar -
  -- the title at the emblem's right in our bold face at our page-title size, in our heading
  -- ink, one line over the hairline. 
  local titleText = rawget(frame, "TitleText")
  if titleText then
    pcall(titleText.ClearAllPoints, titleText)
    pcall(titleText.SetPoint, titleText, "TOPLEFT", frame, "TOPLEFT", 70, -7)
    if not pcall(titleText.SetFont, titleText, W.OLY_BOLD or "Fonts\\2002B.TTF", 18) then
      local f = select(1, titleText:GetFont())
      if f then pcall(titleText.SetFont, titleText, f, 18) end
    end
    local mode = W.OLY.dark
    local heading = mode and mode.heading or { 0.840, 0.850, 0.870 }
    pcall(titleText.SetTextColor, titleText, heading[1], heading[2], heading[3])
  end
  if frame.Emblem then frame.Emblem:Update() end
  if frame.GuildTab and frame.GuildTab.Emblem then frame.GuildTab.Emblem:Update() end
end

-- The shown tab is hidden: it lets go of what it watched (club streams)
local function TellHidden()
  -- with a page open the tab was already told it is hidden
  if not page and current and current.view and current.view.OnHide then ns.SafeCall(current.view.OnHide, current.view) end
  if ns.Chat then ns.Chat.Focus(false) end
end

-- The version text in the window's title bar; a newer release in the guild is said in the chat once
-- per session (and again when a still newer one shows up)
local announced
function UI.UpdateVersion()
  local L = ns.L
  local newer = ns.Sync and ns.Sync.NewerVersion()
  if frame and frame.Version then
    -- Mytikas: the number alone in the title bar (the update note lives in the tooltip below)
    local text = ns.Version()
    frame.Version.Text:SetText(text)
    -- only as wide as its text: the rest of the title bar stays free for dragging the window
    frame.Version:SetWidth(math.max(40, (frame.Version.Text:GetStringWidth() or 0) + 4))
  end
  if newer and announced ~= newer then
    announced = newer
    ns.Print(L.UPDATE_CHAT:format(newer, ns.Version()))
  end
end

-- Register before the guild tabs so the entry point stays beside the emblem.
UI.RegisterTab("mytikas", 0, "Mytikas", ns.BuildMytikasView)

local function DirectMode(on)
  directMode = on
  -- Escape belongs to Blizzard again as soon as the window is embedded.
  if not UISpecialFrames then return end
  for i = #UISpecialFrames, 1, -1 do
    if UISpecialFrames[i] == "GuildyFrame" then table.remove(UISpecialFrames, i) end
  end
  if on then UISpecialFrames[#UISpecialFrames + 1] = "GuildyFrame" end
end

local function FitTabs()
  -- Reserve the measured label first. Scaling the entire chip proportionally
  -- used to take more than the padding from the longest translated names.
  local count, text, padding = 0, 0, 0
  for _, tab in ipairs(tabs) do
    if tab.button then
      local label = tab.button:GetFontString()
      if label and not tab.font then
        local face, size, flags = label:GetFont()
        if face and size then tab.font = { face, size, flags } end
      end
      if not tab.textWidth then
        tab.textWidth = math.ceil(label and label:GetStringWidth() or 68)
        tab.padding = math.max(20, 52 - tab.textWidth)
      end
      count, text, padding = count + 1, text + tab.textWidth, padding + tab.padding
    end
  end
  if count == 0 then return end
  local available = frame:GetWidth() - 80 - count * 4
  local scale = math.min(1, (available - count * 6) / math.max(1, text))
  local space = math.min(1, math.max(0, available - count * 6 - text) / (padding - count * 6))
  for _, tab in ipairs(tabs) do
    if tab.button then
      local width = math.floor(tab.textWidth * scale + 6 + (tab.padding - 6) * space)
      tab.button:SetWidth(width)
      if tab.font and tab.scale ~= scale then
        local font = tab.font
        tab.button:GetFontString():SetFont(font[1], math.max(9, math.floor(font[2] * scale)), font[3])
        tab.scale = scale
      end
    end
  end
end

local function Build()
  frame = ns.CreateFrame("Frame", "GuildyFrame", Host() or UIParent, "ButtonFrameTemplate")
  frame:Hide()
  ns.Skin.Apply("Window", frame) -- EllesmereUI's look (UI/Skin.lua), before Guildy draws into the frame
  local settings = ns.Settings()
  -- a saved size outside the bounds (older versions, a jumped resize) comes back inside them
  frame:SetSize(math.min(UI.MAX_W, math.max(UI.MIN_W, settings.width or 1000)),
    math.min(UI.MAX_H, math.max(UI.MIN_H, settings.height or 600)))
  if frame.SetScale then frame:SetScale(math.min(UI.Scale(), UI.MaxScale())) end
  local p = settings.point
  if type(p) == "table" and p[1] then
    frame:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
  else
    frame:SetPoint("CENTER", 0, 40)
  end
  if UI.Scale() ~= 1 then FitScreen() end -- at the game's own size the window is as it always was
  -- strata and frame level come from Blizzard's window (UI.Embed); no SetToplevel: a click must never
  -- raise Guildy above the Blizzard frames it lays over its own controls
  frame:SetClampedToScreen(true)
  frame:SetClampRectInsets(0, 60, 0, 0) -- keep the side tabs right of the window on screen
  frame:SetMovable(true)
  frame:SetResizable(true)
  ApplyBounds()
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  -- while dragging, Blizzard's member panel beside Guildy follows every frame. Blizzard's window itself
  -- (drawn at alpha 0 under Guildy, nothing to click during a drag) follows once at the end: moved on
  -- every frame, a guild of 958 lagged badly while dragging (reported 2026-11-23)
  local function Follow()
    if UI.Notes and UI.Notes.Follow then UI.Notes.Follow() end
  end
  frame:SetScript("OnDragStart", function(self)
    self:StartMoving()
    self:SetScript("OnUpdate", Follow)
  end)
  frame:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    self:StopMovingOrSizing()
    SavePosition()
    PlaceHost()
  end)
  if frame.SetPortraitToAsset then
    frame:SetPortraitToAsset(W.LOGO)
  elseif frame.portrait then
    frame.portrait:SetTexture(W.LOGO)
  end
  if rawget(_G, "ButtonFrameTemplate_HideButtonBar") then ButtonFrameTemplate_HideButtonBar(frame) end
  if frame.Inset then frame.Inset:Hide() end
  -- no UISpecialFrames entry: Escape closes Blizzard's window, and Guildy with it. The close button
  -- clicks Blizzard's own close button (secure click, UI/Commands.lua), so Blizzard's code closes it.
  frame.Close = frame.CloseButton or rawget(_G, "GuildyFrameCloseButton")
  if not frame.Close then frame.Close = ns.CreateFrame("Button", nil, frame) end
  frame.Close:ClearAllPoints()
  frame.Close:SetSize(24, 22)
  frame.Close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)
  frame.Close:SetFrameLevel(frame:GetFrameLevel() + 510)
  ns.Skin.Apply("CloseButton", frame.Close)
  if type(frame.Close) == "table" and frame.Close.SetScript and UI.SecureAction then
    UI.SecureAction(frame.Close, function()
      if bankMode or directMode then return nil end -- no Blizzard window to close: the click closes Guildy itself
      local host = Host()
      local close = host and (host.CloseButton or rawget(_G, "CommunitiesFrameCloseButton"))
      return close and { click = close } or nil
    end)
    -- a click that reaches the button itself (in combat no secure button lies over it): close directly,
    -- closing is allowed in combat
    frame.Close:SetScript("OnClick", function() UI.Hide() end)
  end

  -- the flat Settings text button left of the close button: Guildy's options (UI/Options.lua),
  -- in our button look (flat ink, hairline edge, selawik bold label) like every other button here
  frame.OptionsButton = W.Button(frame, "Settings", function() UI.ToggleOptions() end, 76, { small = true })
  if W.Tooltip then W.Tooltip(frame.OptionsButton, ns.L.OPTIONS_TITLE) end
  if type(frame.Close) == "table" and frame.Close.GetObjectType then
    frame.OptionsButton:SetPoint("RIGHT", frame.Close, "LEFT", -1, 0)
    -- the template's border and title bar lie 500 levels above the frame, the close button above them;
    -- two levels above the close button's, so the bar's art never covers the button's own
    frame.OptionsButton:SetFrameLevel(frame.Close:GetFrameLevel() + 2)
  else
    frame.OptionsButton:SetPoint("TOPRIGHT", -30, -1)
    frame.OptionsButton:SetFrameLevel(frame:GetFrameLevel() + 510)
  end

  -- our badge in the header's emblem spot (the drawn tabard is out): 48x48 centred on (40, -42),
  -- OM.Header's emblem geometry (Whitepaper.lua); the roundel is the same W.LOGO the addon list uses
  frame.Emblem = UI.GuildEmblem(frame, 26)
  frame.Emblem:SetPoint("CENTER", frame, "TOPLEFT", 40, -31)
  frame.Emblem:SetFrameLevel(frame:GetFrameLevel() + 300)
  if frame.Emblem.ok then
    local portrait = frame.PortraitContainer and frame.PortraitContainer.portrait or frame.portrait
    if portrait then portrait:SetAlpha(0) end
  end
  -- EllesmereUI's windows have no portrait: no emblem in its place either
  if ns.Skin.Active() then frame.Emblem:SetAlpha(0) end

  -- side tabs outside the right edge, exactly like Blizzard's profession window: Guildy with the guild
  -- emblem, the communities.
  -- back from the communities to the guild tab used last
  frame.GuildTab = SideTab(frame, W.LOGO, ns.L.ICON_GUILD, function() UI.SelectTab(UI.lastGuildTab or "chat") end)
  frame.GuildTab:SetPoint("TOPLEFT", frame, "TOPRIGHT", 0, -60)
  frame.GuildTab:SetChecked(true)
  frame.GuildTab.Emblem = TabEmblem(frame.GuildTab)
  -- with a community picked in Blizzard's window (communities view), the guild tab picks the guild there
  -- again first (UI/Commands.lua), so notes and invites work on the guild
  UI.OptionalAction(frame.GuildTab, function()
    return UI.Action.SelectGuild(function() UI.SelectTab(UI.lastGuildTab or "chat") end)
  end)
  -- the communities under it: Guildy covers Blizzard's guild window, which also held the player's
  -- communities, so they get Guildy's own view (UI/TabCommunities.lua)
  frame.CommunitiesTab = SideTab(frame, UI.CommunitiesIcon(), ns.L.ICON_COMMUNITIES, function() UI.SelectTab("communities") end)
  frame.CommunitiesTab:SetChecked(false)
  -- something new in a community: the mark Blizzard's window shows next to it, here on the side tab
  local dot = frame.CommunitiesTab:CreateTexture(nil, "OVERLAY", nil, 7)
  dot:SetSize(14, 14)
  dot:SetPoint("TOPRIGHT", frame.CommunitiesTab.Icon, "TOPRIGHT", 4, 4)
  if C_Texture and C_Texture.GetAtlasExists and C_Texture.GetAtlasExists("communities-icon-notification") then
    dot:SetAtlas("communities-icon-notification")
  else
    dot:SetTexture("Interface\\AddOns\\Mytikas\\Guild\\Textures\\Dot")
    dot:SetVertexColor(0.35, 0.78, 1)
  end
  dot:Hide()
  frame.CommunitiesTab.Dot = dot
  UpdateTitle()
  -- Mytikas: a thin hairline under the title bar (the emblem's right edge to the close button)
  local hair = frame:CreateTexture(nil, "OVERLAY", nil, 2)
  local hc = W.OLY.dark.hair
  hair:SetColorTexture(hc[1], hc[2], hc[3])
  hair:SetPoint("TOPLEFT", frame, "TOPLEFT", 68, -30)
  hair:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -34, -30)
  hair:SetHeight(1)

  -- content area, below the tab strip (the emblem hangs left of the strip; the strip starts x68)
  frame.Content = ns.CreateFrame("Frame", nil, frame)
  frame.Content:SetPoint("TOPLEFT", 12, -62)
  frame.Content:SetPoint("BOTTOMRIGHT", -10, 12)

  -- the installed version at the RIGHT end of the title bar (clear of the title at the emblem's
  -- right), and a note when a guild member already uses a newer release (Game/Sync.lua). On the
  -- title bar's level like the cog.
  frame.Version = ns.CreateFrame("Frame", nil, frame)
  frame.Version:SetSize(280, 16)
  frame.ContactButton = W.Button(frame, "|cffffd45cBuy me a Thunderbrew Lager|r", function()
    UI.ShowAuthorContact(frame)
  end, 224)
  frame.ContactButton:SetPoint("RIGHT", frame.OptionsButton, "LEFT", -6, 0)
  frame.ContactButton:SetFrameLevel(frame.OptionsButton:GetFrameLevel())
  W.Tooltip(frame.ContactButton, "Buy me a Thunderbrew Lager", "Optional in-game gold tip for the author. Click for mailbox instructions.")
  frame.Version:SetPoint("RIGHT", frame.ContactButton, "LEFT", -8, 0)
  frame.Version:SetFrameLevel(frame.OptionsButton:GetFrameLevel())
  frame.Version.Text = W.Text(frame.Version, "GameFontDisableSmall")
  frame.Version.Text:SetPoint("LEFT")
  frame.Version:EnableMouse(true)
  frame.Version:SetScript("OnEnter", function(self)
    local newer = ns.Sync and ns.Sync.NewerVersion()
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:SetText(ns.L.VERSION_SHOWN:format(ns.Version()), 0.840, 0.850, 0.870)
    GameTooltip:AddLine(newer and ns.L.UPDATE_TIP:format(newer) or ns.L.VERSION_CURRENT, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  frame.Version:SetScript("OnLeave", function() GameTooltip:Hide() end)
  UI.UpdateVersion()

  local buttons = 0
  for _, tab in ipairs(tabs) do
    tab.panel = ns.CreateFrame("Frame", nil, frame.Content)
    tab.panel:SetAllPoints()
    tab.panel:Hide()
    if not tab.side then
      buttons = buttons + 1
      tab.index = buttons
      tab.button = W.Tab(frame, buttons, ns.L[tab.label] or tab.label, function() UI.SelectTab(tab.key) end)
      UI.OptionalAction(tab.button, function()
        if bankMode or directMode then return nil end -- no Blizzard window to pick the guild in
        return UI.Action.SelectGuild(function() UI.SelectTab(tab.key) end)
      end)
    end
  end
  if rawget(_G, "PanelTemplates_SetNumTabs") then pcall(PanelTemplates_SetNumTabs, frame, buttons) end
  for key, on in pairs(UI.tabFlash) do UI.SetTabFlash(key, on) end

  FitTabs()
  W.ResizeGrip(frame, function() SavePosition() end)
  frame:SetScript("OnSizeChanged", function()
    FitTabs()
    PlaceHost()
    if current and current.view and current.view.OnResize then ns.SafeCall(current.view.OnResize, current.view) end
  end)
  -- (no sounds of its own: Blizzard's window plays its open and close sounds)
  frame:SetScript("OnHide", function()
    if UI.raidShots then UI.StopShots() end
    if directMode then DirectMode(false) end
    if UI.HideOverlay then UI.HideOverlay() end
    if UI.HideOptions then UI.HideOptions() end -- the options are a window of their own (UI/Options.lua)
    if bankMode then -- the next opening with J comes back to where the window was before the banker
      bankMode = nil
      lastTab = tabBeforeBank
    end
    -- Blizzard's own window instead (UI.ShowBlizzard): its chat shows the same club stream Guildy
    -- focused, and unfocusing it here left Blizzard's chat empty. Told when Blizzard's window closes.
    if blizzardMode then return end
    TellHidden()
  end)
  frame:SetScript("OnShow", function()
    if not ns.HasGuildAccess() then frame:Hide() return end
    if not openingGuide and not page and current and current.view and current.view.OnShow then ns.SafeCall(current.view.OnShow, current.view) end
  end)
  UI.frame = frame
end

-- Sets the size of the window (nil or 1: as the game draws it); its top left corner stays where it is
function UI.SetScale(scale)
  if type(scale) ~= "number" or scale == 1 then scale = nil end
  if scale then scale = math.min(scale, UI.MaxScale()) end
  ns.Settings().scale = scale
  if frame and frame.SetScale then
    local was = frame:GetEffectiveScale()
    local left, top = frame:GetLeft(), frame:GetTop()
    frame:SetScale(UI.Scale())
    local now = frame:GetEffectiveScale()
    if left and top and type(was) == "number" and type(now) == "number" and now > 0 then
      frame:ClearAllPoints()
      frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * was / now, top * was / now)
    end
    FitScreen()
    SavePosition()
    PlaceHost()
  end
  if UI.OptionsScaleChanged then UI.OptionsScaleChanged() end
end

-- Makes the window taller or lower by delta (a board that needs more rows, UI/Board.lua): its top edge
-- stays, it never leaves the screen and never gets lower than its smallest size. Returns what it changed by.
function UI.GrowWindow(delta)
  if not frame or type(delta) ~= "number" or delta == 0 then return 0 end
  local screenH = UIParent:GetHeight()
  local most = UI.MAX_H
  if type(screenH) == "number" then most = math.max(UI.MIN_H, (screenH - 20) / (HostScale() * UI.Scale())) end
  local was = frame:GetHeight()
  local to = math.max(UI.MIN_H, math.min(most, was + delta))
  if math.abs(to - was) < 0.5 then return 0 end
  local left, top = frame:GetLeft(), frame:GetTop()
  if left and top then
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  end
  frame:SetHeight(to)
  SavePosition()
  PlaceHost()
  return to - was
end

-- Controller: left and right go along a view's toolbar (W.Page), its controls as they stand from left to
-- right. The game's nearest button sideways was at times one in the row below.
function UI.LinkToolbar(panel)
  local shell = panel and rawget(panel, "GuildyPage")
  if shell then ns.Pad.RowOf(shell.Bar) end
end

-- A page shown in the content area instead of a tab (the character page). It hides the current tab
-- and remembers it; selecting any tab hides the page again.
function UI.ShowPage(newPage)
  if UI.raidShots then UI.StopShots() end
  if not ns.HasGuildAccess() then return end
  if not frame then UI.Show() end
  if page and page ~= newPage then page:Hide() end
  if current and current.panel:IsShown() then
    if current.view and current.view.OnHide then ns.SafeCall(current.view.OnHide, current.view) end
    current.panel:Hide()
  end
  page = newPage
  page:Show()
  UI.LinkToolbar(page)
end

function UI.Content()
  if not frame then Build() end
  return frame.Content
end

function UI.SelectTab(key)
  if UI.raidShots then UI.StopShots() end
  if not ns.HasGuildAccess() then return end
  if key ~= "mytikas" and key ~= "blacklist" and noGuild and byKey.communities and not (byKey[key] and byKey[key].side) then key = "communities" end
  local tab = byKey[key]
  if not tab or not frame then return end
  if page then
    page:Hide()
    page = nil
  end
  if current and current ~= tab then
    if current.view and current.view.OnHide then ns.SafeCall(current.view.OnHide, current.view) end
    current.panel:Hide()
  end
  local built = not tab.view
  if built then
    local ok, view = ns.Perf.Call("build", key, pcall, tab.builder, tab.panel)
    if not ok then
      ns.SafeCall(error, view)
      view = {}
    end
    tab.view = view or {}
  end
  current = tab
  if not tab.side then UI.lastGuildTab = key end
  if frame.GuildTab then frame.GuildTab:SetChecked(not tab.side) end
  if frame.CommunitiesTab then frame.CommunitiesTab:SetChecked(key == "communities") end
  lastTab = key -- opening the window again in this session comes back here; a login or reload: UI.StartTab
  if not tab.side and not bankMode and ns.Settings().startTab == "last" then ns.Settings().leftTab = key end
  ns.Perf.Mark("tab " .. tostring(key) .. ": panel shown")
  tab.panel:Show()
  -- a side tab (communities) leaves no bottom tab selected
  if rawget(_G, "PanelTemplates_SetTab") then pcall(PanelTemplates_SetTab, frame, tab.index or 0) end
  ns.Perf.Mark("tab " .. tostring(key) .. ": OnShow")
  if tab.view.OnShow then ns.Perf.Call("show", key, ns.SafeCall, tab.view.OnShow, tab.view) end
  ns.Perf.Mark("tab " .. tostring(key) .. ": refresh")
  if tab.view.Refresh then ns.Perf.Call("refresh", key, ns.SafeCall, tab.view.Refresh, tab.view) end
  if built and UI.RefreshGamepad then UI.RefreshGamepad() end -- (defined further down)
  UI.LinkToolbar(tab.panel)
  if UI.LinkUpForGamepad then UI.LinkUpForGamepad(tab.view) end
  -- (a hitch named this: the time went after all of Guildy's work for the tab, to the game or others)
  ns.Perf.Mark("tab " .. tostring(key) .. ": done")
end

-- A screenshot run temporarily displays the guide without activating either
-- tab or changing the remembered selection. Keep the prior page alive.
function UI.RaidPreview()
  if not UI.raidShots and UI.IsShown() and ns.HasGuildAccess() and ns.GameRaidGuide.Supported() then
    local guide = byKey.raidguide
    if not guide.view then
      guide.view = ns.Try(guide.builder, guide.panel)
      if not guide.view then return end
    end
    local back, prior = current, page
    if prior then prior:Hide() elseif back then back.panel:Hide() end
    page, current = nil, guide
    guide.panel:Show()
    ns.Try(rawget(_G, "PanelTemplates_SetTab"), frame, guide.index)
    return guide.view, function()
      guide.panel:Hide()
      current, page = back, prior
      if not ns.HasGuildAccess() then return end
      if prior then prior:Show() elseif back then back.panel:Show() end
      ns.Try(rawget(_G, "PanelTemplates_SetTab"), frame, back and back.index or 0)
    end
  end
end

function UI.RaidPreviewVisible()
  return not page and current == byKey.raidguide and current.panel:IsVisible()
end

function UI.Current()
  return current and current.key
end

-- A bottom tab glows (pulsing) while it has something new, e.g. an event not yet seen (UI/TabEvents.lua).
-- Kept while the window is not built yet and applied once it is. Flat, like the chips themselves
-- (UI/Skin.lua): the pulse runs on the chip's own 3px underline bar and between the muted and
-- heading inks of its label - never on copies of the template's gold pieces.
UI.tabFlash = {}
local FLASH_PERIOD = 1.2

function UI.SetTabFlash(key, on)
  on = on and true or nil
  UI.tabFlash[key] = on
  local tab = byKey[key]
  local button = tab and tab.button
  if not button then return end
  if on and not rawget(button, "guildyPulse") then
    rawset(button, "guildyGlow", {}) -- (the marker that this flash was built)
    local label = button.GetFontString and button:GetFontString()
    local bar = rawget(button, "OlyBar")
    local ownBar = false
    if not (type(bar) == "table" and bar.SetColorTexture) and button.CreateTexture then
      bar = button:CreateTexture(nil, "OVERLAY", nil, 7)
      bar:SetHeight(3)
      bar:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 0, 1)
      bar:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, 1)
      ownBar = true
    end
    local pulse = ns.CreateFrame("Frame", nil, button)
    pulse.elapsed = 0
    pulse:SetScript("OnUpdate", function(self, elapsed)
      self.elapsed = (self.elapsed + (elapsed or 0)) % FLASH_PERIOD
      local wave = math.abs(math.sin(self.elapsed / FLASH_PERIOD * math.pi))
      local mode
      if W.OLY then mode = W.OLY.dark end
      local heading = mode and mode.heading or { 0.840, 0.850, 0.870 }
      local muted = mode and mode.muted or heading
      if bar then
        pcall(bar.SetShown, bar, true)
        pcall(bar.SetAlpha, bar, 0.35 + 0.65 * wave)
        pcall(bar.SetColorTexture, bar, heading[1], heading[2], heading[3], 1)
      end
      -- the tab's name pulses between our muted and heading inks with it
      if label and label.SetTextColor then
        label:SetTextColor(muted[1] + (heading[1] - muted[1]) * wave,
          muted[2] + (heading[2] - muted[2]) * wave,
          muted[3] + (heading[3] - muted[3]) * wave)
      end
    end)
    pulse:SetScript("OnHide", function()
      if ownBar and bar then pcall(bar.Hide, bar) end
      -- back to the chip's own state: the skin refresh restores its bar and label ink
      if button.OlyRefresh then
        pcall(button.OlyRefresh, button, button.OlyActive == true)
      elseif bar then
        pcall(bar.SetAlpha, bar, 1)
        pcall(bar.SetShown, bar, button.GetChecked and button:GetChecked() or false)
      end
    end)
    rawset(button, "guildyPulse", pulse)
  end
  local pulse = rawget(button, "guildyPulse")
  if pulse then pulse:SetShown(on == true) end
end

-- The view of a tab once it was built (tests, cross-tab calls)
function UI.TabView(key)
  local tab = byKey[key]
  return tab and tab.view
end

-- Without a guild only the communities make sense: the other tab buttons go away and the window
-- shows the communities. Joining a guild brings them back (and the chat, when the communities were forced).
local function LayoutTabs()
  -- side tabs: guild, communities; without a guild the communities in the guild tab's place
  frame.GuildTab:SetShown(not noGuild and not bankMode and not directMode)
  frame.CommunitiesTab:SetShown(not bankMode and not directMode)
  frame.CommunitiesTab:ClearAllPoints()
  if noGuild then
    frame.CommunitiesTab:SetPoint("TOPLEFT", frame, "TOPRIGHT", 0, -60)
  else
    frame.CommunitiesTab:SetPoint("TOPLEFT", frame.GuildTab, "BOTTOMLEFT", 0, -8)
  end
  -- bottom row: hidden without a guild
  for i, tab in ipairs(tabs) do
    local button = tab.button
    if button then
      button:SetShown(not noGuild)
      if button.unguilded ~= noGuild then
        button.unguilded = noGuild
        button:ClearAllPoints()
        -- the strip INSIDE the window, directly under the header hairline: our main window's
        -- tab strip (Shell.lua). First chip clear of the emblem, 4px pitch like the main window.
        if tab.index == 1 then
          button:SetPoint("TOPLEFT", frame, "TOPLEFT", 68, -34)
        else
          local previous = noGuild and byKey.mytikas.button or tabs[i - 1].button
          button:SetPoint("LEFT", previous, "RIGHT", 4, 0)
        end
      end
    end
  end
end

local function UpdateGuildState()
  if not ns.HasGuildAccess() then UI.CheckMembership() return end
  if not frame then return end
  local was = noGuild
  noGuild = not IsInGuild()
  LayoutTabs()
  if not frame:IsShown() then return end
  if noGuild and not (current and (current.side or current.key == "mytikas" or current.key == "blacklist")) then
    forcedCommunities = true
    UI.SelectTab("communities")
  elseif was and not noGuild and forcedCommunities then
    forcedCommunities = nil
    UI.SelectTab("chat")
  end
end

-- Controller mode (UI/Gamepad.lua) ---------------------------------------------------------------------
-- An alpha of 0 still counts as visible for the game's cursor, so it also went to Blizzard's buttons under
-- Guildy and to its lists there (seen with Blizzard's own debug view, SmartNavigationDebug, 2026-11-24).
-- While Guildy covers the window, Blizzard's parts are ignored by it; its window shown again
-- (UI.ShowBlizzard) clears that. Kept: Guildy, the dialogs and the member panel over or beside Guildy.
local function HostForGamepad(ignored)
  local host = Host()
  if not (host and frame) or not ns.Pad.Active() then return end
  local keep = { [frame] = true }
  for _, key in ipairs(HOST_DIALOGS) do
    local dialog = rawget(host, key)
    if dialog then keep[dialog] = true end
  end
  local detail = rawget(host, "GuildMemberDetailFrame")
  if detail then keep[detail] = true end
  for _, child in ipairs({ host:GetChildren() }) do
    if not keep[child] then ns.Pad.Ignore(child, ignored) end
  end
end

-- Left and right on a bottom tab go to the tab beside it: the game's nearest button from the bank tab was
-- the chat's input line above (seen 2026-11-24). Set whenever the window opens, for the tabs shown then.
local function LinkTabsForGamepad()
  if not (frame and ns.Pad.Active()) then return end
  local buttons = {}
  for _, tab in ipairs(tabs) do buttons[#buttons + 1] = tab.button end
  ns.Pad.Row(buttons)
end

-- Between the bottom tabs and the view shown above them: up from any bottom tab goes to the view's entry,
-- its input line (chat, communities; a view can name another as view.GamepadEntry), down from it to the
-- tab of the view. The chat's lines are no button: up went to the dropdown at the top, and down from the
-- input line to nothing (seen 2026-11-24). Views without an entry keep the game's own choice.
local function LinkUpForGamepad(view)
  if not (frame and ns.Pad.Active()) then return end
  local entry = view and (rawget(view, "GamepadEntry") or rawget(view, "Input"))
  for _, tab in ipairs(tabs) do
    if tab.button then ns.Pad.Jump(tab.button, "UP", entry) end
  end
  local tab = current
  local button = tab and (tab.button or (tab.key == "communities" and frame.CommunitiesTab))
  if entry then ns.Pad.Jump(entry, "DOWN", button) end
end
UI.LinkUpForGamepad = LinkUpForGamepad

-- The game collects the window's buttons again (a tab built for the first time: its buttons are new, and
-- ns.CreateFrame keeps the game from collecting them one frame at a time)
local function RefreshGamepad()
  if blizzardMode then return end
  ns.Pad.Refresh(Host())
end
UI.RefreshGamepad = RefreshGamepad

-- Where the cursor starts when the window opens: the tab of the view shown (the chat, as usually), not the
-- button the game found top left (the cog of the options, seen 2026-11-24). One frame later: the game sets
-- up the window for the controller after it was shown.
local function FocusGamepad()
  if blizzardMode or not (frame and frame:IsShown()) then return end
  local tab = current
  local button = tab and (tab.button or (tab.key == "communities" and frame.CommunitiesTab))
  if button and button:IsShown() then ns.Pad.Target(Host(), button) end
end
UI.FocusGamepad = FocusGamepad

-- L1 and R1 (the shoulder buttons) stay the game's and other addons'. Guildy bound them to its bottom
-- tabs as override bindings for a while (1.13.0): that took them from controller addons like
-- Controller Forever, came back after every fight even with the window closed, and Blizzard's gamepad
-- code reported Guildy for a blocked SetPreferredGamepadInteractTarget when the window closed (seen
-- 2026-11-24). The tabs are reached with the cursor.

-- Guildy's window inside Blizzard's: child of it, drawn on top (Blizzard's own drawing at alpha 0),
-- Blizzard's window placed exactly under Guildy's
local function Embed()
  local host = Host()
  if not (host and frame) then return end
  if not hostGeometry then
    local points = {}
    for i = 1, host:GetNumPoints() or 0 do points[i] = { host:GetPoint(i) } end
    hostGeometry = { points = points }
  end
  if frame:GetParent() ~= host then frame:SetParent(host) end
  frame:SetIgnoreParentAlpha(true)
  frame:SetFrameStrata(host:GetFrameStrata())
  frame:SetFrameLevel(host:GetFrameLevel() + LEVEL_ABOVE_HOST)
  host:SetAlpha(0)
  -- Blizzard's dialogs that are parts of its window (opened from its menus, such as a community's
  -- notification settings) stay visible over Guildy: they have their own DIALOG strata, only the
  -- window's alpha 0 hid them (the same as Blizzard's member panel, UI/Notes.lua)
  for _, key in ipairs(HOST_DIALOGS) do
    local dialog = rawget(host, key)
    if type(dialog) == "table" and dialog.SetIgnoreParentAlpha then dialog:SetIgnoreParentAlpha(true) end
    -- Mytikas: their own backdrop art goes too (they sit over our ink window)
    for _, keyName in ipairs({ "NineSlice", "Bg" }) do
      local part = type(dialog) == "table" and rawget(dialog, keyName)
      if type(part) == "table" and part.SetAlpha then pcall(part.SetAlpha, part, 0) end
    end
  end
  HostForGamepad(true)
  PlaceHost()
end

-- /guildy holes: the parts of Blizzard's window that are invisible (its alpha 0) but still take the
-- mouse outside Guildy's window, where they swallow clicks meant for the world (GitHub issue #5)
function UI.Holes()
  local host = Host()
  if not (host and frame and frame:IsVisible()) then return nil end
  local base = UIParent:GetEffectiveScale()
  local function Rect(f)
    local l, b, w, h = f:GetRect()
    if not l then return nil end
    local s = f:GetEffectiveScale() / base
    return l * s, b * s, (l + w) * s, (b + h) * s
  end
  local gl, gb, gr, gt = Rect(frame)
  if not gl then return nil end
  local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
  local found = {}
  local function Walk(f)
    for _, child in ipairs({ f:GetChildren() }) do
      if child ~= frame and child:IsVisible() then
        local l, b, r, t = Rect(child)
        -- (parked off screen, such as Blizzard's member list: nothing to click there)
        local onScreen = l and r > 0 and l < sw and t > 0 and b < sh
        if onScreen and child:IsMouseEnabled() and (child:GetEffectiveAlpha() or 1) < 0.05 and r - l > 1 and t - b > 1
          and (l < gl - 1 or b < gb - 1 or r > gr + 1 or t > gt + 1) then
          found[#found + 1] = { frame = child, name = child:GetDebugName(), rect = { l, b, r, t } }
        end
        Walk(child)
      end
    end
  end
  local l, b, r, t = Rect(host)
  if l and host:IsMouseEnabled() and (l < gl - 1 or b < gb - 1 or r > gr + 1 or t > gt + 1) then
    found[#found + 1] = { frame = host, name = host:GetDebugName(), rect = { l, b, r, t } }
  end
  Walk(host)
  return found, { gl, gb, gr, gt }, { l, b, r, t }
end

-- (in a window to copy from: the lines go to a bug report)
function UI.PrintHoles()
  local found, guildy, blizzard = UI.Holes()
  if not found then ns.Print("holes: open Mytikas window first (" .. ns.GuildWindowKey() .. ")") return end
  local function Box(r) return r[1] and ("left %d bottom %d right %d top %d"):format(r[1], r[2], r[3], r[4]) or "?" end
  local host = Host()
  local lines = {
    ("Mytikas %s, scale %.2f"):format(Box(guildy), frame:GetScale()),
    ("Blizzard %s, scale %.2f, effective %.2f, UIParent %.2f, screen %d x %d"):format(Box(blizzard), host:GetScale(),
      host:GetEffectiveScale(), UIParent:GetEffectiveScale(), UIParent:GetWidth(), UIParent:GetHeight()),
  }
  if #found == 0 then lines[#lines + 1] = "none: nothing invisible of Blizzard's window takes clicks outside Mytikas" end
  for _, hole in ipairs(found) do lines[#lines + 1] = ("%s  %s"):format(hole.name, Box(hole.rect)) end
  UI.CopyLines(table.concat(lines, "\n"), "Mytikas holes")
end

-- Fills Guildy's window when Blizzard's window shows: the tab or page of this session, the
-- communities without a guild
local function Open(guide)
  if not ns.HasGuildAccess() then return end
  if not frame then Build() end
  if directMode then DirectMode(false) end
  if bankMode then -- J at the banker: from here on the whole window
    bankMode = nil
    lastTab = "bank"
  end
  if returnTab then returnTab:Hide() end
  Embed()
  if guide == true then
    noGuild = not IsInGuild()
    UpdateTitle()
    LayoutTabs()
    LinkTabsForGamepad()
    frame:Show()
    return
  end
  if UI.Notes then ns.SafeCall(UI.Notes.Prepare) end
  UpdateTitle()
  UI.UpdateUnread()
  if ns.Roster then ns.Roster.Request() end
  frame:Show()
  noGuild = not IsInGuild()
  LayoutTabs()
  LinkTabsForGamepad()
  if ns.GamepadUI() then C_Timer.After(0, FocusGamepad) end
  if noGuild then
    -- only the communities work without a guild
    forcedCommunities = UI.Current() ~= "communities" or forcedCommunities
    UI.SelectTab("communities")
    return
  end
  -- A direct shortcut can have selected another tab before the first J.
  if GuildyDB.firstMytikasGuide and byKey.mytikas and not ns.ChatLockdown() then
    UI.SelectTab("mytikas")
    return
  end
  -- back to where the window was left in this session: the open page (character page) or the tab
  if page then
    page:Show()
    if page.Render then ns.SafeCall(page.Render, page) end
    return
  end
  UI.SelectTab(byKey[lastTab] and lastTab or UI.StartTab())
end

-- Hooks Blizzard's window once it exists (Blizzard_Communities loads on demand)
local hostHooked = false
local function HookHost()
  local host = Host()
  if hostHooked or not host then return end
  hostHooked = true
  local function OnHostShow()
    if not ns.HasGuildAccess() then
      if returnTab then returnTab:Hide() end
      if hostGeometry then UI.ShowBlizzard(nil, true) end
      return
    end
    if blizzardMode then return end
    -- Options, General: J opens Blizzard's own window; Guildy's window is not even built until its
    -- Guildy tab is clicked (GitHub issue #6). Everything else, sharing included, works as always.
    if ns.Settings().blizzardWindow == true then
      UI.ShowBlizzard(nil, true)
      return
    end
    ns.Perf.Call("open", "window", ns.SafeCall, Open)
    -- battlegrounds and instances: the game hides the guild chat from addons (chat messaging lockdown,
    -- Core/Runtime.lua), Blizzard's own window still shows it, so it opens instead; its Guildy tab brings
    -- Guildy back for the rest. Said once per session.
    if ns.ChatLockdown() then
      UI.ShowBlizzard(ns.L.CHAT_LOCKDOWN_OPENED, lockdownTold)
      lockdownTold = true
    end
  end
  host:HookScript("OnShow", OnHostShow)
  host:HookScript("OnHide", function()
    UI.RestoreHostMouse()
    -- next time Guildy again
    if blizzardMode then
      blizzardMode = nil
      TellHidden()
      if returnTab then returnTab:Hide() end
      -- Open will show the frame after embedding it. A shortcut or bank
      -- window can still be parented to UIParent and would reopen here.
    end
  end)
  -- Blizzard's panel layout moves its window (other panels opening): back under Guildy's
  hooksecurefunc(host, "SetPoint", function()
    if not placingHost and not blizzardMode and frame and host:IsShown() then C_Timer.After(0, PlaceHost) end
  end)
  if host:IsShown() then OnHostShow() end
end

local hostWatch = ns.CreateFrame("Frame")
hostWatch:RegisterEvent("ADDON_LOADED")
hostWatch:RegisterEvent("PLAYER_LOGIN")
hostWatch:SetScript("OnEvent", function(_, event, name)
  if event == "PLAYER_LOGIN" or name == "Blizzard_Communities" then HookHost() end
end)

-- Guildy is shown with Blizzard's guild window, which only Blizzard's own code opens (J, the guild
-- micro button): opening it from addon code would taint it. Called while it is open, this brings
-- Guildy back; otherwise it says how to open it.
function UI.Show()
  if not ns.HasGuildAccess() then return end
  local host = Host()
  if host and host:IsShown() then
    blizzardMode = nil
    Open()
  else
    ns.Print(ns.WithGuildKey(ns.L.OPEN_WITH_J))
  end
end

-- Commands use the same frame and tab registry even before Blizzard_Communities
-- has loaded. Never open that protected panel from addon code.
function UI.OpenGuildTab(key)
  if not byKey[key] or byKey[key].side then return end
  if not ns.HasGuildAccess() then
    ns.Print("Only members of Olympus Mytikas can use this tab.")
    return
  end
  local host = Host()
  openingGuide = key == "raidguide"
  if host and host:IsShown() and (blizzardMode or not UI.IsShown()) then
    blizzardMode = nil
    Open(openingGuide)
  elseif not UI.IsShown() then
    if not frame then Build() end
    DirectMode(true)
    if frame:GetParent() ~= UIParent then frame:SetParent(UIParent) end
    frame:SetIgnoreParentAlpha(false)
    frame:SetFrameStrata("MEDIUM")
    frame:SetFrameLevel(5)
    noGuild = not IsInGuild()
    UpdateTitle()
    LayoutTabs()
    LinkTabsForGamepad()
    frame:Show()
  end
  openingGuide = nil
  UI.SelectTab(key)
  return UI.TabView(key)
end

-- At the guild banker (Game/Bank.lua): Guildy on its Bank tab beside the bank, unless switched off
-- (settings.bankOpen == false). Blizzard's guild window cannot be opened from addon code without
-- tainting it, so here Guildy's window shows without it, as a window of its own; it closes with the
-- bank. All tabs can be read; what works through Blizzard's own buttons (notes, inviting, editing
-- texts: UI/Commands.lua) waits for the window opened with J, and the communities stay away. With the guild window already open, its Bank tab is selected.
function UI.ShowAtBank()
  if not ns.HasGuildAccess() then return end
  if ns.Settings().bankOpen == false or not IsInGuild() or blizzardMode then return end
  local host = Host()
  if host and host:IsShown() then
    if frame and frame:IsShown() then UI.SelectTab("bank") end
    return
  end
  if InCombatLockdown() then return end
  if not frame then Build() end
  if directMode then UI.SelectTab("bank") return end
  if not bankMode then tabBeforeBank = lastTab end
  bankMode = true
  if frame:GetParent() ~= UIParent then frame:SetParent(UIParent) end
  frame:SetIgnoreParentAlpha(false)
  frame:SetFrameStrata("MEDIUM")
  frame:SetFrameLevel(5)
  UpdateTitle()
  frame:Show()
  noGuild = false
  LayoutTabs()
  UI.SelectTab("bank")
end

-- The bank closed: Guildy with it, when the bank was what opened it
function UI.HideAtBank()
  if bankMode and frame then frame:Hide() end
end

function UI.AtBank()
  return bankMode == true or directMode == true
end

-- Closes Blizzard's window and Guildy with it (Guildy's close button normally clicks Blizzard's own)
function UI.Hide()
  local host = Host()
  if directMode and frame then frame:Hide() elseif host and host:IsShown() then host:Hide() elseif frame then frame:Hide() end
end

function UI.Toggle()
  if UI.IsShown() then UI.Hide() else UI.Show() end
end

function UI.IsShown()
  return frame and frame:IsVisible() or false
end

-- Side tab on Blizzard's own window, where Guildy's guild tab sits on Guildy's: back to Guildy without
-- closing the window. Only shown while Blizzard's window is visible (at alpha 0 it would still catch clicks).
local function ReturnTab(host)
  if returnTab then return returnTab end
  returnTab = SideTab(host, W.LOGO, ns.L.ICON_BACK_TO_GUILDY, function() UI.Show() end)
  -- under Blizzard's own side tabs: placed each time the tab shows (UI.ShowBlizzard), because how
  -- many of them there are depends on the client and on what is picked in the window
  returnTab:SetChecked(false)
  returnTab.Emblem = TabEmblem(returnTab)
  returnTab:Hide()
  return returnTab
end

-- Blizzard's own guild window instead of Guildy until it closes or its Guildy tab is clicked
-- (Info tab, member menu, joining a community)
function UI.ShowBlizzard(message, quiet) -- message: said instead of the general hint; quiet: nothing said
  local host = Host()
  if not (host and host:IsShown()) then return end
  blizzardMode = true
  if frame then frame:Hide() end
  if UI.Notes then ns.SafeCall(UI.Notes.Release) end -- Blizzard's member list, and with it its chat
  UI.RestoreHostMouse()
  host:SetAlpha(1)
  HostForGamepad(false)
  if hostGeometry then
    placingHost = true
    host:ClearAllPoints()
    for _, p in ipairs(hostGeometry.points) do host:SetPoint(unpack(p)) end
    placingHost = false
  end
  if not ns.HasGuildAccess() then
    if returnTab then returnTab:Hide() end
    return
  end
  local back = ReturnTab(host)
  -- Under the lowest of Blizzard's side tabs. At a fixed spot it sat behind Blizzard's fourth tab on
  -- Forever (the guild info), which took its clicks and hid it (seen in game 2026-11-10).
  -- Found by where they are, not by name: every shown child of Blizzard's window that starts at or
  -- beyond its right edge (Forever has a tab the usual names do not cover).
  local lowest
  local right = host:GetRight()
  for _, child in ipairs({ host:GetChildren() }) do
    if child ~= back and child ~= frame and child.IsShown and child:IsShown() and child.GetLeft then
      local left, bottom = child:GetLeft(), child:GetBottom()
      if right and left and bottom and left >= right - 6 and (not lowest or bottom < lowest:GetBottom()) then
        lowest = child
      end
    end
  end
  back:ClearAllPoints()
  if lowest then
    back:SetPoint("TOPLEFT", lowest, "BOTTOMLEFT", 0, -20)
  else
    back:SetPoint("TOPLEFT", host, "TOPRIGHT", 0, -250)
  end
  back.Emblem:Update()
  back:Show()
  if not quiet then ns.Print(message or ns.L.BLIZZARD_OPENED) end
end

-- The side tab on Blizzard's window back to Guildy (tests)
function UI.CheckMembership()
  if ns.HasGuildAccess() then return end
  if returnTab then returnTab:Hide() end
  if not frame or not frame:IsShown() then return end
  local host = Host()
  if host and host:IsShown() and not directMode and not bankMode then
    UI.ShowBlizzard(nil, true)
  else
    frame:Hide()
  end
end

function UI.ReturnTab()
  return returnTab
end

-- Data changes refresh the visible tab
-- What other Guildy users send comes as a stream of small messages (after a login dozens of records in a
-- few seconds, more the more members and Guildy users a guild has). Redrawing the tab for each of them
-- was most of the stutter a guild of 1000 reported (2026-11-16): those events redraw the tab at most
-- once per SYNC_REFRESH seconds while they come from the addon channel (ns.Sync.receiving); the player's
-- own reads (bank, recipe book) still show at once.
local SYNC_EVENTS = { PROFS = true, STATS = true, FAMILY = true, BANK = true, USERS = true, BLACKLIST = true, NEWS = true,
  FAME = true }
UI.SYNC_REFRESH = 1
local syncTimer
local function Refresh(event, ...)
  if not UI.IsShown() or not current or not current.view or not current.view.Refresh then return end
  -- (a drop in a raid redraws no other tab)
  if event == "READINESS" and (current.key ~= "readiness" or not current.panel:IsVisible()) then return end
  if event == "NEWS" and current.key ~= "info" and current.key ~= "overview" then return end
  if event == "FAME" and current.key ~= "fame" then return end
  ns.Perf.Call("refresh", current.key, ns.SafeCall, current.view.Refresh, current.view, event, ...)
end
local function RefreshLater(event)
  if not UI.IsShown() then return end
  if syncTimer then syncTimer.event = event return end
  syncTimer = { event = event }
  local pending = syncTimer
  C_Timer.After(UI.SYNC_REFRESH, function()
    if syncTimer ~= pending then return end
    syncTimer = nil
    Refresh(pending.event)
  end)
end
-- The data events that wait for the next redraw, redrawn now (tests)
function UI.FlushRefresh()
  local pending = syncTimer
  syncTimer = nil
  if pending then Refresh(pending.event) end
end
for _, event in ipairs({ "ROSTER", "PROFS", "CHAT", "INFO", "HARVEST", "STATS", "USERS", "FAMILY", "GUILD", "COMMUNITY", "BANK", "BLACKLIST", "NEWS", "EVENTS", "NAMES", "FAME", "MYNOTE", "READINESS" }) do
  if SYNC_EVENTS[event] then
    ns.On(event, function(...)
      if ns.Sync and ns.Sync.receiving then RefreshLater(event) else Refresh(event, ...) end
    end)
  else
    ns.On(event, function(...) Refresh(event, ...) end)
  end
end
-- The mark on the communities side tab while a community has something new
function UI.UpdateUnread()
  local tab = frame and frame.CommunitiesTab
  if tab and tab.Dot then tab.Dot:SetShown(ns.Communities.AnyUnread()) end
end
ns.On("COMMUNITY", function() UI.UpdateUnread() end)
ns.On("CHAT", function(kind) if kind == "community" then UI.UpdateUnread() end end)

ns.On("ROSTER", function() if frame then UpdateTitle() end end)
ns.On("VERSION", function() UI.UpdateVersion() end)
ns.On("GUILD", function()
  if not frame then return end
  UpdateTitle()
  UpdateGuildState()
end)

-- Shows the members tab with a filter (from overview bars)
function UI.FilterMembers(filter)
  UI.SelectTab("members")
  local tab = byKey.members
  if tab and tab.view and tab.view.SetFilter then tab.view:SetFilter(filter) end
end
