-- Bank tab: what Guildy users read of the guild bank at a banker (Game/Bank.lua, Core/Bank.lua), the
-- same for everyone in the guild. Its boxes stand on a board (UI/Board.lua): the gold with the
-- sums of the chosen days, the tabs, what the player may still take today, the gold over time, the
-- ledger (every movement of gold and items, newest first), and more from UI/BankWidgets.lua. Which
-- boxes show, where, how large and with which columns is the player's choice, made right on the tab
-- ("Customize").
local _, ns = ...
local W = ns.Widgets
local UI = ns.UI
local B = ns.Bank

local function BankTint(text, slot)
  if type(text) == "table" and text.SetTextColor then
    local c = W.OLY.dark[slot]
    if c then text:SetTextColor(c[1], c[2], c[3]) end
  end
end

local MAX_DAYS = 90
local ROW = 20
local TAB_ROW = 27
local MAX_MARKS = 4
local GREEN, RED, GREY, ORANGE = "|cff40e040", "|cffff5a4a", "|cff999999", "|cffd67a32"
local COIN = {
  gold = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:0|t",
  silver = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:0|t",
  copper = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:0|t",
}
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

-- What the player chose for the tab ----------------------------------------------------------------------
-- Two pages, each a board of its own: "ledger" (what happened: the gold, the ledger, the members) and
-- "contents" (what lies in the tabs). settings.bank.page: the page last shown, nil: the ledger.
-- settings.bank.layout / .layoutContents: the boxes on each page's board, nil: the first preset of the page
UI.BANK_PRESETS = {
  ledger = { { k = "total", x = 0, y = 0, w = 3, h = 4 }, { k = "tabs", x = 0, y = 4, w = 3, h = 4 },
    { k = "access", x = 0, y = 8, w = 3, h = 4 }, { k = "chart", x = 3, y = 0, w = 9, h = 4 },
    { k = "ledger", x = 3, y = 4, w = 9, h = 8 } },
  members = { { k = "balance", x = 0, y = 0, w = 8, h = 12 }, { k = "detail", x = 8, y = 0, w = 4, h = 7 },
    { k = "largest", x = 8, y = 7, w = 4, h = 5 } },
  overview = { { k = "tiles", x = 0, y = 0, w = 12, h = 2 }, { k = "chart", x = 0, y = 2, w = 8, h = 5 },
    { k = "givers", x = 8, y = 2, w = 4, h = 5 }, { k = "ledger", x = 0, y = 7, w = 8, h = 5 },
    { k = "tabs", x = 8, y = 7, w = 4, h = 5 } },
  contents = { { k = "tiles", x = 0, y = 0, w = 8, h = 2, o = { paid = false, taken = false, repairs = false } },
    { k = "contents", x = 0, y = 2, w = 8, h = 10 }, { k = "where", x = 8, y = 0, w = 4, h = 12 } },
}
UI.BANK_PRESET_ORDER = { "ledger", "members", "overview", "contents" }
UI.BANK_PAGES = { ledger = { layout = "layout", default = "ledger" }, contents = { layout = "layoutContents", default = "contents" } }
UI.BANK_DAYS = { 7, 30, 90 }                           -- settings.bank.days, nil: 30
UI.BANK_SHARES = { 0.1, 0.25, 0.5 }                    -- settings.bank.share, nil: 0.25

function UI.BankSetting(key)
  local bank = ns.Settings().bank
  if type(bank) ~= "table" then return nil end
  return bank[key]
end

-- value nil: back to what Guildy ships (settings only hold what differs)
function UI.SetBankSetting(key, value)
  local settings = ns.Settings()
  if type(settings.bank) ~= "table" then settings.bank = {} end
  settings.bank[key] = value
  if next(settings.bank) == nil then settings.bank = nil end
end

-- The price addon in use for the auction house value (Game/Prices.lua), nil: off or not installed
function UI.BankPrices()
  local chosen = UI.bankShot and UI.bankShot.prices or UI.BankSetting("prices")
  return ns.Prices.Active(chosen)
end

-- The page the tab shows: "ledger" or "contents"
function UI.BankPage()
  local page = UI.bankShot and UI.bankShot.page or UI.BankSetting("page")
  return UI.BANK_PAGES[page] and page or "ledger"
end

-- The days the tab looks back: the chart, the sums and the lists per member
function UI.BankDays()
  local days = UI.bankShot and UI.bankShot.days or UI.BankSetting("days")
  return (type(days) == "number" and days >= 1 and days <= MAX_DAYS) and days or 30
end

local function Number(n)
  local big = rawget(_G, "BreakUpLargeNumbers")
  return big and big(n) or tostring(n)
end

-- "1,284 g" with the game's coins; silver only below 100 gold, copper only below a silver
local function Money(copper, sign)
  copper = math.floor(math.abs(copper or 0))
  local gold, silver = math.floor(copper / 10000), math.floor(copper / 100) % 100
  local text
  if gold > 0 then
    text = Number(gold) .. COIN.gold
    if gold < 100 and silver > 0 then text = text .. " " .. silver .. COIN.silver end
  elseif silver > 0 then
    text = silver .. COIN.silver
  else
    text = (copper % 100) .. COIN.copper
  end
  return (sign or "") .. text
end
UI.BankMoney = Money

local function Ago(ts)
  return ns.Roster.LastOnlineText({ online = false, daysOffline = math.max(0, ns.Now() - ts) / 86400 })
end

local function Who(name)
  if not name then return GREY .. ns.L.BANK_GUILD .. "|r" end
  local m = ns.Roster.Find(name)
  return m and W.ClassName(m.name, m.classFile) or ns.Anon.Name(name)
end

local function Verb(kind)
  local key = "BANK_K_" .. kind:upper()
  local text = ns.L[key]
  return text ~= key and text or kind
end

-- the item as the game shows it (coloured link) once it knows it, else the name read with the entry
local function ItemText(e)
  local info = rawget(_G, "GetItemInfo") or (C_Item and C_Item.GetItemInfo)
  local _, link = ns.Try(info, e.i or e.id)
  if type(link) == "string" then return link end
  return e.nm and ("[" .. e.nm .. "]") or (e.i or "?")
end

local function ItemIcon(id)
  local getIcon = (C_Item and C_Item.GetItemIconByID) or rawget(_G, "GetItemIcon")
  return (id and ns.Try(getIcon, id)) or QUESTION
end

local function TabName(bank, index)
  local tab = index and bank and bank.tabs[index]
  return (tab and tab.name) or (index and ns.L.BANK_TAB_N:format(index)) or ""
end

-- shared with the other boxes (UI/BankWidgets.lua)
UI.Bank = { Money = Money, Who = Who, Ago = Ago, Verb = Verb, ItemText = ItemText, ItemIcon = ItemIcon }

-- One scale at a time. The log buckets are rolling 24-hour periods, not calendar dates.
local function ChartAmount(c)
  local unit, suffix = 1, "c"
  if math.abs(c) >= 10000 or c == 0 then unit, suffix = 10000, "g"
  elseif math.abs(c) >= 100 then unit, suffix = 100, "s" end
  return (("%.4f"):format(c / unit):gsub("0+$", ""):gsub("%.$", "")) .. suffix
end

-- Two equal intervals, rounded up to whole copper. Only the balance can use a zoomed axis.
local function ChartRange(bottom, top)
  local half = math.max(1, (top - bottom) / 2)
  local unit = 1
  while unit * 10 <= half do unit = unit * 10 end
  local step = math.ceil(half / unit) * unit
  local low = math.max(0, math.floor((bottom + top) / 2) - step)
  return low, low + 2 * step
end

local function Chart(parent)
  local L = ns.L
  local box = W.Box(parent)
  local title = W.Text(box, "GameFontNormal")
  title:SetPoint("TOPLEFT", 9, -9)
  local hint = W.Text(box, "GameFontHighlightSmall")
  hint:SetPoint("LEFT", title, "RIGHT", 9, 0)
  local switch = W.Button(box, "Show balance", function()
    box.daily = box.daily == false
    box:Draw(box.bank)
  end, 88, { small = true, pad = 12 })
  switch:SetPoint("TOPRIGHT", -6, -5)
  local plot = ns.CreateFrame("Frame", nil, box)
  plot:SetPoint("TOPLEFT", 62, -38)
  plot:SetPoint("BOTTOMRIGHT", -24, 24)
  box.Plot = plot
  box.Empty = W.Text(box, "GameFontDisable", L.BANK_CHART_EMPTY)
  box.Empty:SetPoint("CENTER", box, "CENTER", 0, -10)
  box.Empty:SetPoint("LEFT", box, "LEFT", 8, -10)
  box.Empty:SetJustifyH("CENTER")
  box.Grid, box.Scale, box.Axis, box.Bars, box.Lines, box.Marks = {}, {}, {}, {}, {}, {}
  for i = 1, 3 do
    local line = plot:CreateTexture(nil, "BACKGROUND")
    line:SetColorTexture(1, 1, 1, 0.06)
    line:SetHeight(1)
    box.Grid[i] = line
    local label = W.Text(box, "GameFontDisableSmall")
    label:SetJustifyH("RIGHT")
    box.Scale[i] = label
  end
  -- four labels along the days: the start, two between, today
  for i, part in ipairs({ 1, 2 / 3, 1 / 3, 0 }) do
    local label = W.Text(box, part == 0 and "GameFontHighlightSmall" or "GameFontDisableSmall", part == 0 and L.BANK_TODAY or "")
    label:SetJustifyH("CENTER")
    label.part = part
    box.Axis[i] = label
  end
  for day = 0, MAX_DAYS - 1 do
    local plus, minus = plot:CreateTexture(nil, "BORDER"), plot:CreateTexture(nil, "ARTWORK")
    local hit = ns.CreateFrame("Frame", nil, plot)
    hit:EnableMouse(true)
    local glow = hit:CreateTexture(nil, "BACKGROUND")
    glow:SetAllPoints()
    glow:SetColorTexture(0.6, 0.7, 0.8, 0.16)
    glow:Hide()
    hit:SetScript("OnEnter", function(self)
      glow:Show()
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(self.period)
      if self.income then
        GameTooltip:AddDoubleLine("Money in", ChartAmount(self.income), 1, 1, 1, 0.35, 0.9, 0.58)
        GameTooltip:AddDoubleLine("Money out", ChartAmount(self.spent), 1, 1, 1, 1, 0.5, 0.45)
        GameTooltip:AddDoubleLine("Net change", ChartAmount(self.income - self.spent))
      elseif self.balance then
        GameTooltip:AddDoubleLine("Last known balance", ChartAmount(self.balance))
      else
        GameTooltip:AddLine("No balance recorded")
      end
      GameTooltip:Show()
    end)
    local function Leave(self)
      glow:Hide()
      if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end
    hit:SetScript("OnLeave", Leave)
    hit:SetScript("OnHide", Leave)
    box.Bars[day] = { plus = plus, minus = minus, hit = hit }
  end

  local used = 0
  local function Line(x, y, w, h)
    used = used + 1
    local line = box.Lines[used]
    if not line then
      line = plot:CreateTexture(nil, "OVERLAY")
      box.Lines[used] = line
    end
    local ink = W.OLY.dark.heading
    line:SetColorTexture(ink[1], ink[2], ink[3], 1)
    line:ClearAllPoints()
    line:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", x, y)
    line:SetSize(math.max(1, w), math.max(1, h))
    line:Show()
  end

  -- Small targets replace overlapping names. Keep the ledger shortcut and member details.
  local function Mark(index)
    local mark = box.Marks[index]
    if mark then return mark end
    mark = ns.CreateFrame("Button", nil, plot)
    mark:SetSize(12, 12)
    mark.Dot = mark:CreateTexture(nil, "OVERLAY")
    mark.Dot:SetPoint("CENTER")
    mark.Dot:SetSize(7, 7)
    mark:SetScript("OnEnter", function(self)
      local step = self.step
      if not step then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(step.k == "buyTab" and L.BANK_MARK_TAB:format(Who(step.w)) or Who(step.w))
      GameTooltip:AddDoubleLine(Verb(step.k), ChartAmount(math.abs(step.c - step.b)), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddDoubleLine(L.BANK_COL_AFTER, ChartAmount(step.c), 0.6, 0.6, 0.6, 0.840, 0.850, 0.870)
      GameTooltip:AddLine(Ago(step.ts), 0.6, 0.6, 0.6)
      if step.w then GameTooltip:AddLine(L.BANK_MARK_CLICK, 0.6, 0.6, 0.6) end
      GameTooltip:Show()
    end)
    mark:SetScript("OnLeave", function() GameTooltip:Hide() end)
    mark:SetScript("OnClick", function(self)
      if box.OnPick and self.step then box.OnPick(self.step) end
    end)
    box.Marks[index] = mark
    return mark
  end

  local chart, now, days
  function box:Draw(bank, resizing)
    local range = UI.BankDays()
    if not resizing or self.bank ~= bank or days ~= range then
      self.bank, now, days = bank, ns.Now(), range
      chart = bank and B.Chart(bank, now, days)
    end
    local width, height = plot:GetWidth(), plot:GetHeight()
    local available = (self.opts or {}).bars ~= false
    local daily = available and self.daily ~= false
    local compact = self:GetWidth() < 340
    local ink = W.OLY.dark.muted
    local dark = W.OLY.dark.heading[1] > 0.5
    local incoming = dark and "|cff53dda0" or "|cff087247"
    local outgoing = dark and "|cffff8275" or "|cffb6322c"
    -- On narrow boards combine complete days rather than draw overlapping subpixel bars.
    local group = math.min(days, math.ceil(days * 6 / math.max(1, width)))
    while group < days and days % group ~= 0 do group = group + 1 end
    local bucket = width / days
    switch:SetShown(available)
    switch:SetText(daily and "Show balance" or "Show daily")
    title:SetText(daily and (compact and "Daily" or "Daily movements") or "Balance")
    if daily then
      local key = incoming .. "In|r  " .. outgoing .. "Out|r"
      if self:GetWidth() >= 440 then key = incoming .. "Money in|r    " .. outgoing .. "Money out|r" end
      hint:SetText(group > 1 and (group .. (compact and "d  " or " days per pair    ") .. key) or key)
      if group > 1 then title:SetText(compact and "Totals" or "Movement totals") end
    else
      hint:SetText(chart and ((compact and "" or "Latest: ") .. ChartAmount(bank.money)) or "")
    end
    local space = self:GetWidth() - (available and switch:GetWidth() or 0) - 30
    if title:GetStringWidth() + hint:GetStringWidth() > space and daily then
      title:SetText(group > 1 and "Totals" or "Daily")
      if title:GetStringWidth() + hint:GetStringWidth() > space then title:SetText("") end
    end
    hint:SetShown(title:GetStringWidth() + hint:GetStringWidth() <= space)
    BankTint(title, "heading")
    BankTint(hint, "heading")
    BankTint(self.Empty, "muted")
    used = 0
    for _, line in ipairs(self.Lines) do line:Hide() end
    for _, mark in ipairs(self.Marks) do mark:Hide() end
    for _, bar in pairs(self.Bars) do
      bar.plus:Hide()
      bar.minus:Hide()
      bar.hit:Hide()
    end
    for _, set in ipairs({ self.Grid, self.Scale, self.Axis }) do
      for _, item in ipairs(set) do item:Hide() end
    end
    self.Empty:Hide()
    if width < 40 or height < 14 then return end
    if not chart then
      self.Empty:SetText(L.BANK_CHART_EMPTY)
      self.Empty:Show()
      return
    end

    local low, high
    if daily then
      local most = 0
      for day = 0, days - 1, group do
        local hit = self.Bars[day].hit
        hit.income, hit.spent = 0, 0
        for d = day, math.min(days, day + group) - 1 do
          local sums = chart.days[d]
          if sums then
            hit.income = hit.income + sums.plus
            hit.spent = hit.spent + sums.minus
          end
        end
        most = math.max(most, hit.income, hit.spent)
      end
      if most == 0 then
        self.Empty:SetText("No recorded movements in the last " .. days .. " days")
        self.Empty:Show()
        return
      end
      low, high = ChartRange(0, most)
    else
      group = 1
      local pad = math.max(1, math.ceil((chart.high - chart.low) * 0.1))
      if chart.high == chart.low then pad = math.max(pad, math.ceil(chart.high * 0.02)) end
      low, high = ChartRange(math.max(0, chart.low - pad), chart.high + pad)
    end
    local function X(ts) return math.max(0, math.min(width, width - (now - ts) / 86400 * bucket)) end
    local function Y(c) return math.max(0, math.min(height, (c - low) / (high - low) * height)) end
    for i, label in ipairs(self.Scale) do
      local value = low + (high - low) * (i - 1) / 2
      local y, grid = Y(value), self.Grid[i]
      grid:ClearAllPoints()
      grid:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", 0, y)
      grid:SetWidth(width)
      grid:SetColorTexture(ink[1], ink[2], ink[3], 0.32)
      grid:Show()
      label:ClearAllPoints()
      label:SetPoint("RIGHT", plot, "BOTTOMLEFT", -5, y)
      label:SetText(value == 0 and "0" or ChartAmount(value))
      BankTint(label, "heading")
      label:SetShown(i ~= 2 or height >= 36)
    end
    for i, label in ipairs(self.Axis) do
      local day = math.floor(days * label.part + 0.5)
      label:ClearAllPoints()
      label:SetText(day == 0 and "Now" or day .. "d ago")
      label:SetPoint("TOP", plot, "BOTTOMLEFT", width - bucket * day, -6)
      BankTint(label, "muted")
      label:SetShown(i == 1 or i == 4 or (width >= 190 and days >= 3 and group == 1))
    end

    local function RGB(colour)
      return tonumber(colour:sub(5, 6), 16) / 255, tonumber(colour:sub(7, 8), 16) / 255,
        tonumber(colour:sub(9, 10), 16) / 255, 1
    end
    local function Bar(tex, x, w, amount, colour)
      if amount <= 0 then return end
      tex:SetColorTexture(RGB(colour))
      tex:ClearAllPoints()
      tex:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", x, 0)
      tex:SetSize(w, math.max(1, Y(amount)))
      tex:Show()
    end
    local steps, index, closing = chart.steps, 1, chart.start
    for day = math.floor((days - 1) / group) * group, 0, -group do
      local bar = self.Bars[day]
      local hit = bar.hit
      local oldest = math.min(day + group, days)
      local x, w = width - oldest * bucket, (oldest - day) * bucket
      hit.period = day == 0 and (oldest == 1 and "Last 24 hours" or "Last " .. oldest .. " days")
        or oldest .. " to " .. day .. " days ago"
      hit:ClearAllPoints()
      hit:SetPoint("BOTTOMLEFT", plot, "BOTTOMLEFT", x, 0)
      hit:SetSize(w, height)
      hit:Show()
      if daily then
        local size = math.min(20, w * 0.4)
        Bar(bar.plus, x + w / 2 - size, size, hit.income, incoming)
        Bar(bar.minus, x + w / 2, size, hit.spent, outgoing)
      else
        while steps[index] and steps[index].ts <= now - day * 86400 do
          closing = steps[index].c
          index = index + 1
        end
        hit.income = nil
        hit.balance = closing or ((bank.at or now) <= now - day * 86400 and bank.money or nil)
      end
    end
    if daily then return end

    -- Start at the first known reading. Collapse changes in a single pixel to their range.
    local x, value = 0, chart.start
    index = 1
    if not value and steps[1] then
      x, value, index = X(steps[1].ts), steps[1].c, 2
    elseif not value then
      x, value = X(bank.at or now), bank.money
    end
    while steps[index] do
      local nextX = X(steps[index].ts)
      Line(x, Y(value) - 1, nextX - x, 2)
      local minY, maxY = Y(value), Y(value)
      repeat
        value = steps[index].c
        minY, maxY = math.min(minY, Y(value)), math.max(maxY, Y(value))
        index = index + 1
      until not steps[index] or X(steps[index].ts) >= nextX + 1
      Line(nextX - 1, minY - 1, 2, maxY - minY + 2)
      x = nextX
    end
    Line(x, Y(value) - 1, width - x, 2)
    Line(width - 3, Y(bank.money) - 3, 6, 6)
    if (self.opts or {}).marks ~= false then
      for i, step in ipairs(B.Marks(steps, UI.BankSetting("share") or 0.25, MAX_MARKS)) do
        local mark = Mark(i)
        mark.step = step
        mark.Dot:SetColorTexture(0.95, 0.66, 0.18, 1)
        mark:ClearAllPoints()
        mark:SetPoint("CENTER", plot, "BOTTOMLEFT", X(step.ts), Y(step.c))
        mark:Show()
      end
    end
  end
  plot:SetScript("OnSizeChanged", function() box:Draw(box.bank, true) end)
  return box
end

local function Build(panel)
  local L = ns.L
  local view = { filter = {} }

  local page = W.Page(panel)
  panel = page.Body

  -- toolbar: the days everything looks back; right the way into edit mode and what the data is worth.
  -- What the ledger lists (kind, bank tab, one member only) is chosen in the ledger's own title row.
  -- the two pages first: what happened, what lies in the tabs
  view.Pages = W.Segmented(page.Bar, { { value = "ledger", text = L.BANK_PAGE_LEDGER }, { value = "contents", text = L.BANK_CONTENTS } },
    function(value) view:ShowPage(value) end)
  page:Left(view.Pages, 2)
  local periodLabel = W.Text(page.Bar, "GameFontNormalSmall", L.BANK_PERIOD)
  page:Left(periodLabel, 20)
  local periods = {}
  for i, days in ipairs(UI.BANK_DAYS) do periods[i] = { value = days, text = L.BANK_DAYS:format(days) } end
  view.Period = W.Segmented(page.Bar, periods, function(value)
    UI.SetBankSetting("days", value ~= 30 and value or nil)
    view:Refresh()
  end)
  page:Left(view.Period, 8)
  view.Kind = W.Segmented(page.Bar, {
    { value = "all", text = L.BANK_ALL }, { value = "gold", text = L.BANK_GOLD }, { value = "items", text = L.BANK_ITEMS },
  }, function(value)
    view.filter.kind = value ~= "all" and value or nil
    view:Refresh()
  end)
  view.Kind:SetValue("all")
  -- one button per bank tab, "All" first: built anew when the tabs change (their names are the guild's)
  view.TabBar = ns.CreateFrame("Frame", nil, page.Bar)
  view.TabBar:SetSize(1, 22)
  view.TabButtons = {}
  local function TabButton(position)
    local button = view.TabButtons[position]
    if not button then
      button = W.Button(view.TabBar, "", function(self)
        view.filter.tab = self.tab
        view:Refresh()
      end, 44, { small = true, maxWidth = 120 })
      view.TabButtons[position] = button
    end
    return button
  end
  view.Only = W.Button(page.Bar, "", function()
    view.filter.who, view.filter.whoName = nil, nil
    view:Refresh()
  end, 60, { small = true, maxWidth = 200 })
  W.Tooltip(view.Only, L.BANK_ONLY_TIP)
  view.Only:Hide()

  -- the board the boxes stand on, with its edit mode (UI/Board.lua)
  local board = UI.Board(panel, {
    -- (UI.bankShot: the pictures of /guildy shots bank bring their own layout and keep nothing, UI/Shots.lua)
    load = function()
      if UI.bankShot then return UI.bankShot.layout end
      return UI.BankSetting(UI.BANK_PAGES[UI.BankPage()].layout)
    end,
    save = function(layout)
      if UI.bankShot then
        UI.bankShot.layout = layout
      else
        UI.SetBankSetting(UI.BANK_PAGES[UI.BankPage()].layout, layout)
      end
    end,
    default = function() return UI.BANK_PRESETS[UI.BANK_PAGES[UI.BankPage()].default] end,
    onChange = function() view:Refresh() end,
    grow = function(delta) return UI.GrowWindow(delta) end,
  })
  view.board = board
  -- the presets of the page that shows (the list is read when the menu opens, so it is refilled on a switch)
  local presets = {}
  local PRESETS = {
    ledger = { { L.BANK_LEDGER }, { L.TAB_MEMBERS, UI.BANK_PRESETS.members }, { L.TAB_OVERVIEW, UI.BANK_PRESETS.overview } },
    contents = { { L.BANK_CONTENTS } },
  }
  local function FillPresets()
    for i = #presets, 1, -1 do presets[i] = nil end
    for i, preset in ipairs(PRESETS[UI.BankPage()]) do presets[i] = preset end
  end
  FillPresets()
  board:Controls(page, presets)
  -- Shows a page: its board with its own layout; the window grows or shrinks by the rows that differ
  function view:ShowPage(key)
    if not UI.BANK_PAGES[key] then key = "ledger" end
    local rows = board:Rows()
    if UI.bankShot then
      UI.bankShot.page = key
    else
      UI.SetBankSetting("page", key ~= "ledger" and key or nil)
    end
    FillPresets()
    board:RowsChanged(rows)
    self:Refresh()
  end
  -- The contents page from the other one: a bank tab (as the grid) or an item (picked, and where it lies)
  function view:ShowContents(tab, item, itemTab)
    local contents = self.More.contents
    contents.tab = tab
    if item then
      self.pickItem, self.pickTab = item, itemTab
    elseif tab and not UI.bankShot then
      UI.SetBankSetting("contents", "grid")
    end
    self:ShowPage("contents")
  end
  view.Status = W.Text(page.Bar, "GameFontDisableSmall")
  view.Status:SetJustifyH("RIGHT")
  view.Status:SetWordWrap(false)
  local holder = board.Content

  -- the gold and the sums of the chosen days
  local total = W.Box(holder)
  view.Total = total
  local totalTitle = W.Text(total, "GameFontNormal", L.BANK_TOTAL)
  totalTitle:SetPoint("TOPLEFT", 10, -8)
  view.Money = W.Text(total, "GameFontNormalHuge")
  view.Money:SetPoint("TOPLEFT", 12, -30)
  view.SumsLabel = W.Text(total, "GameFontDisableSmall")
  view.SumsLabel:SetPoint("TOPLEFT", 12, -58)
  view.Sums = {}
  local sumLabels = {}
  for i, key in ipairs({ "PAID", "TAKEN", "REPAIRS", "MOVED" }) do
    local label = W.Text(total, "GameFontHighlightSmall", L["BANK_SUM_" .. key])
    local value = W.Text(total, "GameFontHighlightSmall")
    value:SetPoint("RIGHT", total, "RIGHT", -12, 0)
    value:SetPoint("TOP", label, "TOP", 0, 0)
    value:SetJustifyH("RIGHT")
    view.Sums[key] = value
    sumLabels[i] = { label = label, value = value }
  end
  -- the rows close up to fit the box (its height follows the window); a row that still
  -- does not fit stays hidden instead of running into the box below
  local function placeSums()
    local height = total:GetHeight() or 0
    local first, last = 79, 17 + 8 -- top of the first row; a row's height plus the bottom margin
    local step = math.max(13, math.min(17, (height - first - last) / (#sumLabels - 1)))
    for i, row in ipairs(sumLabels) do
      local top = first + (i - 1) * step
      row.label:SetPoint("TOPLEFT", 12, -top)
      local fits = height <= 0 or top + 12 + 6 <= height
      row.label:SetShown(fits)
      row.value:SetShown(fits)
    end
  end
  total:HookScript("OnSizeChanged", placeSums)
  placeSums()

  -- the tabs and how full they are, and what the next one costs
  local tabs = W.Box(holder)
  view.TabsBox = tabs
  local tabsTitle = W.Text(tabs, "GameFontNormal", L.BANK_TABS)
  tabsTitle:SetPoint("TOPLEFT", 10, -8)
  local tabsHint = W.Text(tabs, "GameFontDisableSmall", L.BANK_TABS_HINT)
  tabsHint:SetPoint("LEFT", tabsTitle, "RIGHT", 8, 0)
  view.Tabs = W.ScrollList(tabs, TAB_ROW, function(row)
    row.Icon = row:CreateTexture(nil, "ARTWORK")
    row.Icon:SetSize(20, 20)
    row.Icon:SetPoint("LEFT", 4, 0)
    row.Name = W.Text(row, "GameFontHighlightSmall")
    row.Name:SetPoint("TOPLEFT", 32, -1)
    row.Name:SetPoint("RIGHT", -60, 0)
    row.Name:SetWordWrap(false)
    row.Count = W.Text(row, "GameFontNormalSmall")
    row.Count:SetPoint("TOPRIGHT", -4, -1)
    row.Count:SetJustifyH("RIGHT")
    row.Track = row:CreateTexture(nil, "BACKGROUND")
    row.Track:SetPoint("TOPLEFT", 32, -17)
    row.Track:SetPoint("RIGHT", -4, 0)
    row.Track:SetHeight(5)
    row.Track:SetColorTexture(0.13, 0.11, 0.08, 1)
    row.Fill = row:CreateTexture(nil, "ARTWORK")
    row.Fill:SetPoint("TOPLEFT", row.Track, "TOPLEFT", 0, 0)
    row.Fill:SetHeight(5)
    -- a click shows the tab's contents on the other page
    row.Click = ns.CreateFrame("Button", nil, row)
    row.Click:SetAllPoints()
    W.OlyHover(row.Click)
    row.Click:SetScript("OnClick", function() if row.index then view:ShowContents(row.index) end end)
    W.Tooltip(row.Click, L.BANK_CONTENTS, L.BANK_SHOW_TAB)
  end, function(row, item)
    row.index = item.index
    local tab = item.tab
    BankTint(row.Name, "heading")
    BankTint(row.Count, "heading")
    row.Icon:SetTexture(tab.icon or QUESTION)
    row.Name:SetText(tab.name or L.BANK_TAB_N:format(item.index))
    local used = B.Used(tab)
    row.Count:SetText(used and (used .. GREY .. " / " .. B.SLOTS .. "|r") or (GREY .. "?|r"))
    local share = (used or 0) / B.SLOTS
    row.Fill:SetShown(used ~= nil and used > 0)
    row.Fill:SetWidth(math.max(1, (row.Track:GetWidth() or 100) * share))
    if share >= 0.8 then row.Fill:SetColorTexture(0.84, 0.48, 0.2, 1) else row.Fill:SetColorTexture(0.8, 0.66, 0.33, 1) end
  end)
  view.Tabs:SetPoint("TOPLEFT", 6, -30)
  view.TabsEmpty = W.Text(tabs, "GameFontDisable", L.BANK_TABS_EMPTY)
  view.TabsEmpty:SetPoint("TOPLEFT", 12, -32)
  view.TabsEmpty:SetPoint("RIGHT", -12, 0)
  -- what the next tab costs: in the title row (a line of its own below cost the list a tab's height)
  view.Cost = W.Text(tabs, "GameFontDisableSmall")
  view.Cost:SetPoint("TOPRIGHT", -10, -10)
  view.Cost:SetJustifyH("RIGHT")

  -- what this character may still take today, as read at the banker
  local access = W.Box(holder)
  view.Access = access
  local accessTitle = W.Text(access, "GameFontNormal", L.BANK_ACCESS)
  accessTitle:SetPoint("TOPLEFT", 10, -8)
  view.AccessRank = W.Text(access, "GameFontDisableSmall")
  view.AccessRank:SetPoint("LEFT", accessTitle, "RIGHT", 8, 0)
  view.AccessEmpty = W.Text(access, "GameFontDisable", L.BANK_ACCESS_NONE)
  view.AccessEmpty:SetPoint("TOPLEFT", 12, -32)
  view.AccessEmpty:SetPoint("RIGHT", -12, 0)
  local goldLabel = W.Text(access, "GameFontHighlightSmall", L.BANK_ACCESS_GOLD)
  goldLabel:SetPoint("TOPLEFT", 12, -34)
  view.AccessGold = W.Text(access, "GameFontNormalSmall")
  view.AccessGold:SetPoint("TOPRIGHT", -12, -34)
  view.AccessGold:SetJustifyH("RIGHT")
  local takesLabel = W.Text(access, "GameFontDisableSmall", L.BANK_ACCESS_TAKES)
  takesLabel:SetPoint("TOPLEFT", 12, -58)
  view.AccessParts = { goldLabel, view.AccessGold, takesLabel }
  view.AccessRows = {}
  local function AccessRow(position)
    local row = view.AccessRows[position]
    if not row then
      row = { Name = W.Text(access, "GameFontHighlightSmall"), Value = W.Text(access, "GameFontNormalSmall") }
      row.Name:SetPoint("TOPLEFT", 12, -60 - position * 16)
      row.Name:SetPoint("RIGHT", -110, 0)
      row.Name:SetWordWrap(false)
      row.Value:SetPoint("TOPRIGHT", -12, -60 - position * 16)
      row.Value:SetJustifyH("RIGHT")
      view.AccessRows[position] = row
    end
    return row
  end

  -- the gold over time; a click on a mark picks its member
  view.Chart = Chart(holder)
  view.Chart.OnPick = function(step)
    if not step.w then return end
    view.filter.who, view.filter.whoName = ns.Names.Key(step.w), step.w
    view.pick, view.pickName = view.filter.who, step.w
    view:Refresh()
  end

  -- the ledger
  local book = W.Box(holder)
  view.Book = book
  local bookTitle = W.Text(book, "GameFontNormal", L.BANK_LEDGER)
  bookTitle:SetPoint("TOPLEFT", 10, -8)
  view.Count = W.Text(book, "GameFontDisableSmall")
  view.Count:SetPoint("TOPRIGHT", -10, -10)
  -- what the ledger lists (its days and filters) as a table to paste into a spreadsheet (Bank.Export)
  view.Export = W.Button(book, L.BANK_EXPORT, function() view:ExportLedger() end, 60, { small = true, maxWidth = 120 })
  view.Export:SetPoint("RIGHT", view.Count, "LEFT", -8, 0)
  W.Tooltip(view.Export, L.BANK_EXPORT, L.BANK_EXPORT_TIP)
  function view:ExportLedger()
    local bank = self.bank
    if not bank then return end
    local date = rawget(_G, "date") or os.date
    local opts = {
      heads = { L.BANK_COL_WHEN, L.BANK_COL_WHO, L.BANK_COL_ACTION, L.BANK_COL_ITEM, L.BANK_COL_COUNT,
        L.BANK_GOLD, L.BANK_COL_TAB },
      when = function(ts) return date("%Y-%m-%d %H:%M", ts) end,
      verb = Verb,
      tab = function(index) return TabName(bank, index) end,
      guild = L.BANK_GUILD,
      decimal = L.DECIMAL_MARK,
      -- the name as this client knows the item: entries read by others carry the name in their language
      item = function(e)
        local info = rawget(_G, "GetItemInfo") or (C_Item and C_Item.GetItemInfo)
        local name = ns.Try(info, e.i or e.id)
        return type(name) == "string" and name or nil
      end,
    }
    -- what the ledger lists, else the days typed in the copy window (from 0:00 on the first to the end
    -- of the last); its filters stay
    local function Export(since, before)
      local filter = {}
      for k, v in pairs(self.filter) do filter[k] = v end
      if since then filter.since, filter.before = since, before end
      local rows = B.Ledger(bank, filter)
      return B.Export(rows, opts), L.BANK_EXPORT_TITLE:format(#rows), rows
    end
    local text, title, rows = Export()
    local oldest = rows[#rows] and rows[#rows].e.ts or self.filter.since or ns.Now()
    local function Midnight(y, m, d)
      local clock = rawget(_G, "time") or os.time
      return clock({ year = y, month = m, day = d, hour = 0 })
    end
    UI.CopyLines(text, title, L.BANK_EXPORT_HINT, {
      from = date("%Y-%m-%d", oldest),
      to = date("%Y-%m-%d", ns.Now()),
      apply = function(fromText, toText)
        local y1, m1, d1 = B.ParseDay(fromText)
        local y2, m2, d2 = B.ParseDay(toText)
        if not (y1 and y2) then return nil end
        local since, before = Midnight(y1, m1, d1), Midnight(y2, m2, d2 + 1)
        if before <= since then since, before = Midnight(y2, m2, d2), Midnight(y1, m1, d1 + 1) end
        local newText, newTitle = Export(since, before)
        return newText, newTitle
      end,
    })
  end
  -- what it lists, in its title row: the kind, the bank tab (a button each, or a menu where the ledger
  -- is too narrow for them) and one member only
  for _, control in ipairs({ view.Kind, view.TabBar, view.Only }) do control:SetParent(book) end
  view.Kind:SetPoint("LEFT", bookTitle, "RIGHT", 14, 0)
  view.TabBar:SetPoint("LEFT", view.Kind, "RIGHT", 12, 0)
  view.TabMenu = W.MenuButton(book, L.BANK_TABS_ALL, function()
    local items = { { text = L.BANK_TABS_ALL, checked = view.filter.tab == nil, onClick = function()
      view.filter.tab = nil
      view:Refresh()
    end } }
    for index = 1, B.MAX_TABS do
      if view.bank and view.bank.tabs[index] then
        items[#items + 1] = { text = TabName(view.bank, index), checked = view.filter.tab == index, onClick = function()
          view.filter.tab = index
          view:Refresh()
        end }
      end
    end
    return items
  end, 110, 160)
  view.TabMenu:SetPoint("LEFT", view.Kind, "RIGHT", 12, 0)
  view.TabMenu:Hide()

  -- columns: "when", "tab" and "gold after" can be switched off in the box's options (edit mode), which
  -- lets the ledger stand in a narrower place. The widths follow the room the table has: in a narrower
  -- box the columns squeeze toward their floors (every value keeps its one line, the item column keeps
  -- what it needs), so no anchor crosses another and nothing wraps into the next column.
  local WHEN_W, WHO_W, ACTION_W = 74, 146, 114
  local TAB_W, AFTER_W = 126, 100
  local WHAT_MIN = 96
  local WHEN_MIN, WHO_MIN, ACTION_MIN = 70, 90, 90
  local TAB_MIN, AFTER_MIN = 60, 90
  local function Cols(width)
    local o = book.opts or {}
    local c = {}
    local when, after, tab = o.when ~= false, o.after ~= false, o.tab ~= false
    local whenW, whoW, actionW, afterW, tabW = WHEN_W, WHO_W, ACTION_W, AFTER_W, TAB_W
    -- how much the full layout is over the room (no width yet: none - the next fill arranges again
    -- with the real width; the floors are what the box is never squeezed below)
    local full = 8 + (when and WHEN_W + 6 or 0) + WHO_W + 6 + ACTION_W + 6 + WHAT_MIN
      + (after and AFTER_W + 6 or 0) + (tab and TAB_W + 6 or 0)
    local floors = 8 + (when and WHEN_MIN + 6 or 0) + WHO_MIN + 6 + ACTION_MIN + 6 + WHAT_MIN
      + (after and AFTER_MIN + 6 or 0) + (tab and TAB_MIN + 6 or 0)
    if width and width > 0 and width < full then
      local pool, spare = full - floors, full - width
      local share = pool > 0 and math.min(spare, pool) / pool or 0
      local function Fit(fullW, minW)
        return math.max(minW, math.floor(fullW - (fullW - minW) * share + 0.5))
      end
      whenW, whoW, actionW = Fit(WHEN_W, WHEN_MIN), Fit(WHO_W, WHO_MIN), Fit(ACTION_W, ACTION_MIN)
      afterW, tabW = Fit(AFTER_W, AFTER_MIN), Fit(TAB_W, TAB_MIN)
    end
    local x, r = 4, -4
    if when then c.when, c.whenW, x = x, whenW, x + whenW + 6 end
    c.who, c.whoW = x, whoW
    c.action, c.actionW = x + whoW + 6, actionW
    c.what = x + whoW + 6 + actionW + 6
    if after then c.after, c.afterW, r = r, afterW, r - afterW - 6 end
    if tab then c.tab, c.tabW, r = r, tabW, r - tabW - 6 end
    c.right = r
    return c
  end
  -- places the cells of a row (or the headings) for the columns that show
  local function Arrange(owner, p)
    local c = Cols(owner.GetWidth and owner:GetWidth() or nil)
    local function Side(region, side, x, width)
      region:ClearAllPoints()
      region:SetPoint(side, owner, side, x, 0)
      region:SetWidth(width)
    end
    p.When:SetShown(c.when ~= nil)
    if c.when then Side(p.When, "LEFT", c.when, c.whenW) end
    Side(p.Who, "LEFT", c.who, c.whoW)
    Side(p.Action, "LEFT", c.action, c.actionW)
    p.Tab:SetShown(c.tab ~= nil)
    if c.tab then Side(p.Tab, "RIGHT", c.tab, c.tabW) end
    p.After:SetShown(c.after ~= nil)
    if c.after then Side(p.After, "RIGHT", c.after, c.afterW) end
    return c
  end
  local head = ns.CreateFrame("Frame", nil, book)
  head:SetPoint("TOPLEFT", 8, -28)
  head:SetPoint("RIGHT", -28, 0)
  head:SetHeight(16)
  view.Head = {}
  for key, label in pairs({ When = L.BANK_COL_WHEN, Who = L.BANK_COL_WHO, Action = L.BANK_COL_ACTION,
    What = L.BANK_COL_WHAT, Tab = L.BANK_COL_TAB, After = L.BANK_COL_AFTER }) do
    view.Head[key] = W.Text(head, "GameFontDisableSmall", label)
    view.Head[key]:SetWordWrap(false)
  end
  view.Head.After:SetJustifyH("RIGHT")
  function view:ArrangeHead()
    local c = Arrange(head, self.Head)
    self.Head.What:ClearAllPoints()
    self.Head.What:SetPoint("LEFT", head, "LEFT", c.what, 0)
    self.Head.What:SetPoint("RIGHT", head, "RIGHT", c.right, 0)
  end

  view.List = W.ScrollList(book, ROW, function(row)
    row.When = W.Text(row, "GameFontDisableSmall")
    row.When:SetWordWrap(false)
    row.Who = W.Text(row, "GameFontHighlightSmall")
    row.Who:SetWordWrap(false)
    row.Action = W.Text(row, "GameFontHighlightSmall")
    row.Action:SetWordWrap(false)
    row.Icon = row:CreateTexture(nil, "ARTWORK")
    row.Icon:SetSize(ROW - 4, ROW - 4)
    row.What = W.Text(row, "GameFontHighlightSmall")
    row.What:SetWordWrap(false)
    row.Tab = W.Text(row, "GameFontDisableSmall")
    row.Tab:SetWordWrap(false)
    row.After = W.Text(row, "GameFontNormalSmall")
    row.After:SetWordWrap(false)
    row.After:SetJustifyH("RIGHT")
    -- a gap spans the row from the name column on
    row.Gap = W.Text(row, "GameFontHighlightSmall")
    row.Gap:SetWordWrap(false)
    -- a click on the name lists only that member (and shows them in the box of one member's movements)
    row.Pick = ns.CreateFrame("Button", nil, row)
    W.OlyHover(row.Pick)
    row.Pick:SetScript("OnClick", function()
      local e = row.entry
      if not (e and e.w) then return end
      view.filter.who, view.filter.whoName = ns.Names.Key(e.w), e.w
      view.pick, view.pickName = view.filter.who, e.w
      view:Refresh()
    end)
    -- the item's tooltip over its icon and name
    row.Hover = ns.CreateFrame("Frame", nil, row)
    row.Hover:EnableMouse(true)
    row.Hover:SetScript("OnEnter", function(self)
      local e = row.entry
      if not (e and e.i) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if pcall(GameTooltip.SetHyperlink, GameTooltip, e.i) then
        GameTooltip:AddLine(L.BANK_SHOW_ITEM, 0.6, 0.6, 0.6)
        GameTooltip:Show()
      end
    end)
    row.Hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- a click shows the item on the contents page, and where it lies
    row.Hover:SetScript("OnMouseUp", function()
      local e = row.entry
      if e and (e.id or e.i) then view:ShowContents(nil, B.ItemKey(e), e.k == "move" and e.b or e.a) end
    end)
  end, function(row, item)
    local e, bank = item.e, view.bank
    BankTint(row.When, "muted")
    BankTint(row.Who, "heading")
    BankTint(row.Action, "heading")
    BankTint(row.What, "heading")
    BankTint(row.Tab, "muted")
    BankTint(row.After, "heading")
    BankTint(row.Gap, "heading")
    local c = Arrange(row, row)
    row.entry = e
    row.When:SetText(Ago(e.ts))
    local gap = e.k == "gap"
    row.Gap:SetShown(gap)
    if gap then
      for _, key in ipairs({ "Who", "Action", "Icon", "What", "Tab", "After", "Pick", "Hover" }) do row[key]:Hide() end
      row.Gap:ClearAllPoints()
      row.Gap:SetPoint("LEFT", row, "LEFT", c.who, 0)
      row.Gap:SetPoint("RIGHT", row, "RIGHT", -4, 0)
      row.Gap:SetText(ORANGE .. L.BANK_GAP:format(B.LOG_LIMIT) .. "|r")
      return
    end
    local money = item.log == B.MONEY
    row.Who:Show()
    row.Who:SetText(Who(e.w))
    row.Pick:ClearAllPoints()
    row.Pick:SetPoint("TOPLEFT", c.who, 0)
    row.Pick:SetPoint("BOTTOMLEFT", c.who, 0)
    row.Pick:SetWidth(c.whoW or 146)
    row.Pick:SetShown(e.w ~= nil)
    local sign = GREY .. ">|r "
    if (money and B.PLUS[e.k]) or (not money and e.k == "deposit") then
      sign = GREEN .. "+|r "
    elseif (money and B.MINUS[e.k]) or (not money and e.k == "withdraw") then
      sign = RED .. "-|r "
    end
    row.Action:Show()
    row.Action:SetText(sign .. Verb(e.k))
    row.Icon:ClearAllPoints()
    row.Icon:SetPoint("LEFT", row, "LEFT", c.what, 0)
    row.Icon:SetShown(not money)
    row.Hover:ClearAllPoints()
    row.Hover:SetPoint("TOPLEFT", c.what, 0)
    row.Hover:SetPoint("BOTTOMRIGHT", c.right, 0)
    row.Hover:SetShown(not money)
    row.What:Show()
    row.What:ClearAllPoints()
    row.What:SetPoint("LEFT", row, "LEFT", c.what + (money and 0 or ROW + 2), 0)
    row.What:SetPoint("RIGHT", row, "RIGHT", c.right, 0)
    if money then
      row.What:SetText(Money(e.c))
      row.Tab:SetText("|cffc9a34a" .. L.BANK_GOLD .. "|r")
      row.After:SetText(item.after and Money(item.after) or "")
    else
      row.Icon:SetTexture(ItemIcon(e.id))
      row.What:SetText(ItemText(e) .. "  |cffffd100x " .. (e.n or 1) .. "|r")
      local name = TabName(bank, e.a)
      if e.k == "move" and e.b and e.b ~= e.a then name = name .. " > " .. TabName(bank, e.b) end
      row.Tab:SetText(name)
      row.After:SetText("")
    end
  end)
  view.List:SetPoint("TOPLEFT", 8, -46)
  view.List:SetPoint("BOTTOMRIGHT", -28, 8)
  view.Empty = W.Text(book, "GameFontDisable")
  view.Empty:SetPoint("TOPLEFT", 24, -70)
  view.Empty:SetPoint("RIGHT", -24, 0)
  view.Empty:SetJustifyH("CENTER")

  -- every box of the board: what it is, the size a new one gets and the smallest it works at (in cells),
  -- what can be switched off in it, and which of that is a part with a handle of its own (a tile, the
  -- heading of a column) while customizing
  local function On(o, key) return o[key] ~= false and 1 or 0 end
  view.More = UI.BankWidgets(holder, view)
  for key, box in pairs(UI.BankContents(holder, view)) do view.More[key] = box end
  board:Add("total", total, { name = L.BANK_TOTAL, about = L.BANK_ABOUT_TOTAL, size = { 3, 4 }, min = { 3, 4 } })
  board:Add("tabs", tabs, { name = L.BANK_TABS, about = L.BANK_ABOUT_TABS, size = { 3, 4 }, min = { 3, 3 } })
  board:Add("access", access, { name = L.BANK_ACCESS, about = L.BANK_ABOUT_ACCESS, size = { 3, 4 }, min = { 3, 3 } })
  board:Add("chart", view.Chart, { name = L.BANK_CHART, about = L.BANK_ABOUT_CHART, size = { 8, 4 }, min = { 4, 3 },
    options = { { "marks", L.OPTIONS_BANK_MARKS_HEAD }, { "bars", L.BANK_OPT_BARS } } })
  board:Add("ledger", book, { name = L.BANK_LEDGER, about = L.BANK_ABOUT_LEDGER, size = { 9, 6 },
    min = function(o)
      -- the columns' floors (the widths the box never squeezes below) decide the smallest width
      local side = On(o, "tab") + On(o, "after")
      return { 6 + On(o, "when") + side, 3 }
    end,
    options = { { "when", L.BANK_COL_WHEN }, { "tab", L.BANK_COL_TAB }, { "after", L.BANK_COL_AFTER } },
    parts = function()
      return { { frame = view.Head.When, option = "when" }, { frame = view.Head.Tab, option = "tab" },
        { frame = view.Head.After, option = "after" } }
    end })
  -- the value tiles and column are there only while a price addon is in use: their options with them
  local tileOptions, contentOptions = {}, {}
  local function PriceOptions()
    local priced = UI.BankPrices() ~= nil
    for i = #tileOptions, 1, -1 do tileOptions[i] = nil end
    for _, option in ipairs({ { "gold", L.BANK_GOLD }, { "paid", L.BANK_SUM_PAID }, { "taken", L.BANK_SUM_TAKEN },
      { "repairs", L.BANK_SUM_REPAIRS }, { "slots", L.BANK_TABS_HINT } }) do tileOptions[#tileOptions + 1] = option end
    for i = #contentOptions, 1, -1 do contentOptions[i] = nil end
    contentOptions[1], contentOptions[2] = { "tabs", L.BANK_TABS }, { "flow", L.BANK_COL_FLOW }
    if priced then
      tileOptions[#tileOptions + 1] = { "worth", L.BANK_COL_VALUE }
      tileOptions[#tileOptions + 1] = { "total", L.BANK_TILE_TOTAL }
      contentOptions[3] = { "value", L.BANK_COL_VALUE }
    end
    return priced
  end
  view.PriceOptions = PriceOptions
  PriceOptions()
  board:Add("tiles", view.More.tiles, { name = L.BANK_TILES, about = L.BANK_ABOUT_TILES, size = { 12, 2 },
    min = function(o)
      local count = On(o, "gold") + On(o, "paid") + On(o, "taken") + On(o, "repairs") + On(o, "slots")
      if UI.BankPrices() then count = count + On(o, "worth") + On(o, "total") end
      return { math.max(3, math.ceil(count * 1.6)), 2 }
    end,
    options = tileOptions,
    parts = function()
      local parts = {}
      for _, option in ipairs(tileOptions) do
        parts[#parts + 1] = { frame = view.More.tiles.Tiles[option[1]], option = option[1] }
      end
      return parts
    end, bare = true })
  board:Add("balance", view.More.balance, { name = L.BANK_BALANCE, about = L.BANK_ABOUT_BALANCE, size = { 8, 6 },
    min = function(o) return { 5 + On(o, "rank") + On(o, "items") + On(o, "last"), 4 } end,
    options = { { "rank", L.COL_RANK }, { "items", L.BANK_ITEMS }, { "last", L.BANK_COL_LAST } },
    parts = function()
      local heads = view.More.balance.Heads
      return { { frame = heads.rankIndex, option = "rank" }, { frame = heads.itemsIn, option = "items" },
        { frame = heads.last, option = "last" } }
    end })
  board:Add("detail", view.More.detail, { name = L.BANK_DETAIL, about = L.BANK_ABOUT_DETAIL, size = { 4, 6 }, min = { 4, 4 } })
  board:Add("largest", view.More.largest, { name = L.BANK_LARGEST, about = L.BANK_ABOUT_LARGEST, size = { 4, 4 }, min = { 3, 3 } })
  board:Add("givers", view.More.givers, { name = L.BANK_GIVERS, about = L.BANK_ABOUT_GIVERS, size = { 4, 4 }, min = { 3, 3 } })
  board:Add("contents", view.More.contents, { name = L.BANK_CONTENTS, about = L.BANK_ABOUT_CONTENTS, size = { 8, 8 },
    min = function(o) return { 4 + On(o, "tabs") + On(o, "flow") + (UI.BankPrices() and On(o, "value") or 0), 4 } end,
    options = contentOptions,
    parts = function()
      local heads, parts = view.More.contents.Heads, {}
      for _, option in ipairs(contentOptions) do parts[#parts + 1] = { frame = heads[option[1]], option = option[1] } end
      return parts
    end })
  board:Add("where", view.More.where, { name = L.BANK_WHERE, about = L.BANK_ABOUT_WHERE, size = { 4, 8 }, min = { 3, 5 } })

  function view:OnHide()
    if board.editing then board:SetEditing(false) end
  end

  local function TintSegmented(group, value)
    if not group or not group.buttons then return end
    for _, button in ipairs(group.buttons) do
      local label = button.GetFontString and button:GetFontString()
      if label then BankTint(label, button.value == value and "heading" or "muted") end
    end
  end

  local function Retint()
    BankTint(totalTitle, "heading")
    BankTint(view.Money, "heading")
    BankTint(view.SumsLabel, "muted")
    for _, row in ipairs(sumLabels) do
      BankTint(row.label, "heading")
      BankTint(row.value, "heading")
    end
    BankTint(tabsTitle, "heading")
    BankTint(tabsHint, "muted")
    BankTint(view.TabsEmpty, "muted")
    BankTint(view.Cost, "muted")
    BankTint(accessTitle, "heading")
    BankTint(view.AccessRank, "muted")
    BankTint(view.AccessEmpty, "muted")
    BankTint(goldLabel, "heading")
    BankTint(view.AccessGold, "heading")
    BankTint(takesLabel, "muted")
    for _, row in ipairs(view.AccessRows) do
      BankTint(row.Name, "heading")
      BankTint(row.Value, "heading")
    end
    BankTint(bookTitle, "heading")
    BankTint(view.Count, "muted")
    BankTint(view.Empty, "muted")
    for _, head in pairs(view.Head or {}) do BankTint(head, "muted") end
    BankTint(view.Status, "muted")
    BankTint(periodLabel, "muted")
  end

  function view:Refresh()
    local guild = ns.GuildData()
    -- (looking at the tab stores nothing: no bank table before the first reading)
    local bank = guild and type(guild.bank) == "table" and B.Get(guild) or nil
    local shot = UI.bankShot
    if shot then bank = not shot.empty and shot.bank or nil end
    self.bank = bank
    local known = bank ~= nil and bank.at ~= nil
    local now, days = ns.Now(), UI.BankDays()
    local mine = ns.GameBank.Mine()
    if shot then mine = not shot.empty and shot.mine or nil end
    local editing = board.editing == true
    local ctx = { bank = bank, known = known, now = now, days = days, prices = UI.BankPrices() }
    if self.PriceOptions then self.PriceOptions() end

    -- toolbar
    self.Pages:SetValue(UI.BankPage())
    self.Period:SetValue(days)
    TintSegmented(self.Pages, UI.BankPage())
    TintSegmented(self.Period, days)
    TintSegmented(self.Kind, self.filter.kind or "all")
    self.Only:SetShown(self.filter.who ~= nil)
    if self.filter.who then self.Only:SetText(L.BANK_ONLY:format(ns.Anon.Name(self.filter.whoName))) end
    self.Status:ClearAllPoints()
    self.Status:SetPoint("RIGHT", self.Status:GetParent(), "RIGHT", -2, 0)
    self.Status:SetPoint("LEFT", self.Period, "RIGHT", 12, 0)
    self.Status:SetText(editing and L.BOARD_HINT
      or known and L.BANK_STATUS:format(Ago(bank.at), Who(bank.by)) or L.BANK_STATUS_NONE)

    -- the tabs: the list in their box and the buttons in the toolbar
    local tabItems = {}
    for index = 1, B.MAX_TABS do
      if known and bank.tabs[index] then
        tabItems[#tabItems + 1] = { index = index, tab = bank.tabs[index], mine = mine and mine.tabs and mine.tabs[index] }
      end
    end
    if self.filter.tab and not (known and bank.tabs[self.filter.tab]) then self.filter.tab = nil end
    local x = 0
    for position = 0, #tabItems do
      local button = TabButton(position + 1)
      local item = tabItems[position]
      button.tab = item and item.index or nil
      button:SetText(item and (item.tab.name or L.BANK_TAB_N:format(item.index)) or L.BANK_TABS_ALL)
      button:ClearAllPoints()
      button:SetPoint("LEFT", self.TabBar, "LEFT", x, 0)
      x = x + (button:GetWidth() or 44) + 2
      local on = self.filter.tab == button.tab
      button:SetEnabled(not on)
      local label = button:GetFontString()
      if label then BankTint(label, on and "heading" or "muted") end
      button:Show()
    end
    for position = #tabItems + 2, #self.TabButtons do self.TabButtons[position]:Hide() end
    self.TabBar:SetWidth(math.max(1, x))
    -- a button per tab where the ledger is wide enough for them beside its title, the kinds, the export and the count
    local asMenu = #tabItems > 0 and x > (book:GetWidth() or 0) - 540
    self.TabBar:SetShown(#tabItems > 0 and not asMenu)
    self.TabMenu:SetShown(asMenu)
    self.TabMenu:SetText(self.filter.tab and TabName(bank, self.filter.tab) or L.BANK_TABS_ALL)
    self.Only:ClearAllPoints()
    self.Only:SetPoint("LEFT", asMenu and self.TabMenu or (#tabItems > 0 and self.TabBar or self.Kind), "RIGHT", 10, 0)

    board:Apply()
    local placed = board.placed

    if placed.total then
      self.Money:SetText(known and bank.money and Money(bank.money) or (GREY .. "?|r"))
      self.SumsLabel:SetText(L.BANK_WEEK:format(days))
      local sums = known and B.Sums(bank, now, days) or { paid = 0, taken = 0, repairs = 0, itemsIn = 0, itemsOut = 0 }
      -- nothing read yet: no sums rather than zeros
      local none = GREY .. "?|r"
      self.Sums.PAID:SetText(known and (GREEN .. "+|r" .. Money(sums.paid)) or none)
      self.Sums.TAKEN:SetText(known and (RED .. "-|r" .. Money(sums.taken)) or none)
      self.Sums.REPAIRS:SetText(known and (RED .. "-|r" .. Money(sums.repairs)) or none)
      self.Sums.MOVED:SetText(known and (GREEN .. "+" .. sums.itemsIn .. "|r" .. GREY .. "  /  |r" .. RED .. "-" .. sums.itemsOut .. "|r") or none)
    end

    if placed.tabs then
      local costShown = known and (bank.cost or 0) > 0
      self.Tabs:ClearAllPoints()
      self.Tabs:SetPoint("TOPLEFT", 6, -30)
      self.Tabs:SetPoint("BOTTOMRIGHT", -26, 6)
      self.Tabs:SetItems(tabItems)
      self.TabsEmpty:SetShown(#tabItems == 0)
      self.TabsEmpty:SetText(known and L.BANK_TABS_NONE or L.BANK_TABS_EMPTY)
      self.Cost:SetShown(costShown)
      tabsHint:SetShown(not costShown)
      if costShown then self.Cost:SetText(L.BANK_TAB_COST:format(#tabItems + 1) .. " " .. Money(bank.cost)) end
    end

    -- what the player may still take: from the own visit, never shared
    if placed.access then
      local me = ns.Roster.Me()
      self.AccessRank:SetText(me and me.rank and L.BANK_ACCESS_RANK:format(me.rank) or "")
      self.AccessEmpty:SetShown(mine == nil)
      for _, part in ipairs(self.AccessParts) do part:SetShown(mine ~= nil) end
      local rows = 0
      if mine then
        local gold = mine.gold
        self.AccessGold:SetText(not gold and (GREY .. "?|r") or ns.Bank.Unlimited(gold) and L.BANK_UNLIMITED or Money(gold))
        self.AccessParts[3]:SetShown(#tabItems > 0)
        for _, item in ipairs(tabItems) do
          rows = rows + 1
          local row = AccessRow(rows)
          local own = item.mine
          row.Name:SetText(item.tab.name or L.BANK_TAB_N:format(item.index))
          local value = GREY .. "?|r"
          if own then
            if not own.view then
              value = GREY .. L.BANK_TAB_HIDDEN .. "|r"
            elseif (own.left or 0) < 0 then
              value = L.BANK_UNLIMITED
            elseif (own.limit or 0) == 0 then
              value = GREY .. (own.deposit and L.BANK_TAB_DEPOSIT or L.BANK_TAB_VIEW) .. "|r"
            else
              value = (own.left or 0) .. GREY .. " / " .. own.limit .. "|r"
            end
          end
          row.Value:SetText(value)
          row.Name:Show()
          row.Value:Show()
        end
      end
      for position = rows + 1, #self.AccessRows do
        self.AccessRows[position].Name:Hide()
        self.AccessRows[position].Value:Hide()
      end
    end

    if placed.chart then self.Chart:Draw(known and bank or nil) end

    if placed.ledger then
      -- the ledger looks back as far as everything else on the tab
      self.filter.since = now - days * 86400
      local ledger = known and B.Ledger(bank, self.filter) or {}
      self:ArrangeHead()
      self.List:SetItems(ledger)
      self.Count:SetText(L.BANK_ENTRIES:format(#ledger))
      self.Empty:SetShown(#ledger == 0)
      local filtered = self.filter.kind or self.filter.tab or self.filter.who
      if known and not filtered and #ledger == 0 then -- movements are known, only none in these days
        for _, log in pairs(bank.logs) do filtered = filtered or #log > 0 end
      end
      self.Empty:SetText(not known and L.BANK_EMPTY or filtered and L.BANK_NONE or L.BANK_NO_ENTRIES)
    end

    for key, box in pairs(self.More) do
      if placed[key] then box:Fill(ctx) end
    end
    Retint()
  end

  board:Apply()
  Retint()
  return view
end

UI.RegisterTab("bank", 7, "TAB_BANK", Build)
