-- Small UI toolkit shared with Raidy and KeepOrSell (same author): dark boxes with a gold border,
-- Morpheus headings, Blizzard atlases with a plain fallback, a pooled scroll list, a lightweight
-- dropdown menu and bottom tabs. Guildy additions at the end: bars, segmented control, resize grip.
local _, ns = ...

local W = {}
ns.Widgets = W

-- Olympus Guild: OUR badge everywhere - the roundel with the guild's mountain art the addon
-- list uses (portrait, side tabs, the options icon), never the game's tabard icon again
W.LOGO = "Interface\\AddOns\\OlympusMytikas\\Media\\olympus-logo"
-- Olympus Guild: our two selawik faces, probed once on a throwaway font string; the shipped
-- fonts stay as fallbacks (the same probe our addon's Whitepaper.lua runs).
local OLY_BODY, OLY_BOLD
do
  local make = ns.CreateFrame or CreateFrame
  local host = make("Frame", nil, UIParent)
  host:Hide()
  local probe = host:CreateFontString(nil, "OVERLAY")
  local function works(path)
    if not path then return false end
    local ok, loaded = pcall(function()
      probe:SetFont(path, 12)
      return probe:GetFont()
    end)
    return ok and type(loaded) == "string" and loaded:lower():find("selawik", 1, true) ~= nil
  end
  OLY_BODY = works("Interface\\AddOns\\OlympusMytikas\\Media\\Fonts\\selawik.ttf") and "Interface\\AddOns\\OlympusMytikas\\Media\\Fonts\\selawik.ttf" or nil
  OLY_BOLD = works("Interface\\AddOns\\OlympusMytikas\\Media\\Fonts\\selawikb.ttf") and "Interface\\AddOns\\OlympusMytikas\\Media\\Fonts\\selawikb.ttf" or nil
  probe:SetParent(nil)
  host:SetParent(nil)
end
ns.Widgets.OLY_BODY = OLY_BODY -- (UI/Main.lua: the title bar)
ns.Widgets.OLY_BOLD = OLY_BOLD
-- Olympus Guild: our bold face is the heading face; the serif quest faces (Morpheus, the client's
-- quest title font) are out - they were the old addon's look. Our main window's own bold fallback
-- (Fonts\2002B.TTF, Whitepaper.lua) is the fallback here.
W.HEADER_FONT = OLY_BOLD or "Fonts\\2002B.TTF"
-- Olympus Guild: our two palettes, the exact values of our addon's Whitepaper.lua. The mode is
-- read from our addon's own dark mode (OlympusMytikasDB.darkMode); applied at load, when the
-- window shows (UI/Main.lua) and live through our addon's OnThemeChanged (Core/Init.lua).
W.OLY = {
  -- The exact values of our main window's theme tables (DESIGN_TOKENS.md, Whitepaper.lua)
  dark = {
    accent  = { 0.620, 0.650, 0.690 }, -- our dark SUB: lines, borders, muted accents
    heading = { 0.840, 0.850, 0.870 }, -- our dark INK: headings on the dark window
    muted   = { 0.620, 0.650, 0.690 }, -- our dark SUB: secondary text
    ground  = { 0.100, 0.105, 0.120 }, -- our dark PAPER
    hair    = { 0.420, 0.440, 0.480 }, -- our dark HAIR: hairlines and card edges
    track   = { 0.100, 0.105, 0.120 }, -- our dark PAPER: recessed bar tracks on cards
    card    = { 0.160, 0.170, 0.200 }, -- our dark CARD: panel fill (OM.Card)
    soft    = { 0.580, 0.600, 0.640 }, -- our dark SOFT: hints and footers
    barfill = { 0.550, 0.580, 0.640 }, -- our dark BARFILL: chart bar fill
  },
  light = {
    accent  = { 0.835, 0.845, 0.855 }, -- our light HAIR
    heading = { 0.078, 0.082, 0.090 }, -- our light INK: ink text on paper
    muted   = { 0.450, 0.470, 0.500 }, -- our light SUB
    ground  = { 0.949, 0.953, 0.961 }, -- our PAPER
    hair    = { 0.835, 0.845, 0.855 },
    track   = { 0.078, 0.082, 0.090 }, -- our light recessed track (dark on the white card)
    card    = { 1, 1, 1 },             -- our light CARD: white card on paper (OM.Card)
    soft    = { 0.500, 0.520, 0.550 }, -- our light SOFT
    barfill = { 0.078, 0.082, 0.090 }, -- our light BARFILL
  },
}
-- Decoupled copies, NOT aliases of the W.OLY sources: OlyApplyTheme mutates these in place,
-- so aliasing dark.accent/dark.heading would overwrite the dark source on a light pass and
-- dark mode could never restore it (the black-text-in-dark-mode bug). Sources stay pristine.
W.GOLD = { W.OLY.dark.accent[1], W.OLY.dark.accent[2], W.OLY.dark.accent[3] }
W.PARCHMENT = { W.OLY.dark.heading[1], W.OLY.dark.heading[2], W.OLY.dark.heading[3] }
W.ICON_YES = "Interface\\RaidFrame\\ReadyCheck-Ready"
W.ICON_NO = "Interface\\RaidFrame\\ReadyCheck-NotReady"
W.ICON_WAIT = "Interface\\RaidFrame\\ReadyCheck-Waiting"

local BACKDROP = {
  bgFile = "Interface\\Buttons\\WHITE8x8",
  edgeFile = "Interface\\Buttons\\WHITE8x8", -- Olympus: a crisp 1px edge, never the parchment corner art
  edgeSize = 1,
  insets = { left = 0, right = 0, top = 0, bottom = 0 },
}

-- Olympus: a flat grey hover wash in place of the game's gold quest-title highlight
local function OlyHover(f, alpha)
  f:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  local h = f.GetHighlightTexture and f:GetHighlightTexture()
  if h then
    h:SetVertexColor(0.620, 0.650, 0.690, 1)
    if h.SetAlpha then h:SetAlpha(alpha or 0.12) end
  end
end
W.OlyHover = OlyHover -- (the tabs' rows and cells use it too)

-- Dark box with a gold-tinted border, like the panels of the quest log
function W.Box(parent, shade, border)
  local box = ns.CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  shade, border = shade or 0.08, border or 1
  if box.SetBackdrop then
    box:SetBackdrop(BACKDROP)
    -- Olympus Guild: our card (OM.Card, the main window's unit) - the CARD face over the window's
    -- paper, edged with a full-strength 1px hairline. The old knobs stay: shade is unused, border
    -- is the hairline's alpha.
    local mode = W.OlyDark() and W.OLY.dark or W.OLY.light
    box:SetBackdropColor(mode.card[1], mode.card[2], mode.card[3], 1)
    box:SetBackdropBorderColor(mode.hair[1], mode.hair[2], mode.hair[3], border)
  end
  -- (EllesmereUI's flat panel instead, painted before anything is drawn into the box: it fades the
  -- textures the box holds when it is painted)
  return ns.Skin.Apply("Panel", box)
end

-- The look of Guildy's floating panels (the activity score panel, the item tooltips): an opaque dark
-- ground, a full gold border, soft shadow rings around it, above everything and kept on the screen.
-- frame: a W.Box, or with opts.tooltip a GameTooltip whose own NineSlice/backdrop is hidden for a ground
-- of Guildy's beneath its lines (frame.Ground; a W.Box is its own). frame.Shadow holds the rings.
local FLOAT_GROUND = { 0.100, 0.105, 0.120 } -- Olympus dark paper (was warm black)
local FLOAT_SHADOW = { 0.50, 0.50, 0.50, 0.1 }

-- The theme application: in place, so every holder of a palette table follows. Frames already
-- built repaint on their next rebuild; the window's own chrome (Blizzard's frame art) stays art.
function W.OlyDark()
  local db = rawget(_G, "OlympusMytikasDB")
  return type(db) == "table" and db.darkMode == true
end

local function OlySet(t, s) t[1], t[2], t[3] = s[1], s[2], s[3] end

function W.OlyApplyTheme()
  local mode = W.OlyDark() and W.OLY.dark or W.OLY.light
  OlySet(W.GOLD, mode.accent)        -- W.GOLD is its own copy of the accent values (borders, hairlines, scroll)
  OlySet(W.PARCHMENT, mode.heading)  -- W.PARCHMENT is its own copy of the heading values (never alias the W.OLY sources)
  OlySet(FLOAT_GROUND, mode.ground)  -- the floating panels' ground
  return W.OlyDark()
end

W.OlyApplyTheme() -- (saved variables are not read yet this early: the dark default; re-applied at ADDON_LOADED)

local function HideBlizzardBackdrop(frame)
  local nine = rawget(frame, "NineSlice")
  if type(nine) == "table" and nine.SetAlpha then nine:SetAlpha(0) end
  if frame.SetBackdrop then pcall(frame.SetBackdrop, frame, nil) end
  -- Olympus: classic-style tooltips draw their border from the template's own regions: those go too
  for _, region in ipairs({ frame:GetRegions() }) do
    if type(region) == "table" and region.GetObjectType and region:GetObjectType() == "Texture" then
      pcall(region.Hide, region)
    end
  end
end

function W.FloatingPanel(frame, opts)
  local ground = frame
  if opts and opts.tooltip then
    HideBlizzardBackdrop(frame)
    -- the game sets its tooltip style again when one is shown: hidden again each time
    frame:HookScript("OnShow", HideBlizzardBackdrop)
    ground = ns.CreateFrame("Frame", nil, frame, BackdropTemplateMixin and "BackdropTemplate" or nil)
    ground:SetAllPoints(frame)
    local level = frame:GetFrameLevel()
    ground:SetFrameLevel(math.max(0, (type(level) == "number" and level or 1) - 1))
    if ground.SetBackdrop then ground:SetBackdrop(BACKDROP) end
  end
  frame.Ground = ground
  ground:SetBackdropColor(FLOAT_GROUND[1], FLOAT_GROUND[2], FLOAT_GROUND[3], 1)
  ground:SetBackdropBorderColor(W.GOLD[1], W.GOLD[2], W.GOLD[3], 1)
  frame.Shadow = {}
  for i, alpha in ipairs(FLOAT_SHADOW) do
    local shadow = ground:CreateTexture(nil, "BACKGROUND", nil, -8)
    shadow:SetColorTexture(0, 0, 0, alpha)
    shadow:SetPoint("TOPLEFT", -i * 2 + 1, i * 2 - 1)
    shadow:SetPoint("BOTTOMRIGHT", i * 2 + 1, -i * 2 - 3)
    frame.Shadow[i] = shadow
  end
  frame:SetFrameStrata("TOOLTIP")
  frame:SetClampedToScreen(true)
  return frame
end

function W.SetAtlasOr(texture, atlas, r, g, b)
  if C_Texture and C_Texture.GetAtlasExists and C_Texture.GetAtlasExists(atlas) then
    texture:SetAtlas(atlas)
  else
    texture:SetColorTexture(r, g, b, 0.8)
  end
end

-- Whether a texture file ships with the client; unknown (no GetFileIDFromPath) counts as yes
function W.TextureExists(path)
  local lookup = rawget(_G, "GetFileIDFromPath")
  if not lookup then return true end
  local ok, id = pcall(lookup, path)
  return ok and id ~= nil
end

-- Small square button with an icon (header menu): looks like a panel button, tooltip on hover
function W.IconButton(parent, texture, size, onClick, title, tip)
  local button = ns.CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  button:SetSize(size or 28, size or 28)
  button:SetText("")
  button.Icon = button:CreateTexture(nil, "OVERLAY")
  button.Icon:SetSize((size or 28) - 10, (size or 28) - 10)
  button.Icon:SetPoint("CENTER")
  button.Icon:SetTexture(texture)
  button.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  button:SetScript("OnClick", onClick)
  if title then W.Tooltip(button, title, tip) end
  return ns.Skin.Apply("IconButton", button)
end

-- Olympus Guild: a heading in our bold face over a flat hairline - the quest book font and its
-- ornamental lore divider are out; our pages separate sections with 1px hairlines only
function W.Heading(parent, text, size, width)
  local label = parent:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  label:SetFont(W.HEADER_FONT, size or 16, "")
  label:SetTextColor(unpack(W.PARCHMENT))
  label:SetJustifyH("LEFT")
  label:SetText(text)
  local divider = parent:CreateTexture(nil, "ARTWORK")
  local mode = W.OlyDark() and W.OLY.dark or W.OLY.light
  divider:SetColorTexture(mode.hair[1], mode.hair[2], mode.hair[3], 1)
  divider:SetSize(width or 300, 1)
  divider:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
  label.Divider = divider
  return label
end

function W.Text(parent, template, text)
  template = template or "GameFontHighlight"
  local label = parent:CreateFontString(nil, "ARTWORK", template)
  label:SetJustifyH("LEFT")
  -- Olympus Guild: the game's template faces are out - their gold serif family was the old addon's
  -- look. The GameFontNormal family are our HEADINGS: our bold face, our heading colour, the size
  -- lifted like our pages lift labels (<= 10 +2, <= 12 +1); the small one is a column header (SUB).
  -- GameFontHighlight is our body: the body face in our heading colour. GameFontDisable is our
  -- hints: the body face in our hint grey. Callers that recolour after keep their own colour.
  local mode = W.OlyDark() and W.OLY.dark or W.OLY.light
  local size = select(2, label:GetFont()) or 12
  if template:find("^GameFontNormal") then
    if template == "GameFontNormalSmall" then
      pcall(label.SetFont, label, OLY_BOLD or W.HEADER_FONT, size)
      label:SetTextColor(mode.muted[1], mode.muted[2], mode.muted[3])
    else
      if size <= 10 then size = size + 2 elseif size <= 12 then size = size + 1 end
      pcall(label.SetFont, label, OLY_BOLD or W.HEADER_FONT, size)
      label:SetTextColor(mode.heading[1], mode.heading[2], mode.heading[3])
    end
  elseif template:find("^GameFontDisable") then
    if OLY_BODY then pcall(label.SetFont, label, OLY_BODY, size) end
    label:SetTextColor(mode.soft[1], mode.soft[2], mode.soft[3])
  else
    if OLY_BODY then pcall(label.SetFont, label, OLY_BODY, size) end
    label:SetTextColor(mode.heading[1], mode.heading[2], mode.heading[3])
  end
  if text then label:SetText(text) end
  return label
end

-- Sets full on a one-line label, or short where the label has no room for full
function W.Shorten(label, full, short)
  label:SetText(full)
  if label.IsTruncated and label:IsTruncated() then label:SetText(short) end
end

-- Width in px of the widest of texts in a font (a font object or its global name), at least min,
-- plus pad. Measured on one hidden font string; 0 for texts the client can't measure.
local measure
function W.FitWidth(font, texts, min, pad)
  if not measure then
    measure = UIParent:CreateFontString(nil, "ARTWORK")
    measure:Hide()
  end
  local object = type(font) == "string" and rawget(_G, font) or font
  if object then measure:SetFontObject(object) end
  local width = 0
  for _, text in ipairs(texts) do
    measure:SetText(text)
    width = math.max(width, measure:GetStringWidth() or 0)
  end
  return math.max(min or 0, math.ceil(width) + (pad or 0))
end

-- opts: {small = true (small font, for buttons in list rows), fit = {texts}: the button is as wide as
-- the longest of them from the start, so it keeps its width when its text changes between them,
-- pad = room in px around the text (default 24, small 20)}
function W.Button(parent, text, onClick, width, opts)
  opts = opts or {}
  local button = ns.CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  local pad = opts.pad or (opts.small and 20 or 24)
  if opts.small then
    for setter, font in pairs({
      SetNormalFontObject = "GameFontNormalSmall", SetHighlightFontObject = "GameFontHighlightSmall",
      SetDisabledFontObject = "GameFontDisableSmall",
    }) do
      local object = rawget(_G, font)
      if object and button[setter] then button[setter](button, object) end
    end
  end
  local base = width or 120
  if opts.fit then base = W.FitWidth(opts.small and "GameFontNormalSmall" or "GameFontNormal", opts.fit, base, pad) end
  button:SetSize(base, 22)
  -- the given width is a minimum: longer texts (also set later) widen the button instead of overflowing,
  -- up to opts.maxWidth, beyond which the text is cut off with "..."
  local function Fit()
    local label = button:GetFontString()
    if not label then return end
    if opts.maxWidth then label:SetWidth(0) end -- measure the full text
    local textWidth = label:GetStringWidth()
    if not textWidth then return end
    local fitted = math.max(base, math.ceil(textWidth) + pad)
    if opts.maxWidth and fitted > opts.maxWidth then
      fitted = opts.maxWidth
      label:SetWordWrap(false)
      label:SetWidth(fitted - pad)
    end
    button:SetWidth(fitted)
  end
  if hooksecurefunc then hooksecurefunc(button, "SetText", Fit) end
  button:SetText(text)
  button:SetScript("OnClick", onClick)
  -- Olympus Guild: our flat ink button paints in the skin fallback now (UI/Skin.lua), so every
  -- template button - this one, the icon buttons, the close buttons - wears the same look
  return ns.Skin.Apply("Button", button)
end

-- A handle over something that is changed while a tab is customized (a tile, a title card, the heading
-- of a column): a gold tint, lighter under the mouse, and an x at its right edge that takes the thing
-- away (handle.Remove; onRemove(handle), nil for a handle that never has one). The same everywhere.
function W.Handle(parent, onRemove)
  local handle = ns.CreateFrame("Button", nil, parent)
  handle.Fill = handle:CreateTexture(nil, "BACKGROUND")
  handle.Fill:SetAllPoints()
  handle.Fill:SetColorTexture(W.GOLD[1], W.GOLD[2], W.GOLD[3], 0.14)
  OlyHover(handle)
  handle.Remove = false
  if onRemove then
    local remove = ns.CreateFrame("Button", nil, handle)
    remove:SetSize(14, 16)
    remove:SetPoint("TOPRIGHT", -2, -1)
    remove.Text = W.Text(remove, "GameFontNormalSmall", "x")
    remove.Text:SetPoint("CENTER", 0, 1)
    OlyHover(remove)
    remove:SetScript("OnClick", function() onRemove(handle) end)
    W.Tooltip(remove, ns.L.BOARD_REMOVE)
    handle.Remove = remove
  end
  return handle
end

-- The two controls of an edit mode, the same on every tab: "Customize" / "Done", and left of it
-- "Preset" while customizing (presets() gives its menu items). They stand in the window's title bar,
-- left of the cog, so the toolbar of the tab keeps its room; they belong to the page, so they show
-- with their tab only. Returns the frame that holds them (tools.Edit, tools.Presets, tools:Set(editing)).
function W.EditTools(page, onToggle, presets, tip)
  local L = ns.L
  local tools = ns.CreateFrame("Frame", nil, page.Bar)
  tools:SetHeight(22)
  local cog = ns.UI and ns.UI.frame and ns.UI.frame.OptionsButton
  if cog then
    tools:SetPoint("RIGHT", cog, "LEFT", -8, 0)
    tools:SetFrameLevel(cog:GetFrameLevel() or 1) -- on the title bar's level, like the cog
  else
    page:Right(tools) -- (no window around the page: at the right end of its toolbar)
  end
  tools.Edit = W.Button(tools, L.BOARD_EDIT, onToggle, 80, { small = true, fit = { L.BOARD_EDIT, L.BOARD_DONE } })
  tools.Edit:SetPoint("RIGHT", 0, 0)
  W.Tooltip(tools.Edit, L.BOARD_EDIT, tip)
  if presets then
    tools.Presets = W.MenuButton(tools, L.BOARD_PRESET, presets, 90, 160)
    tools.Presets:SetPoint("RIGHT", tools.Edit, "LEFT", -6, 0)
    tools.Presets:Hide()
  end
  function tools:Set(editing)
    self.Edit:SetText(editing and L.BOARD_DONE or L.BOARD_EDIT)
    local width = self.Edit:GetWidth() or 80
    if presets then
      self.Presets:SetShown(editing == true)
      if editing then width = width + 6 + (self.Presets:GetWidth() or 90) end
    end
    self:SetWidth(width)
  end
  tools:Set(false)
  return tools
end

function W.Tooltip(frame, title, text)
  frame:SetScript("OnEnter", function(self)
    if self.sideTab then -- side tabs: beside the tab
      GameTooltip:SetOwner(self, "ANCHOR_NONE")
      GameTooltip:SetPoint("LEFT", self, "RIGHT", 6, 0)
    else
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    end
    GameTooltip:SetText(type(title) == "function" and title() or title)
    local body = type(text) == "function" and text() or text
    if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Hover area over a cut-off list cell: shows the full text, plus an optional explanation from
-- hint() (returns nil for none). Without a hint it only shows when the text doesn't fit.
function W.CellHint(cell, title, hint)
  local area = ns.CreateFrame("Frame", nil, cell:GetParent())
  area:SetAllPoints(cell)
  area:EnableMouse(true)
  area:SetScript("OnEnter", function(self)
    if not cell:IsShown() then return end
    local text = cell:GetText()
    local extra = hint and hint()
    local truncated = cell.IsTruncated and cell:IsTruncated()
    if not text or text == "" or not (truncated or extra) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    GameTooltip:AddLine(text, 1, 1, 1, true)
    if extra then GameTooltip:AddLine(extra, 0.8, 0.8, 0.8, true) end
    GameTooltip:Show()
  end)
  area:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return area
end

-- Hover area for a list row's icon + item name: only there the item tooltip shows (the rest of the
-- row stays free for buttons and their own tooltips). The tooltip uses row.itemId.
function W.ItemArea(row, width)
  local area = ns.CreateFrame("Frame", nil, row)
  area:SetPoint("TOPLEFT", 0, 0)
  area:SetPoint("BOTTOMLEFT", 0, 0)
  area:SetWidth(width)
  area:EnableMouse(true)
  area:SetScript("OnEnter", function(self)
    if not row.itemId then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:" .. row.itemId)
    GameTooltip:Show()
  end)
  area:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return area
end

-- Item icon with a thin border; returns the icon texture
function W.Icon(parent, size)
  local border = parent:CreateTexture(nil, "BORDER")
  border:SetSize(size + 2, size + 2)
  border:SetColorTexture(unpack(W.GOLD))
  local icon = parent:CreateTexture(nil, "ARTWORK")
  icon:SetSize(size, size)
  icon:SetPoint("CENTER", border)
  icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  icon.Border = border
  return icon
end

function W.ClassColor(class)
  if type(class) ~= "string" then return 1, 1, 1 end
  local colors = rawget(_G, "RAID_CLASS_COLORS")
  local color = colors and colors[class:upper()]
  if color then return color.r, color.g, color.b end
  return 1, 1, 1
end

function W.EditBox(parent, width, numeric)
  local box = ns.CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(width or 120, 20)
  box:SetAutoFocus(false)
  if numeric then box:SetNumeric(true) end
  box:SetScript("OnEscapePressed", box.ClearFocus)
  box:SetScript("OnEnterPressed", box.ClearFocus)
  return ns.Skin.Apply("EditBox", box)
end

-- Page scaffold --------------------------------------------------------------------------------------
-- Every view (tab or page) is built on the same two parts, so nothing moves when switching between
-- them: a toolbar row right of the portrait and the body below it with the same four edges everywhere.
-- (A status line under the body was tried and dropped: most views had nothing to say there, and it
-- cost every one of them a row. Hints and counts stand in the toolbar.)
W.BAR_X = 54      -- the toolbar starts here, clear of the portrait
W.BAR_H = 24
W.GAP = 8         -- between boxes
W.SIDE = 270      -- width of a sidebar box, the same in every view
W.SEARCH_W = 220

-- page.Bar, page.Body; page:Left(control) / page:Right(control) chain controls into the toolbar from
-- its left and right end; page:Fill(text) spans a text over the room between the two.
function W.Page(panel)
  local page = {}
  rawset(panel, "GuildyPage", page) -- (the controller goes along its toolbar, UI/Main.lua)
  page.Bar = ns.CreateFrame("Frame", nil, panel)
  page.Bar:SetPoint("TOPLEFT", W.BAR_X, -2)
  page.Bar:SetPoint("TOPRIGHT", 0, -2)
  page.Bar:SetHeight(W.BAR_H)
  page.Body = ns.CreateFrame("Frame", nil, panel)
  page.Body:SetPoint("TOPLEFT", 0, -(W.BAR_H + 6))
  page.Body:SetPoint("BOTTOMRIGHT", 0, 0)
  -- a one-line text (a hint, a count) between the controls chained from the left and from the right
  function page:Fill(text)
    if self.left then text:SetPoint("LEFT", self.left, "RIGHT", 12, 0) else text:SetPoint("LEFT", self.Bar, "LEFT", 2, 0) end
    if self.right then text:SetPoint("RIGHT", self.right, "LEFT", -12, 0) else text:SetPoint("RIGHT", self.Bar, "RIGHT", -2, 0) end
    text:SetWordWrap(false)
    return text
  end
  function page:Left(control, gap)
    if self.left then
      control:SetPoint("LEFT", self.left, "RIGHT", gap or 6, 0)
    else
      control:SetPoint("LEFT", self.Bar, "LEFT", gap or 0, 0)
    end
    self.left = control
    return control
  end
  function page:Right(control, gap)
    if self.right then
      control:SetPoint("RIGHT", self.right, "LEFT", -(gap or 6), 0)
    else
      control:SetPoint("RIGHT", self.Bar, "RIGHT", -(gap or 0), 0)
    end
    self.right = control
    return control
  end
  return page
end

-- Scroll list ----------------------------------------------------------------------------------------
-- createRow(row) builds a row once, updateRow(row, item, index) fills it.
-- Only the rows in view (and two beyond each edge) are built and filled: scroll.rows[i] is the row of
-- item i and exists once it was in view. A guild of 500 members otherwise meant 7800 widgets when the
-- member list opened and every row filled again on each roster update (tests/bench.lua).

function W.ScrollList(parent, rowHeight, createRow, updateRow)
  local scroll = ns.CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
  -- Olympus Guild: the template's border art goes and the bar is our slim one in BOTH looks -
  -- W.StyleScroll is the one entry every scroll frame of ours goes through. (It used to be styled
  -- only while EllesmereUI skinned us, which left the game's raw gold bar on every list otherwise.)
  W.StyleScroll(scroll, 8)
  local content = ns.CreateFrame("Frame", nil, scroll)
  scroll:SetScrollChild(content)
  content:SetSize(1, 1)
  scroll.rows = {}
  scroll.items = {}
  scroll.rowHeight = rowHeight
  local OVER = 2
  local round = 0 -- counts SetItems calls: a row filled in this round is not filled again while scrolling
  -- the bar (arrows, thumb) only while there is something to scroll: empty or short lists looked broken
  local BAR_ROOM = 22 -- the bar and its gap, right of the list
  local barShown
  -- Where the list sits in its parent, the right edge as it is without the bar: a list placed this way
  -- keeps room for the bar only while the bar shows (anchored by hand it always keeps the room)
  function scroll:Place(left, top, right, bottom)
    self.place = { left, top, right, bottom }
    self:ClearAllPoints()
    self:SetPoint("TOPLEFT", left, top)
    self:SetPoint("BOTTOMRIGHT", right - (barShown and BAR_ROOM or 0), bottom)
  end
  local function UpdateBar()
    local bar = scroll.ScrollBar
    if type(bar) ~= "table" or not bar.SetShown then return end
    local range = scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange() or 0
    local shown = (range or 0) > 0.5
    bar:SetShown(shown)
    if shown ~= barShown then
      barShown = shown
      local place = scroll.place
      if place then scroll:Place(place[1], place[2], place[3], place[4]) end
    end
  end
  scroll.UpdateBar = UpdateBar
  -- Builds and fills the rows in view that this round has not filled yet
  local function FillVisible()
    local items = scroll.items
    local height = scroll:GetHeight()
    -- no height yet (first frame of a panel): as many rows as any screen shows
    if type(height) ~= "number" or height < rowHeight then height = 1200 end
    local offset = scroll.GetVerticalScroll and scroll:GetVerticalScroll() or 0
    if type(offset) ~= "number" then offset = 0 end
    local first = math.max(1, math.floor(offset / rowHeight) + 1 - OVER)
    local last = math.min(#items, math.ceil((offset + height) / rowHeight) + OVER)
    for i = first, last do
      local row = scroll.rows[i]
      if not row then
        row = ns.CreateFrame("Frame", nil, content)
        row:SetHeight(rowHeight)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
        row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
        if i % 2 == 0 then
          local stripe = row:CreateTexture(nil, "BACKGROUND")
          stripe:SetAllPoints()
          stripe:SetColorTexture(1, 1, 1, 0.03)
        end
        createRow(row)
        -- controller: a row as wide as the list is found from its left end, where its name is (from
        -- its middle, a small button inside a row was nearer)
        if ns.Pad.Active() then ns.Pad.MeasureLeft(row) end
        scroll.rows[i] = row
      end
      if row.filledIn ~= round then
        row.filledIn = round
        row:Show()
        updateRow(row, items[i], i)
      end
    end
  end

  scroll:SetScript("OnSizeChanged", function(_, width)
    content:SetWidth(math.max(1, width or 1))
    UpdateBar()
    FillVisible()
  end)
  if scroll.HookScript then
    scroll:HookScript("OnScrollRangeChanged", function()
      UpdateBar()
      FillVisible()
    end)
    scroll:HookScript("OnVerticalScroll", FillVisible)
  end

  function scroll:SetItems(items)
    local width = self:GetWidth() or 0
    if width > 1 then content:SetWidth(width) end
    self.items = items
    round = round + 1
    -- rows past the end go; rows out of view keep what they showed until they come into view
    for i, row in pairs(self.rows) do
      if i > #items then row:Hide() end
    end
    content:SetHeight(math.max(1, #items * rowHeight))
    FillVisible()
    UpdateBar()
  end
  UpdateBar()

  return scroll
end

-- Restyle a UIPanelScrollFrameTemplate's bar as a slim flat track (the chat timeline look; white like
-- EllesmereUI's bars with its look, our grey otherwise). Gives the bar the given right inset inside the
-- scroll frame's parent; skips what a client's template lacks. The game's own scrolling is kept (wheel,
-- drag, the faded arrows). Called again it only re-places the bar.
local SLIM_EUI = { track = { 1, 1, 1, 0.08 }, thumb = { 1, 1, 1, 0.3 }, width = 4 }
local SLIM_GOLD = { track = { 0.620, 0.650, 0.690, 0.25 }, thumb = { 0.620, 0.650, 0.690, 1 }, width = 6 }
-- Olympus Guild: the one entry every scroll frame of ours goes through - the builders here
-- (W.ScrollList, W.InputArea) and any tab that makes one by hand. It hides the template's own
-- border/inset art the moment the frame exists (a frame queued for the skin is painted only when
-- EllesmereUI calls back, and the gold inset must never show even that long), hands the frame to
-- the skin as "Scroll" (its NineSlice fade in EllesmereUI's look, UI/Skin.lua), then draws our slim
-- bar: EllesmereUI's colours when it skins us, our grey otherwise (SLIM_EUI / SLIM_GOLD). The bar
-- keeps the game's own scrolling: mouse wheel, drag and the up/down arrows (their art is faded,
-- not taken away). Called again it only re-places the bar.
function W.StyleScroll(scroll, right)
  if type(scroll) ~= "table" or not scroll.GetRegions then return end
  for _, region in ipairs({ scroll:GetRegions() }) do
    if type(region) == "table" and region.GetObjectType and region:GetObjectType() == "Texture" then
      pcall(region.Hide, region)
    end
  end
  if ns.Skin and ns.Skin.Apply then pcall(ns.Skin.Apply, "Scroll", scroll) end
  W.SlimScrollBar(scroll, right)
end
function W.SlimScrollBar(scroll, right)
  local bar = scroll.ScrollBar
  if type(bar) ~= "table" then return end
  bar:ClearAllPoints()
  bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", (right or 6), 0)
  bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", (right or 6), 0)
  if rawget(bar, "guildySlim") then return end
  rawset(bar, "guildySlim", true)
  local look = ns.Skin.Active() and SLIM_EUI or SLIM_GOLD
  for _, key in ipairs({ "ScrollUpButton", "ScrollDownButton" }) do
    local button = bar[key]
    if type(button) == "table" then
      -- Olympus Guild: the art goes (alpha 0), but the button stays alive and clickable, so the
      -- arrows at the ends of the track keep scrolling (the mouse wheel scrolls the list anyway)
      button:SetAlpha(0)
      button:Show()
    end
  end
  for _, region in ipairs({ bar:GetRegions() }) do
    if region.GetObjectType and region:GetObjectType() == "Texture" and region ~= (bar.GetThumbTexture and bar:GetThumbTexture()) then
      region:SetAlpha(0) -- template track art
    end
  end
  bar:SetWidth(8)
  local track = bar:CreateTexture(nil, "BACKGROUND")
  track:SetPoint("TOP", 0, 0)
  track:SetPoint("BOTTOM", 0, 0)
  track:SetWidth(2)
  track:SetColorTexture(look.track[1], look.track[2], look.track[3], look.track[4])
  local thumb = bar.GetThumbTexture and bar:GetThumbTexture()
  if not thumb and bar.SetThumbTexture then
    -- a template without a thumb texture of its own: ours, flat (the same WHITE8X8 the widget look paints with)
    pcall(bar.SetThumbTexture, bar, "Interface\\Buttons\\WHITE8X8")
    thumb = bar.GetThumbTexture and bar:GetThumbTexture()
  end
  if thumb then
    if thumb.SetColorTexture then
      thumb:SetColorTexture(look.thumb[1], look.thumb[2], look.thumb[3], look.thumb[4])
    end
    if thumb.SetSize then thumb:SetSize(look.width, 24) end
  end
end

-- Dropdown menu ---------------------------------------------------------------------------------------
-- One shared menu; a full-screen catcher behind it closes it on any click outside.

local menu, catcher
local MENU_ROW = 18

local function CloseMenu()
  if menu then menu:Hide() end
  if catcher then catcher:Hide() end
end
W.CloseMenu = CloseMenu

local function BuildMenu()
  catcher = ns.CreateFrame("Button", nil, UIParent)
  catcher:SetAllPoints(UIParent)
  catcher:SetFrameStrata("FULLSCREEN")
  catcher:RegisterForClicks("AnyUp")
  catcher:SetScript("OnClick", CloseMenu)
  catcher:Hide()
  menu = W.Box(UIParent, 0.06, 0.9)
  menu:SetFrameStrata("FULLSCREEN_DIALOG")
  menu:SetClampedToScreen(true)
  menu:EnableMouse(true)
  menu.buttons = {}
  menu:Hide()
  -- Escape closes the menu (and only the menu: the game stops at the first special frame it hides);
  -- however it closes, the catcher goes with it, or it would swallow every click on the screen
  menu:SetScript("OnHide", function() if catcher then catcher:Hide() end end)
  _G.GuildyMenu = menu
  if type(UISpecialFrames) == "table" then tinsert(UISpecialFrames, "GuildyMenu") end
end

-- items: {{text, onClick, checked, disabled, isTitle, color = {r, g, b}, crossed, onRightClick}}
-- crossed: a red cross in place of the check (a value the filter leaves out). onRightClick: runs on a
-- right-click and keeps the menu open; rebuild() then gives the menu's new items.
-- In controller mode the items open as one of the game's own menus instead (ns.Pad.GameMenus): Guildy's
-- menu lies outside the guild window, where the controller's cursor never got. There a right-click does
-- not exist, and items with a Blizzard action (secure overlay) show greyed.
local function Colored(text, color)
  if not color then return text end
  return ("|cff%02x%02x%02x%s|r"):format(math.floor(color[1] * 255), math.floor(color[2] * 255), math.floor(color[3] * 255), text)
end

local function OpenGameMenu(anchor, items)
  local opened = ns.Try(_G.MenuUtil.CreateContextMenu, anchor, function(_, root)
    for _, item in ipairs(items) do
      local text = item.text or ""
      if item.isTitle then
        root:CreateTitle(text)
      else
        local mark = (item.crossed and W.ICON_NO) or (item.checked and W.ICON_YES) or nil
        if mark then text = "|T" .. mark .. ":14|t " .. text end
        local color = (item.disabled or item.crossed) and { 0.5, 0.5, 0.5 } or item.color
        local entry = root:CreateButton(Colored(text, color), function()
          if item.onClick then item.onClick() end
        end)
        if entry and entry.SetEnabled and (item.disabled or item.action) then entry:SetEnabled(false) end
      end
    end
  end)
  if not opened then return false end
  -- a context menu opens at the mouse, which stays wherever it was: under the button instead
  if opened.ClearAllPoints and opened.SetPoint then
    ns.Try(opened.ClearAllPoints, opened)
    ns.Try(opened.SetPoint, opened, "TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  end
  return true
end

-- the width of a label as written, not cut to its row
local function LabelWidth(label)
  local fn = label.GetUnboundedStringWidth
  local width = type(fn) == "function" and fn(label) or nil
  if type(width) ~= "number" then width = label:GetStringWidth() end
  return type(width) == "number" and width or 0
end
local MENU_MAX_WIDTH = 420

function W.OpenMenu(anchor, items, width, rebuild)
  if ns.Pad.GameMenus() and OpenGameMenu(anchor, items) then return end
  if not menu then BuildMenu() end
  width = width or 220
  local widest = 0 -- (the menu grows to its longest label: a label that broke onto a second line ran out of its row)
  for i, item in ipairs(items) do
    local button = menu.buttons[i]
    if not button then
      button = ns.CreateFrame("Button", nil, menu)
      button:SetHeight(MENU_ROW)
      button:SetPoint("TOPLEFT", 6, -6 - (i - 1) * MENU_ROW)
      button:SetPoint("RIGHT", -6, 0)
      OlyHover(button, 0.14)
      button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      button.Check = button:CreateTexture(nil, "ARTWORK")
      button.Check:SetSize(14, 14)
      button.Check:SetPoint("LEFT", 2, 0)
      button.Check:SetTexture(W.ICON_YES)
      button.Label = W.Text(button, "GameFontHighlightSmall")
      button.Label:SetPoint("LEFT", 20, 0)
      button.Label:SetPoint("RIGHT", -4, 0)
      -- items with an action (Blizzard guild buttons) get the secure overlay while hovered (UI/Commands.lua)
      button:HookScript("OnEnter", function(self)
        if self.action and self:IsEnabled() and ns.UI and ns.UI.ShowOverlay then ns.UI.ShowOverlay(self, self.action()) end
      end)
      menu.buttons[i] = button
    end
    button.Label:SetText(item.text)
    widest = math.max(widest, LabelWidth(button.Label))
    if item.isTitle then
      button.Label:SetTextColor(W.PARCHMENT[1], W.PARCHMENT[2], W.PARCHMENT[3])
    elseif item.disabled then
      button.Label:SetTextColor(0.5, 0.5, 0.5)
    elseif item.color then
      button.Label:SetTextColor(unpack(item.color))
    else
      button.Label:SetTextColor(1, 1, 1)
    end
    button.Check:SetTexture(item.crossed and W.ICON_NO or W.ICON_YES)
    button.Check:SetShown(item.checked == true or item.crossed == true)
    if item.crossed then button.Label:SetTextColor(0.5, 0.5, 0.5) end
    button:SetEnabled(not item.disabled and not item.isTitle)
    button.action = item.action
    button:SetScript("OnClick", function(_, mouse)
      if mouse == "RightButton" then
        if item.onRightClick then
          item.onRightClick()
          if rebuild and menu:IsShown() then W.OpenMenu(anchor, rebuild(), width, rebuild) end
        end
        return
      end
      if item.action then
        ns.Print(ns.L.NOT_IN_COMBAT) -- only reachable when the overlay could not be shown
        return
      end
      CloseMenu()
      if item.onClick then item.onClick() end
    end)
    button:Show()
  end
  for i = #items + 1, #menu.buttons do menu.buttons[i]:Hide() end
  -- 6 + 6 inside the menu, 20 for the check, 4 right of the label, a little air
  width = math.max(width, math.min(MENU_MAX_WIDTH, math.ceil(widest) + 42))
  menu:SetSize(width, #items * MENU_ROW + 12)
  -- as large as what it opens from (Guildy's window may have a size of its own, UI.SetScale)
  local own, base = anchor.GetEffectiveScale and anchor:GetEffectiveScale(), UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
  if menu.SetScale and type(own) == "number" and type(base) == "number" and own > 0 and base > 0 then menu:SetScale(own / base) end
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  catcher:Show()
  menu:Show()
end

-- Button with a small arrow on the right that marks it as opening something (a menu, a flyout)
local MENU_ARROW = "Interface\\Buttons\\Arrow-Down-Up"
function W.DropButton(parent, text, onClick, width, maxWidth)
  local arrow = W.TextureExists(MENU_ARROW)
  -- small font like every other toolbar control
  local button = W.Button(parent, text, onClick, width, { small = true, pad = arrow and 34 or nil, maxWidth = maxWidth })
  if arrow then
    local icon = button:CreateTexture(nil, "OVERLAY")
    icon:SetSize(12, 12)
    icon:SetPoint("RIGHT", -8, -2)
    icon:SetTexture(MENU_ARROW)
    local label = button:GetFontString()
    if label then
      label:ClearAllPoints()
      label:SetPoint("CENTER", -6, 0)
    end
  end
  return button
end

-- Button that opens a menu built on click
function W.MenuButton(parent, text, buildItems, width, maxWidth)
  local button
  button = W.DropButton(parent, text, function()
    if menu and menu:IsShown() then CloseMenu() return end
    W.OpenMenu(button, buildItems(), math.max(width or 120, 180), buildItems)
  end, width, maxWidth)
  return button
end

-- Bottom tabs ------------------------------------------------------------------------------------------

function W.Tab(frame, index, text, onClick)
  local name = frame:GetName() .. "Tab" .. index
  local ok, tab = pcall(ns.CreateFrame, "Button", name, frame, "PanelTabButtonTemplate")
  if not ok then tab = ns.CreateFrame("Button", name, frame, "UIPanelButtonTemplate") end
  tab:SetID(index)
  tab:SetText(text)
  tab:SetScript("OnClick", onClick)
  if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, tab, 0) else tab:SetSize(110, 24) end
  if tab.SetHeight then pcall(tab.SetHeight, tab, 24) end -- our tab chip height (Shell.lua's strip)
  return ns.Skin.Apply("Tab", tab)
end


-- Guildy additions ------------------------------------------------------------------------------------

-- Horizontal bar row: label (left), bar, count (right). row:SetData(label, value, max, r, g, b)
function W.BarRow(parent, labelWidth)
  local row = ns.CreateFrame("Button", nil, parent)
  row:SetHeight(16)
  row.Label = W.Text(row, "GameFontHighlightSmall")
  row.Label:SetPoint("LEFT", 0, 0)
  row.Label:SetWidth(labelWidth or 90)
  row.Label:SetWordWrap(false)
  row.Count = W.Text(row, "GameFontNormalSmall")
  row.Count:SetPoint("RIGHT", 0, 0)
  row.Count:SetWidth(28)
  row.Count:SetJustifyH("RIGHT")
  row.Track = row:CreateTexture(nil, "BACKGROUND")
  row.Track:SetPoint("LEFT", row.Label, "RIGHT", 6, 0)
  row.Track:SetPoint("RIGHT", row.Count, "LEFT", -6, 0)
  row.Track:SetHeight(10)
  do -- Olympus: the track follows our dark mode (our recessed groove, dark in both modes)
    local tc = (W.OlyDark() and W.OLY.dark or W.OLY.light).track
    row.Track:SetColorTexture(tc[1], tc[2], tc[3], 1)
  end
  row.Fill = row:CreateTexture(nil, "ARTWORK")
  row.Fill:SetPoint("LEFT", row.Track, "LEFT", 0, 0)
  row.Fill:SetHeight(10)
  OlyHover(row)
  function row:SetData(label, value, max, r, g, b)
    self.Label:SetText(label)
    self.Label:SetTextColor(r or 1, g or 1, b or 1)
    self.Count:SetText(value)
    local width = math.max(1, (self.Track:GetWidth() or 100))
    self.Fill:SetWidth(math.max(1, width * ((max and max > 0) and value / max or 0)))
    local bf = (W.OlyDark() and W.OLY.dark or W.OLY.light).barfill
    self.Fill:SetColorTexture(r or bf[1], g or bf[2], b or bf[3], 0.85)
    self.fraction = (max and max > 0) and value / max or 0
  end
  row:SetScript("OnSizeChanged", function(self)
    local width = math.max(1, (self.Track:GetWidth() or 100))
    self.Fill:SetWidth(math.max(1, width * (self.fraction or 0)))
  end)
  return row
end

-- Row of toggle buttons; only one is active. options = { {value, text} }; onSelect(value)
-- Each button follows the one before it, so a button that widens for a longer text (group:SetLabel)
-- pushes the rest along; the group's width follows.
function W.Segmented(parent, options, onSelect)
  local group = ns.CreateFrame("Frame", nil, parent)
  group.buttons = {}
  local function Measure()
    local x = 0
    for _, button in ipairs(group.buttons) do x = x + button:GetWidth() + 2 end
    group:SetSize(math.max(1, x), 22)
  end
  for i, option in ipairs(options) do
    local button = W.Button(group, option.text, function()
      group:SetValue(option.value)
      onSelect(option.value)
    end, 70, { small = true })
    if i == 1 then
      button:SetPoint("LEFT", 0, 0)
    else
      button:SetPoint("LEFT", group.buttons[i - 1], "RIGHT", 2, 0)
    end
    button.value = option.value
    group.buttons[i] = button
  end
  Measure()
  function group:SetLabel(value, text)
    for _, button in ipairs(self.buttons) do
      if button.value == value then button:SetText(text) end
    end
    Measure()
  end
  function group:SetValue(value)
    for _, button in ipairs(self.buttons) do
      local on = button.value == value
      button:SetEnabled(not on)
      local label = button:GetFontString()
      -- Olympus: on = our heading colour, off = our muted colour (follows our dark mode)
      local oc = on and W.PARCHMENT or (W.OlyDark() and W.OLY.dark or W.OLY.light).muted
      if label then label:SetTextColor(oc[1], oc[2], oc[3]) end
    end
  end
  return group
end

-- Horizontal slider without a Blizzard template, in the game's own slider art: the framed groove, the
-- gold knob, and a gold fill from the left end up to the knob.
-- onChange(value) while it is dragged, onDone(value) when the mouse lets go; slider:Set(value) moves it
-- without calling either. Values are multiples of step.
function W.Slider(parent, width, low, high, step, onChange, onDone)
  local slider = ns.CreateFrame("Slider", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  slider:SetSize(width, 17)
  slider:SetOrientation("HORIZONTAL")
  slider:SetMinMaxValues(low, high)
  slider:SetValueStep(step)
  if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
  slider:EnableMouse(true)
  if slider.SetBackdrop then
    -- Olympus: the game's groove art goes; a flat ink groove with a hairline edge
    slider:SetBackdrop(BACKDROP)
  end
  slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  local thumb = slider.GetThumbTexture and slider:GetThumbTexture()
  if thumb then
    if thumb.SetSize then thumb:SetSize(14, 16) end
    -- Olympus: the gold knob a flat grey one
    if thumb.SetColorTexture then thumb:SetColorTexture(0.620, 0.650, 0.690, 1) end
  end
  if thumb and thumb.GetObjectType then
    local fill = slider:CreateTexture(nil, "BORDER")
    fill:SetPoint("LEFT", slider, "LEFT", 5, 0)
    fill:SetPoint("RIGHT", thumb, "CENTER", 0, 0)
    fill:SetHeight(5)
    fill:SetColorTexture(W.GOLD[1], W.GOLD[2], W.GOLD[3], 0.75)
  end
  local function Snap(value)
    if type(value) ~= "number" then return nil end
    return math.max(low, math.min(high, math.floor(value / step + 0.5) * step))
  end
  function slider:Set(value)
    self.setting = true
    self.value = Snap(value)
    self:SetValue(self.value or low)
    self.setting = nil
  end
  slider:SetScript("OnValueChanged", function(self, value)
    if self.setting then return end
    value = Snap(value)
    if not value or value == self.value then return end
    self.value = value
    if onChange then onChange(value) end
  end)
  slider:SetScript("OnMouseUp", function(self)
    if onDone and self.value then onDone(self.value) end
  end)
  return slider
end

-- Grip in the bottom-right corner that resizes frame (SetResizable is set by the caller)
function W.ResizeGrip(frame, onDone)
  local grip = ns.Pad.MouseOnly(ns.CreateFrame("Button", nil, frame)) -- (sizes by dragging only)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -4, 4)
  grip:SetFrameLevel(frame:GetFrameLevel() + 20)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  -- sizing by hand instead of StartSizing: the client's sizing jumps (a centered anchor grows to both
  -- sides, clamping to the screen shoves the window) and overshoots up to the maximum size. Here the
  -- window keeps its top left corner and the bottom right corner follows the cursor exactly.
  local function Bounds()
    local minW, minH, maxW, maxH = 0, 0, math.huge, math.huge
    if frame.GetResizeBounds then
      minW, minH, maxW, maxH = frame:GetResizeBounds()
    else
      if frame.GetMinResize then minW, minH = frame:GetMinResize() end
      if frame.GetMaxResize then maxW, maxH = frame:GetMaxResize() end
    end
    if not maxW or maxW <= 0 then maxW = math.huge end
    if not maxH or maxH <= 0 then maxH = math.huge end
    -- never larger than the screen (the side tabs need some room on the right). The screen, not the
    -- parent: Guildy's window is a child of Blizzard's much smaller guild window (UI/Main.lua)
    -- in the frame's own units: it may be drawn larger or smaller than the screen's (UI.SetScale)
    local screenW, screenH = UIParent:GetWidth(), UIParent:GetHeight()
    local own, base = frame:GetEffectiveScale(), UIParent:GetEffectiveScale()
    local unit = (type(own) == "number" and type(base) == "number" and own > 0 and base > 0) and own / base or 1
    if screenW and screenW > 0 then maxW = math.min(maxW or math.huge, (screenW - 80) / unit) end
    if screenH and screenH > 0 then maxH = math.min(maxH or math.huge, (screenH - 20) / unit) end
    return minW or 0, minH or 0, math.max(minW or 0, maxW), math.max(minH or 0, maxH)
  end
  local function Stop()
    grip:SetScript("OnUpdate", nil)
    if grip.sizing then
      grip.sizing = nil
      if onDone then onDone(frame:GetWidth(), frame:GetHeight()) end
    end
  end
  grip:SetScript("OnMouseDown", function(_, button)
    if button ~= "LeftButton" then return end
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (left and top) then return end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    local scale = frame:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    grip.sizing = { x = cx / scale, y = cy / scale, w = frame:GetWidth(), h = frame:GetHeight() }
    grip:SetScript("OnUpdate", function()
      local start = grip.sizing
      if not start then return end
      if not IsMouseButtonDown("LeftButton") then return Stop() end
      local x, y = GetCursorPosition()
      local minW, minH, maxW, maxH = Bounds()
      local w = math.min(maxW, math.max(minW, start.w + x / scale - start.x))
      local h = math.min(maxH, math.max(minH, start.h + start.y - y / scale))
      if math.abs(w - frame:GetWidth()) >= 0.5 or math.abs(h - frame:GetHeight()) >= 0.5 then frame:SetSize(w, h) end
    end)
  end)
  grip:SetScript("OnMouseUp", Stop)
  grip:SetScript("OnHide", Stop)
  return grip
end

-- Small profession icon with tooltip; icon:SetSkill(skillLine, text)
function W.ProfIcon(parent, size)
  local holder = ns.CreateFrame("Frame", nil, parent)
  holder:SetSize(size, size)
  holder.Icon = holder:CreateTexture(nil, "ARTWORK")
  holder.Icon:SetAllPoints()
  holder.Icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  return holder
end

-- "r, g, b" of a class file for text
function W.ClassHex(classFile)
  local r, g, b = W.ClassColor(classFile)
  return string.format("ff%02x%02x%02x", r * 255, g * 255, b * 255)
end

-- Class-colored name, as other addons format it (Core/API.lua)
function W.ClassName(name, classFile)
  return "|c" .. W.ClassHex(classFile) .. (ns.DisplayName(name) or "?") .. "|r"
end
-- Multiline input (guild info editor)
function W.InputArea(parent)
  local scroll = ns.CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
  -- Olympus Guild: the same central styling as every other scroll frame of ours (W.StyleScroll)
  W.StyleScroll(scroll, 8)
  local box = ns.CreateFrame("EditBox", nil, scroll)
  box:SetMultiLine(true)
  box:SetAutoFocus(false)
  box:SetFontObject("ChatFontNormal")
  box:SetMaxLetters(0)
  box:SetWidth(400)
  box:SetScript("OnEscapePressed", box.ClearFocus)
  scroll:SetScrollChild(box)
  -- clicks on the empty area below the text should still focus the box
  scroll:EnableMouse(true)
  scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
  scroll.EditBox = box
  return scroll
end

-- Skill bar on the whole 0-300 scale (the professions tab and the character page): thin ticks at the
-- trainer caps (75, 150, 225), the current cap shaded, the fill full-strength when the member is at
-- the cap of their rank. bar:SetBarWidth(w) resizes it.
W.SKILL_SCALE = 300
function W.SkillBar(parent, width)
  local bar = ns.CreateFrame("Frame", nil, parent)
  bar:SetSize(width, 6)
  bar.Track = bar:CreateTexture(nil, "BACKGROUND")
  bar.Track:SetAllPoints()
  bar.Track:SetColorTexture(0, 0, 0, 0.75)
  bar.Cap = bar:CreateTexture(nil, "BORDER")
  bar.Cap:SetPoint("TOPLEFT")
  bar.Cap:SetPoint("BOTTOMLEFT")
  bar.Cap:SetColorTexture(1, 1, 1, 0.07)
  bar.Fill = bar:CreateTexture(nil, "ARTWORK")
  bar.Fill:SetPoint("TOPLEFT")
  bar.Fill:SetPoint("BOTTOMLEFT")
  bar.Ticks = {}
  for i = 1, 3 do
    local tick = bar:CreateTexture(nil, "OVERLAY")
    tick:SetSize(1, 10)
    tick:SetColorTexture(1, 1, 1, 0.14)
    bar.Ticks[i] = tick
  end
  function bar:SetBarWidth(w)
    self.width = math.max(1, w)
    self:SetWidth(self.width)
    for i, tick in ipairs(self.Ticks) do
      tick:ClearAllPoints()
      tick:SetPoint("LEFT", self.width * i / 4, 0)
    end
    if self.rank then self:SetSkill(self.rank, self.max) end
  end
  function bar:SetSkill(rank, max)
    self.rank, self.max = rank, max
    local w = self.width
    local scale = math.max(W.SKILL_SCALE, max or 0)
    self.Cap:SetShown(max ~= nil)
    if max then self.Cap:SetWidth(math.max(1, w * math.min(max, scale) / scale)) end
    self.Fill:SetWidth(math.max(1, w * math.min(rank, scale) / scale))
    local bf = (W.OlyDark() and W.OLY.dark or W.OLY.light).barfill
    if max and rank >= max then
      self.Fill:SetColorTexture(bf[1], bf[2], bf[3], 1)
    else
      self.Fill:SetColorTexture(bf[1], bf[2], bf[3], 0.75)
    end
  end
  bar:SetBarWidth(width)
  return bar
end
