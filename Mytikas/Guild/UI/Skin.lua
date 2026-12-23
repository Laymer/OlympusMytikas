-- The look of EllesmereUI, when the player uses it. EllesmereUI restyles Blizzard's windows but leaves
-- every frame another addon puts into them alone, Guildy's window included; it skins an addon that
-- hands its frames over through its skinning API (SKINNING_API.md in EllesmereUI's repository):
-- EllesmereUI.RegisterSkin(name, callback) calls back once with S, a set of functions that paint a frame
-- in the player's theme (S.Shell, S.Panel, S.Button, ...) and keep it in step with later theme changes.
-- Only that API is called here; nothing of EllesmereUI's own code or art is used.
--
-- Mytikas: when no EllesmereUI skin paints the frames (the player does not run it, or turned its
-- skinning off for Guildy), our own flat look takes over - the OLYP table below. Blizzard's template art
-- (the ornate bronze border, the parchment backdrop, the gold tab and checkbox art) is hidden, and flat
-- ink fills, selawik texts and thin hairlines are drawn instead, in our addon's palette (W.OLY). Display
-- only: every painter leaves the frame's handlers, anchors and sizes exactly as they were, and no new
-- code here slices textures - flat WHITE8X8 fills only.
--
-- Guildy's widget makers (UI/Widgets.lua) hand each new frame to Skin.Apply. Without EllesmereUI, or
-- with its skinning turned off for Guildy, the callback never comes and Apply paints our own look.
local _, ns = ...

local Skin = {}
ns.Skin = Skin

local S                 -- EllesmereUI's skin functions, once it handed them over
local waiting = nil     -- frames made before that, applied when they come: { {kind, frame, opts} }
local NAME = "Mytikas" -- the name the player sees in EllesmereUI's list of third-party addons

-- kind -> function(S, frame, opts). Each S function only changes how a frame looks, and calling one again
-- on a frame it already painted does nothing.
local PAINT = {
  -- Guildy's main and options windows (ButtonFrameTemplate): the theme's backdrop and border instead of
  -- Blizzard's frame art and portrait (the close button: "CloseButton")
  Window = function(s, frame)
    s.Shell(frame)
    local nine = rawget(frame, "NineSlice")
    if nine then s.FadeNineSlice(nine) end
    local portrait = rawget(frame, "PortraitContainer")
    if portrait then s.FadeRegions(portrait) end
    local bg = rawget(frame, "Bg")
    if type(bg) == "table" and bg.GetObjectType and bg:GetObjectType() ~= "Texture" then s.FadeRegions(bg) end
    local title = rawget(frame, "TitleContainer")
    if title then s.FadeRegions(title) end
  end,
  Panel = function(s, frame, opts) s.Panel(frame, opts) end,
  Button = function(s, frame) s.Button(frame) end,
  IconButton = function(s, frame) s.Button(frame, { "Icon" }) end,
  EditBox = function(s, frame) s.EditBox(frame) end,
  Checkbox = function(s, frame) s.Checkbox(frame) end,
  Tab = function(s, frame) s.Tab(frame) end,
  CloseButton = function(s, frame) s.CloseButton(frame) end,
}

local function Paint(kind, frame, opts)
  local paint = PAINT[kind]
  if paint then ns.Try(paint, S, frame, opts) end
end

-- True once EllesmereUI skins Guildy (the widget makers then leave out art of their own it replaces)
function Skin.Active()
  return S ~= nil
end

-- ---------------------------------------------------------------------------
-- Mytikas: our own flat look, painted when no EllesmereUI skin does. The
-- painters below only change how a frame looks; handlers, anchors and sizes stay.
local WHITE = "Interface\\Buttons\\WHITE8X8"

local function OlyWidgets()
  return ns.Widgets
end

local function OlyMode()
  local W = OlyWidgets()
  if W and W.OLY then return W.OLY.dark end
  -- (a palette of our own, should Widgets never have loaded: the dark values)
  return { ground = { 0.100, 0.105, 0.120 }, hair = { 0.420, 0.440, 0.480 },
    accent = { 0.620, 0.650, 0.690 }, heading = { 0.840, 0.850, 0.870 },
    muted = { 0.620, 0.650, 0.690 }, card = { 0.160, 0.170, 0.200 }, track = { 0.160, 0.170, 0.200 } }
end

local function OlyTextures(f)
  local out = {}
  for _, region in ipairs({ f:GetRegions() }) do
    if type(region) == "table" and region.GetObjectType and region:GetObjectType() == "Texture" then
      out[#out + 1] = region
    end
  end
  return out
end

-- Hides the frame's own art textures (keep: one texture that stays, such as an icon or a mask)
local function OlyHideArt(f, keepA, keepB)
  for _, region in ipairs(OlyTextures(f)) do
    if region ~= keepA and region ~= keepB then pcall(region.Hide, region) end
  end
end

-- Thin hairline edges all around f: four flat 1px textures, never the game's bordered art.
local function OlyEdges(f, color, layer)
  local edges = {}
  for i, s in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
    local t = f:CreateTexture(nil, layer or "OVERLAY", nil, 7)
    if s == "TOP" then
      t:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
      t:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
      t:SetHeight(1)
    elseif s == "BOTTOM" then
      t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
      t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
      t:SetHeight(1)
    elseif s == "LEFT" then
      t:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
      t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
      t:SetWidth(1)
    else
      t:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
      t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
      t:SetWidth(1)
    end
    t:SetColorTexture(color[1], color[2], color[3], 1)
    edges[i] = t
  end
  return edges
end

-- A flat grey hover wash in place of the game's gold highlight art
local function OlyHover(f, alpha)
  f:SetHighlightTexture(WHITE, "ADD")
  local h = f.GetHighlightTexture and f:GetHighlightTexture()
  if h then
    local m = OlyMode()
    h:SetVertexColor(m.accent[1], m.accent[2], m.accent[3], 1)
    if h.SetAlpha then h:SetAlpha(alpha or 0.15) end
  end
end

-- The label of a template button in our bold face and colour
local function OlyLabel(button, color, size)
  local W = OlyWidgets()
  local label = button.GetFontString and button:GetFontString()
  if label then
    label:SetTextColor(color[1], color[2], color[3])
    if W and W.OLY_BOLD then
      local s = select(2, label:GetFont())
      pcall(label.SetFont, label, W.OLY_BOLD, size or s or 10)
    end
  end
  return label
end

-- Button (and IconButton): flat ink fill, a hairline edge, a grey hover wash, selawik label.
-- Some of this client's button templates draw their red/bronze art through textures the state
-- getters do not return (left/middle/right pieces): every art texture of the template is swept
-- away, the state faces the getters DO return are painted flat, and a flat fill of our own is
-- drawn under it all, so the bronze template never shows through again.
local function OlyButtonPaint(button)
  if rawget(button, "guildyFlat") then return end
  rawset(button, "guildyFlat", true)
  local m = OlyMode()
  -- the hover wash first: it swaps the template's gold hover art out, and what it leaves is
  -- ours (kept by the sweep below)
  OlyHover(button, 0.15)
  local hover = button.GetHighlightTexture and button:GetHighlightTexture()
  local normal = m.card
  local pushed = { 0.220, 0.232, 0.264 }
  local sunk = m.ground
  -- the template's border art can also live in a NineSlice child frame, which the texture sweep
  -- below never sees: it fades away, our flat faces and hairline are drawn instead
  local nine = rawget(button, "NineSlice")
  if type(nine) == "table" and nine.SetAlpha then pcall(nine.SetAlpha, nine, 0) end
  local painted = {}
  local anyFace = false
  local faces = {}
  if button.GetNormalTexture then faces[#faces + 1] = { button:GetNormalTexture(), normal } end
  if button.GetPushedTexture then faces[#faces + 1] = { button:GetPushedTexture(), pushed } end
  if button.GetDisabledTexture then faces[#faces + 1] = { button:GetDisabledTexture(), sunk } end
  for _, face in ipairs(faces) do
    if face[1] then
      face[1]:SetTexture(WHITE)
      face[1]:SetAllPoints()
      face[1]:SetVertexColor(face[2][1], face[2][2], face[2][3], 1)
      painted[face[1]] = true
      anyFace = true
    end
  end
  -- every other art texture of the template goes (this client's bronze pieces live here)
  for _, region in ipairs(OlyTextures(button)) do
    if region ~= hover and region ~= rawget(button, "Icon") and not painted[region] then
      pcall(region.Hide, region)
    end
  end
  if not anyFace then
    -- no state faces on this template: one flat ink fill of our own carries the button
    local fill = button:CreateTexture(nil, "BACKGROUND", nil, 1)
    fill:SetAllPoints()
    fill:SetColorTexture(normal[1], normal[2], normal[3], 1)
    button.OlyFill = fill
  end
  -- a thin hairline around the flat fill, so the button reads on the ink ground
  OlyEdges(button, m.hair, "BORDER")
  OlyLabel(button, { 0.980, 0.980, 0.990 })
end

-- EditBox: flat ink with a hairline edge, our body face
local function OlyEditPaint(box)
  if rawget(box, "guildyEdit") then return end
  rawset(box, "guildyEdit", true)
  local m = OlyMode()
  OlyHideArt(box)
  local fill = box:CreateTexture(nil, "BACKGROUND", nil, 1)
  fill:SetAllPoints()
  fill:SetColorTexture(m.ground[1], m.ground[2], m.ground[3], 1)
  OlyEdges(box, m.hair)
  pcall(box.SetTextColor, box, m.heading[1], m.heading[2], m.heading[3])
  local W = OlyWidgets()
  if W and W.OLY_BODY then
    local _, size = box:GetFont()
    pcall(box.SetFont, box, W.OLY_BODY, size or 12)
  end
end

-- Checkbox: flat square with a hairline edge and a bold tick; the game's gold check art goes
local function OlyCheckboxPaint(check)
  if rawget(check, "guildyCheck") then return end
  rawset(check, "guildyCheck", true)
  local m = OlyMode()
  local W = OlyWidgets()
  -- CheckButton restores its own faces on click, SetChecked and enable.
  -- Remove them before drawing our box; alpha covers clients rejecting nil.
  for _, region in ipairs(OlyTextures(check)) do
    pcall(region.SetAlpha, region, 0)
    pcall(region.Hide, region)
  end
  for _, state in ipairs({ "Normal", "Pushed", "Disabled", "Highlight", "Checked", "DisabledChecked" }) do
    local get, set = check["Get" .. state .. "Texture"], check["Set" .. state .. "Texture"]
    local face = get and get(check)
    if face then pcall(face.SetAlpha, face, 0) end
    if set then pcall(set, check, nil) end
  end
  local box = check:CreateTexture(nil, "BACKGROUND", nil, 1)
  box:SetSize(15, 15)
  box:SetPoint("LEFT", 3, 0)
  box:SetColorTexture(m.ground[1], m.ground[2], m.ground[3], 1)
  for i, s in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
    local e = check:CreateTexture(nil, "OVERLAY", nil, 6)
    if s == "TOP" then
      e:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
      e:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
      e:SetHeight(1)
    elseif s == "BOTTOM" then
      e:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 0, 0)
      e:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
      e:SetHeight(1)
    elseif s == "LEFT" then
      e:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
      e:SetPoint("BOTTOMLEFT", box, "BOTTOMLEFT", 0, 0)
      e:SetWidth(1)
    else
      e:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, 0)
      e:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
      e:SetWidth(1)
    end
    e:SetColorTexture(m.hair[1], m.hair[2], m.hair[3], 1)
  end
  local tick = check:CreateFontString(nil, "OVERLAY")
  tick:SetFont((W and W.OLY_BOLD) or "Fonts\\ARIALN.TTF", 12, "")
  tick:SetText("x")
  tick:SetTextColor(m.heading[1], m.heading[2], m.heading[3])
  tick:SetPoint("CENTER", box, "CENTER", 0, 1)
  local function Refresh()
    pcall(tick.SetShown, tick, check.GetChecked and check:GetChecked() or false)
  end
  check.OlyCheckTick = Refresh
  if hooksecurefunc then pcall(hooksecurefunc, check, "SetChecked", Refresh) end
  check:HookScript("OnClick", Refresh)
  check:HookScript("OnShow", Refresh)
  Refresh()
end

-- Bottom/top tab: our main window's tab (Shell.lua's strip) - a transparent body with the label
-- in our ink, and on the ACTIVE tab a 3px ink underline sitting 1px above the chip's bottom edge.
-- No fills, no separators. The game's gold tab art goes; the click handlers stay.
-- The template's own functions (PanelTemplates_SetTab/_SelectTab/_DeselectTab/_TabResize and
-- PanelTemplates_SetNumTabs, all called after this paint by the window and the options) re-set
-- and re-show the Left/Middle/Right pieces and the normal/checked state faces every time they
-- run, so a one-time Hide loses to the next tab switch. The sweep below therefore runs inside
-- OlyRefresh, and the post-hooks re-run it after every one of those functions: template art is
-- hidden and alpha-0ed again. Alpha 0 is the second lock - even where the template shows a
-- piece again, it stays invisible until something sets an alpha on it.
local function OlyTabSweep(tab)
  local bar = rawget(tab, "OlyBar")
  for _, region in ipairs(OlyTextures(tab)) do
    if region ~= bar then
      pcall(region.SetAlpha, region, 0)
      pcall(region.Hide, region)
    end
  end
  local nine = rawget(tab, "NineSlice")
  if type(nine) == "table" then
    pcall(nine.SetAlpha, nine, 0)
    if nine.GetRegions then
      for _, region in ipairs({ nine:GetRegions() }) do
        if type(region) == "table" and region.SetAlpha then pcall(region.SetAlpha, region, 0) end
      end
    end
  end
  -- the button state faces the engine shows on its own (the checked glow, the highlight): the
  -- getters' faces are alpha-0ed, then the setters are cleared where the client accepts nil
  -- (the alpha 0 above stays as the fallback where it does not)
  for _, getter in ipairs({ "GetNormalTexture", "GetCheckedTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
    local get = tab[getter]
    if type(get) == "function" then
      local ok, face = pcall(get, tab)
      if ok and type(face) == "table" and face.SetAlpha then pcall(face.SetAlpha, face, 0) end
    end
  end
  for _, setter in ipairs({ "SetNormalTexture", "SetCheckedTexture", "SetPushedTexture", "SetDisabledTexture", "SetHighlightTexture" }) do
    local set = tab[setter]
    if type(set) == "function" then pcall(set, tab, nil) end
  end
end

local function OlyTabPaint(tab)
  if rawget(tab, "guildyChip") then return end
  rawset(tab, "guildyChip", true)
  local W = OlyWidgets()
  local label = tab.GetFontString and tab:GetFontString()
  tab.OlyBar = tab:CreateTexture(nil, "OVERLAY", nil, 7)
  tab.OlyBar:SetHeight(3)
  tab.OlyBar:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 1)
  tab.OlyBar:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", 0, 1)
  function tab:OlyRefresh(active)
    local mode = OlyMode()
    self.OlyActive = active == true
    OlyTabSweep(self) -- every refresh re-hides/re-alpha-0s what the template last re-showed
    if self.OlyBar then
      pcall(self.OlyBar.SetAlpha, self.OlyBar, 1)
      self.OlyBar:SetShown(active == true)
      self.OlyBar:SetColorTexture(mode.heading[1], mode.heading[2], mode.heading[3], 1)
    end
    if label then
      -- Selawik lacks Cyrillic and Hangul. Retain the client font on those tabs.
      local locale = ns.Locale and ns.Locale.current
      if W and W.OLY_BOLD and locale ~= "koKR" and locale ~= "ruRU" and locale ~= "ukUA" then
        local s = select(2, label:GetFont())
        pcall(label.SetFont, label, W.OLY_BOLD, s or 10)
      end
      local c = active and mode.heading or mode.muted -- active: heading ink; inactive: grey
      label:SetTextColor(c[1], c[2], c[3])
    end
  end
  tab:OlyRefresh(tab.GetChecked and tab:GetChecked() or false)
  -- keep the chips in step with the selected tab, and the template art gone: whenever the game's
  -- tab functions re-mark a tab (SetTab/SelectTab/DeselectTab/TabResize/SetNumTabs), the chips
  -- refresh after it - the sweep in OlyRefresh hides and alpha-0s whatever they just re-showed
  if hooksecurefunc and not ns.Skin.OlyTabHooks then
    ns.Skin.OlyTabHooks = true
    local function Each(frame, fn)
      local list = type(frame) == "table" and rawget(frame, "OlyTabs") or nil
      if list then
        for _, t in ipairs(list) do
          if t.OlyRefresh then pcall(fn, t) end
        end
      end
    end
    pcall(hooksecurefunc, "PanelTemplates_SetTab", function(frame, index)
      Each(frame, function(t) t:OlyRefresh((t.GetID and t:GetID() or 0) == index) end)
    end)
    pcall(hooksecurefunc, "PanelTemplates_SelectTab", function(t)
      if type(t) == "table" and t.OlyRefresh then pcall(t.OlyRefresh, t, true) end
    end)
    pcall(hooksecurefunc, "PanelTemplates_DeselectTab", function(t)
      if type(t) == "table" and t.OlyRefresh then pcall(t.OlyRefresh, t, false) end
    end)
    pcall(hooksecurefunc, "PanelTemplates_TabResize", function(t)
      if type(t) == "table" and t.OlyRefresh then pcall(t.OlyRefresh, t, t.OlyActive == true) end
    end)
    pcall(hooksecurefunc, "PanelTemplates_SetNumTabs", function(frame)
      Each(frame, function(t) t:OlyRefresh(false) end)
    end)
  end
  -- the engine shows the checked face on SetChecked and swaps in the highlight font on hover:
  -- refresh after both, with the state this chip was last marked with
  if hooksecurefunc and tab.SetChecked then
    pcall(hooksecurefunc, tab, "SetChecked", function(self)
      if type(self) == "table" and self.OlyRefresh then
        pcall(self.OlyRefresh, self, self.GetChecked and self:GetChecked() or false)
      end
    end)
  end
  if tab.HookScript then
    pcall(tab.HookScript, tab, "OnEnter", function(self) if self.OlyRefresh then pcall(self.OlyRefresh, self, self.OlyActive == true) end end)
    pcall(tab.HookScript, tab, "OnLeave", function(self) if self.OlyRefresh then pcall(self.OlyRefresh, self, self.OlyActive == true) end end)
    pcall(tab.HookScript, tab, "OnShow", function(self) if self.OlyRefresh then pcall(self.OlyRefresh, self, self.OlyActive == true) end end)
  end
  -- this frame keeps its chip list, so a refresh reaches every chip of the strip
  local owner = tab.GetParent and tab:GetParent()
  if type(owner) == "table" then
    local list = rawget(owner, "OlyTabs") or {}
    list[#list + 1] = tab
    rawset(owner, "OlyTabs", list)
  end
end

-- The close template can be texture-only. Give it a label of its own.
local function OlyClosePaint(button)
  if button.OlyCloseMark then return end
  local mark = button:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  local W = OlyWidgets()
  if W and W.OLY_BOLD then mark:SetFont(W.OLY_BOLD, 16) end
  local ink = OlyMode().heading
  mark:SetTextColor(ink[1], ink[2], ink[3])
  mark:SetPoint("CENTER", button, "CENTER", 0, 0)
  mark:SetText("X")
  button.OlyCloseMark = mark
  -- WoW shows the template faces again on mouse-up and enable. Fade the pieces
  -- and detach state textures, including faces missing from GetRegions().
  for _, region in ipairs(OlyTextures(button)) do
    pcall(region.SetAlpha, region, 0)
    pcall(region.Hide, region)
  end
  for _, state in ipairs({ "Normal", "Pushed", "Disabled", "Highlight" }) do
    local get, set = button["Get" .. state .. "Texture"], button["Set" .. state .. "Texture"]
    local face = get and get(button)
    if face then pcall(face.SetAlpha, face, 0) end
    if set then pcall(set, button, nil) end
  end
  OlyHover(button, 0.2)
end

-- Side tab (the rounded tabs outside the right edge): flat ink with the icon on it; checked
-- (the tab in use) reads brighter. The icon texture and the tab's mask stay.
local function OlySidePaint(tab)
  if rawget(tab, "guildySide") then return end
  rawset(tab, "guildySide", true)
  OlyHideArt(tab, tab.Icon, tab.Mask)
  local m = OlyMode()
  local fill = tab:CreateTexture(nil, "BACKGROUND", nil, 1)
  fill:SetAllPoints()
  tab.OlyFill = fill
  local edge = tab:CreateTexture(nil, "OVERLAY", nil, 6)
  edge:SetPoint("TOPLEFT", tab, "TOPLEFT", 0, 0)
  edge:SetPoint("BOTTOMLEFT", tab, "BOTTOMLEFT", 0, 0)
  edge:SetWidth(1)
  tab.OlyEdge = edge
  function tab:OlyRefresh(checked)
    local mode = OlyMode()
    self.OlyFill:SetColorTexture(checked and mode.track[1] or mode.ground[1],
      checked and mode.track[2] or mode.ground[2], checked and mode.track[3] or mode.ground[3], 1)
    self.OlyEdge:SetColorTexture(mode.hair[1], mode.hair[2], mode.hair[3], 1)
  end
  if hooksecurefunc then
    pcall(hooksecurefunc, tab, "SetChecked", function()
      if tab.OlyRefresh then pcall(tab.OlyRefresh, tab, tab.GetChecked and tab:GetChecked() or false) end
    end)
  end
  tab:OlyRefresh(tab.GetChecked and tab:GetChecked() or false)
end

-- Window (ButtonFrameTemplate): the ornate border, the parchment backdrop, the title-bar art and
-- the portrait ring go (NineSlice + Bg faded, the template's own art textures hidden); a flat ink
-- ground and a thin hairline frame drawn instead. The portrait keeps its own content (our logo or
-- the guild crest drawn over it).
local function OlyWindowPaint(frame)
  if rawget(frame, "guildyShell") then return end
  rawset(frame, "guildyShell", true)
  local nine = rawget(frame, "NineSlice")
  if type(nine) == "table" and nine.SetAlpha then pcall(nine.SetAlpha, nine, 0) end
  local bg = rawget(frame, "Bg")
  if type(bg) == "table" and bg.SetAlpha then pcall(bg.SetAlpha, bg, 0) end
  OlyHideArt(frame)
  local portrait = rawget(frame, "PortraitContainer")
  if type(portrait) == "table" then
    for _, region in ipairs(OlyTextures(portrait)) do
      if region ~= rawget(portrait, "portrait") then pcall(region.Hide, region) end
    end
  end
  local m = OlyMode()
  local ground = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
  ground:SetAllPoints()
  ground:SetColorTexture(m.ground[1], m.ground[2], m.ground[3], 1)
  frame.OlyGround = ground
  frame.OlyArt = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
  frame.OlyArt:SetAllPoints()
  pcall(frame.OlyArt.SetTexture, frame.OlyArt, "Interface\\AddOns\\Mytikas\\Media\\paper-topo-dark")
  frame.OlyEdges = OlyEdges(frame, m.hair, "OVERLAY")
end

-- Scroll frame (UIPanelScrollFrameTemplate): the template's inset/border art around the scroll area
-- goes in BOTH looks - our slim bar paints the track instead (UI/Widgets.lua W.SlimScrollBar, handed
-- here by W.StyleScroll). EllesmereUI's own scroll bar skin is for another template, so this painter
-- only takes what the template left: the NineSlice and the region art. Called again it does nothing new.
local function OlyScrollPaint(frame)
  local nine = rawget(frame, "NineSlice")
  if type(nine) == "table" and nine.SetAlpha then pcall(nine.SetAlpha, nine, 0) end
  OlyHideArt(frame)
end
-- (registered here, after the painter exists: the PAINT table above is built before it)
PAINT.Scroll = function(s, frame) OlyScrollPaint(frame) end

-- kind -> our painter, used only when no EllesmereUI skin paints the frames
local OLY = {
  Window = OlyWindowPaint,
  Panel = function() end, -- (W.Box paints its own flat ink backdrop, UI/Widgets.lua)
  Button = OlyButtonPaint,
  IconButton = OlyButtonPaint,
  EditBox = OlyEditPaint,
  Checkbox = OlyCheckboxPaint,
  Tab = OlyTabPaint,
  CloseButton = OlyClosePaint,
  SideTab = OlySidePaint,
  Scroll = OlyScrollPaint,
}

-- Paints frame in EllesmereUI's theme as `kind` (a key of PAINT); a frame made before EllesmereUI handed
-- its functions over is painted when they come. Without EllesmereUI it paints our own flat look (OLY).
function Skin.Apply(kind, frame, opts)
  if type(frame) ~= "table" then return frame end
  if S then
    Paint(kind, frame, opts)
  elseif waiting then
    waiting[#waiting + 1] = { kind, frame, opts }
  else
    local paint = OLY[kind]
    if paint then ns.Try(paint, frame, opts) end
  end
  return frame
end

-- EllesmereUI's callback (also called by the tests with a fake S)
function Skin.Receive(s)
  if type(s) ~= "table" then return end
  S = s
  local list = waiting
  waiting = nil
  for _, entry in ipairs(list or {}) do Paint(entry[1], entry[2], entry[3]) end
end

local eui = rawget(_G, "EllesmereUI")
if type(eui) == "table" and type(eui.RegisterSkin) == "function" then
  waiting = {}
  ns.Try(eui.RegisterSkin, NAME, Skin.Receive)
  -- EllesmereUI calls back at PLAYER_LOGIN, or never when the player turned skinning off for Guildy:
  -- then the frames waiting for it are let go (turned on later, only frames made from then on are skinned)
  local watch = ns.CreateFrame("Frame")
  watch:RegisterEvent("PLAYER_LOGIN") -- (comes once a session)
  watch:SetScript("OnEvent", function()
    if C_Timer and C_Timer.After then
      C_Timer.After(10, function()
        if S then waiting = nil return end
        -- EllesmereUI never called back (skinning off for Guildy, or gone): the frames that
        -- waited for it are not dropped - our flat look paints them, or they would keep
        -- Blizzard's red/bronze template art for the rest of the session
        local list = waiting
        waiting = nil
        for _, entry in ipairs(list or {}) do
          local paint = OLY[entry[1]]
          if paint and type(entry[2]) == "table" then ns.Try(paint, entry[2], entry[3]) end
        end
      end)
    end
  end)
end
