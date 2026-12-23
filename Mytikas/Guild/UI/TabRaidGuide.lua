-- Paint the same panel-relative commands as the out-of-game preview. Keep
-- the clipped art separate from the toolbar, navigation and tactics cards.
local _, ns = ...
local UI, W, L = ns.UI, ns.Widgets, ns.L
local Guide, Game = ns.RaidGuide, ns.GameRaidGuide

local function RGB(hex)
  return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

local function Font(label, text, size, bold)
  -- Selawik lacks Cyrillic and Hangul. Use the same game font for measuring
  -- and painting those strings, including after a language change.
  local face = bold and W.OLY_BOLD or W.OLY_BODY
  if not face or text:find("[\208-\211\234-\237]") then
    label:SetFontObject(bold and "GameFontNormal" or "GameFontHighlight")
    face = label:GetFont()
  end
  if face then label:SetFont(face, size, "") end
end

local function Place(widget, panel, cmd)
  widget:ClearAllPoints()
  widget:SetPoint("TOPLEFT", panel, "TOPLEFT", cmd.x, -cmd.y)
  widget:SetSize(cmd.w, cmd.h)
end

-- A setter may finish without a result. In that case check the actual
-- binding, since a pooled texture can still contain the previous raid.
local function BindTexture(widget, path)
  local result = widget:SetTexture(path)
  if ns.IsSecret(result) then return false end
  if result ~= nil then return result == true end
  local bound = widget:GetTexture()
  if ns.IsSecret(bound) then return false end
  if type(bound) == "string" then
    return bound:lower():gsub("/", "\\") == path:lower()
  end
  if type(bound) == "number" and bound > 0 then
    local expected = ns.Try(rawget(_G, "GetFileIDFromPath"), path)
    return not ns.IsSecret(expected) and expected == bound
  end
  return false
end

local function Texture(widget, cmd, fallback)
  local path = Guide.AssetPath(cmd.asset, fallback)
  if not path or widget.path ~= path then
    if not path or not ns.Try(BindTexture, widget, path) then
      widget.path = nil
      widget:Hide()
      return false
    end
    widget.path = path
  end
  if cmd.uv then widget:SetTexCoord(unpack(cmd.uv)) else widget:SetTexCoord(0, 1, 0, 1) end
  -- WoW rotates counterclockwise in radians. Reset pooled textures as well.
  widget:SetRotation(-math.rad(cmd.rotation or 0))
  widget:SetVertexColor(RGB(cmd.color))
  return true
end

local function NewHead(parent)
  local head = ns.CreateFrame("Frame", nil, parent)
  head.portrait = head:CreateTexture(nil, "ARTWORK")
  head.portrait:SetAllPoints()
  head.initials = head:CreateFontString(nil, "OVERLAY")
  head.initials:SetAllPoints()
  head.model = ns.Try(ns.CreateFrame, "PlayerModel", nil, head)
  if head.model then
    head.model:SetAllPoints()
    head.model:EnableMouse(false)
  end
  return head
end

local function Paint(widget, panel, cmd, fallback)
  Place(widget, panel, cmd)
  if cmd.kind == "head" then
    Font(widget.initials, cmd.initials, cmd.size, cmd.bold)
    widget.initials:SetTextColor(RGB(cmd.color))
    if widget.npc ~= cmd.npc or widget.fallback ~= cmd.initials then
      widget.npc, widget.fallback = cmd.npc, cmd.initials
      Game.Head(widget, cmd.npc, cmd.initials)
    end
  elseif cmd.kind == "text" then
    Font(widget, cmd.text, cmd.size, cmd.bold)
    widget:SetText(cmd.text)
    widget:SetJustifyH(cmd.align or "LEFT")
    widget:SetTextColor(RGB(cmd.color))
  elseif cmd.kind == "rect" then
    widget:SetColorTexture(RGB(cmd.color))
  elseif not Texture(widget, cmd, fallback) then
    return false
  end
  widget:SetAlpha(cmd.alpha)
  widget:Show()
  return true
end

local function NewButton(parent, view)
  local button = ns.CreateFrame("Button", nil, parent)
  button:SetScript("OnClick", function(self)
    local cmd = self.command
    if cmd and cmd.action then view:Act(cmd.action) end
  end)
  button:SetScript("OnEnter", function(self)
    local cmd = self.command
    if not cmd or not view:Interactive() then return end
    if cmd.tooltip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(cmd.tooltip)
      GameTooltip:Show()
    end
    if cmd.id and (cmd.role or cmd.n) then view:Act({ hover = cmd }) end
  end)
  button:SetScript("OnLeave", function(self)
    if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
    local hover = view.state and view.state.hover
    if self.command and hover and self.command.id == hover.id then view:Act({ hover = false }) end
  end)
  return button
end

local function Build(panel)
  local view = { commands = {}, widgets = {}, buttons = {} }
  local canvas = ns.CreateFrame("Frame", nil, panel)
  ns.Try(canvas.SetClipsChildren, canvas, true)
  local probe = panel:CreateFontString(nil, "ARTWORK")
  probe:Hide()
  local function Measure(text, size, bold)
    Font(probe, text, size, bold)
    probe:SetText(text)
    return probe:GetStringWidth()
  end

  local status = ns.CreateFrame("Frame", nil, panel)
  status:SetAllPoints()
  status:SetFrameLevel(panel:GetFrameLevel() + 40)
  local message = status:CreateFontString(nil, "OVERLAY")
  view.message = message
  local function Message(text, backdrop)
    message:ClearAllPoints()
    if backdrop then
      message:SetPoint("TOP", panel, "TOPLEFT", backdrop.x + backdrop.w / 2, -backdrop.y - 6)
    else
      message:SetPoint("CENTER")
    end
    Font(message, text, 14, true)
    message:SetText(text)
    message:Show()
  end

  -- Reuse by drawing layer, canvas and primitive. A hover changes the
  -- emphasis without hiding its own hit target or reloading a boss model.
  local pools, layers = {}, {}
  local function Take(cmd, kind)
    local key = (cmd.canvas and "art" or "panel") .. cmd.layer
    local parent = layers[key]
    if not parent then
      -- Clipping composites the whole canvas at its own level. Use it as
      -- the base art layer so both the map and its markers clear the card.
      if cmd.canvas and cmd.layer == 1 then
        parent = canvas
      else
        parent = ns.CreateFrame("Frame", nil, cmd.canvas and canvas or panel)
        parent:SetAllPoints()
      end
      parent:SetFrameLevel(panel:GetFrameLevel() + 4 * cmd.layer + (cmd.canvas and 1 or 0))
      layers[key] = parent
    end
    key = key .. kind
    local pool = pools[key]
    if not pool then
      pool = { used = 0, kind = kind }
      pools[key] = pool
    end
    pool.used = pool.used + 1
    local widget = pool[pool.used]
    if not widget then
      if kind == "text" then
        widget = parent:CreateFontString(nil, "OVERLAY")
        widget:SetWordWrap(false)
      elseif kind == "head" then
        widget = NewHead(parent)
      elseif kind == "button" then
        widget = NewButton(parent, view)
      else
        widget = parent:CreateTexture(nil, kind == "fallback" and "BACKGROUND" or "ARTWORK")
      end
      pool[pool.used] = widget
    end
    return widget
  end

  local function Finish()
    for _, pool in pairs(pools) do
      for i = pool.used + 1, pool.previous or 0 do
        local widget = pool[i]
        if pool.kind == "head" then
          Game.ClearHead(widget)
          widget.npc, widget.fallback = nil, nil
        elseif pool.kind == "texture" or pool.kind == "fallback" then
          widget.path = nil
        elseif pool.kind == "button" then
          widget.command = nil
          if GameTooltip:GetOwner() == widget then GameTooltip:Hide() end
        end
        widget:Hide()
      end
      pool.previous, pool.used = pool.used, 0
    end
  end

  local function Clear()
    view.commands, view.buttons, view.widgets = {}, {}, {}
    view.state, view.opening = nil, nil
    message:Hide()
    Finish()
  end

  local function Render(state)
    local width, height = panel:GetWidth(), panel:GetHeight()
    local commands = Guide.Draw(state, width, height, L, Measure)
    local widgets, buttons, waypoints = {}, {}, {}
    local backdrop, missing
    message:Hide()
    view.state, view.commands = state, commands
    for i, cmd in ipairs(commands) do
      if cmd.asset == (state.boss or state.raid) then
        backdrop = cmd
        Place(canvas, panel, cmd)
      end
      local entry = cmd.waypoint or (cmd.action and cmd.action.waypoint)
      if entry and waypoints[entry] == nil then waypoints[entry] = Game.CanWaypoint(entry) end
      if not entry or waypoints[entry] then
        -- A successful SetTexture can precede decoding. Keep an uncompressed
        -- copy behind the overview so a blank RLE texture still leaves a map.
        local fallback
        if cmd.asset == state.raid and not state.boss then
          fallback = Paint(Take(cmd, "fallback"), panel, cmd, true)
        end
        widgets[i] = Take(cmd, cmd.kind)
        if not Paint(widgets[i], panel, cmd) and not fallback then missing = true end
        if cmd.action or cmd.id or cmd.tooltip then
          local button = Take(cmd, "button")
          buttons[i], button.command = button, cmd
          Place(button, panel, cmd)
          button:Show()
        end
      end
    end
    Finish()
    view.widgets, view.buttons = widgets, buttons
    if missing then Message(L.RG_NO_ART, backdrop) end
    return true
  end

  function view:Interactive()
    return self.state and not self.closed and panel:IsVisible() and not UI.raidShots and Game.Supported() and ns.HasGuildAccess()
  end

  function view:Act(action)
    if type(action) ~= "table" then return false end
    if not self:Interactive() then return false end
    if action.waypoint then
      if Game.Waypoint(action.waypoint) then return true end
      Message(L.RG_FAILED)
      return false
    end
    local state = Guide.Select(self.state, action)
    if action.raid or action.boss or action.map or action.role then
      local settings = ns.Settings()
      if not Game.Supported() or not ns.HasGuildAccess() then return false end
      settings.raidGuide = { raid = state.raid, boss = state.boss, role = state.role }
    end
    self.opening = nil
    return Render(state)
  end

  function view:Preview(state)
    if not state then Clear() return true end
    if not Game.Supported() or not ns.HasGuildAccess() then return false end
    self.opening = nil
    return Render(state)
  end

  function view:Refresh(event)
    if event ~= nil then return end
    if self.closed or not panel:IsVisible() then return end
    if not ns.HasGuildAccess() then Clear() return end
    if not Game.Supported() then
      Clear()
      Message(L.RG_UNSUPPORTED)
      return
    end
    -- Main calls OnShow and Refresh together when selecting a tab, but
    -- only OnShow when reopening the window with the same tab visible.
    local opening = self.opening
    self.opening = nil
    if opening and opening.width == panel:GetWidth() and opening.height == panel:GetHeight()
        and opening.locale == ns.Locale.current then return end
    Render(self.state or Guide.Resolve(ns.Settings().raidGuide, Game.CurrentRaid()))
  end

  function view:OnShow()
    if not panel:IsVisible() then return end
    if self.opening then return end
    self.closed, self.state = nil, nil
    self:Refresh()
    if self.state then
      self.opening = { width = panel:GetWidth(), height = panel:GetHeight(), locale = ns.Locale.current }
    end
  end

  function view:OnHide()
    local state = self.state
    Clear()
    self.state = state
    self.closed = true
  end

  function view:OnResize()
    self:Refresh()
  end

  return view
end

UI.RegisterTab("raidguide", 5.6, "TAB_RAIDGUIDE", Build)
