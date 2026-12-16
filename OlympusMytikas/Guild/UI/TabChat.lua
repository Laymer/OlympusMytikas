-- Chat tab (shown first): channel switch, the guild / officer chat with history and an input line,
-- and on the right the online list (level, class-colored name, profession icons, zone) with the
-- guild invite button.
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

local ZONE_WIDTH = 104
local ROW = 18
local date = rawget(_G, "date") or os.date

local function ChatColor(kind)
  local info = ChatTypeInfo and ChatTypeInfo[kind == "officer" and "OFFICER" or "GUILD"]
  if info then return info.r, info.g, info.b end
  if kind == "officer" then return 0.25, 0.75, 0.25 end
  return 0.25, 1, 0.25
end

-- Olympus Guild: the chat's own greys resolve from the CURRENT mode (OlympusMytikasDB.darkMode,
-- read live at every render - the W.OlyDark pattern, as for the watermark). The dark paper takes
-- our light SUB greys, the light paper our near-black ink family; the day labels take the heading
-- ink. Colours of their own stay: class colours, the Discord blue, the state oranges.
local function OlyMode()
  if W and W.OlyDark and W.OlyDark() and W.OLY and W.OLY.dark then return W.OLY.dark end
  if W and W.OLY and W.OLY.light then return W.OLY.light end
  return { heading = { 0.840, 0.850, 0.870 }, muted = { 0.620, 0.650, 0.690 },
    soft = { 0.580, 0.600, 0.640 } }
end

local function OlyHex(slot, fallback)
  local c = OlyMode()[slot] or fallback or { 0.620, 0.650, 0.690 }
  return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5),
    math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

-- Olympus Guild: a speaker's guild rank beside their name. Our dragon goes BEFORE the name for
-- the four tier ranks (Eru Iluvatar gold, Valar silver, Maiar bronze, Eonwe red) - the same
-- inline |T art our game-chat filter wears, through UI.OlyDragon's own pcall chain. The rank
-- itself goes AFTER the name as a small sub-grey label (" <Valar>"): an exact guildmate is
-- read from the roster the members list uses (full-name key, so two guildmates sharing a
-- first name never swap ranks - Board.RankOf matches on the first word alone and would hand
-- the earlier one's rank to the later one), and anyone that misses - a first-name-only
-- sender, a roster scan that has not landed yet - falls back to the bounty board's roster
-- scan (OM.Board.RankOf, TTL-cached there). Only names a roster knows get either; everyone
-- else - and every Discord handle (FormatLine) - shows nothing.
local function SpeakerRank(sender)
  local dragon = ""
  local om = rawget(_G, "OlympusMytikas")
  if sender and type(UI) == "table" and type(UI.OlyDragon) == "function" then
    local okDragon, art = pcall(UI.OlyDragon, { name = sender })
    if okDragon and type(art) == "string" then dragon = art end
  end
  -- A first-name-only sender (UnitName gives the first name only on this client; a
  -- hyphenated "First-Last" sender is the same person) misses that exact roster-key
  -- lookup, while the rank label below still resolves - RankDragons keeps a
  -- first-name index for exactly this and refuses when the guildmates sharing the
  -- first name do not agree on the tier, so the dragon stays honest either way.
  if dragon == "" and type(sender) == "string" and sender ~= "" and not sender:find("%s") then
    local rd = type(om) == "table" and om.RankDragons or nil
    if type(rd) == "table" and type(rd.TierFromFirstName) == "function" and type(rd.ChatArt) == "function" then
      local okTier, tier = pcall(rd.TierFromFirstName, sender)
      if okTier and tier then
        local okArt, art = pcall(rd.ChatArt, tier)
        if okArt and type(art) == "string" then dragon = art end
      end
    end
  end
  local rankName = nil
  local roster = ns.Roster
  if type(roster) == "table" and type(roster.Find) == "function" and type(sender) == "string" then
    local okMember, member = pcall(roster.Find, sender)
    if okMember and type(member) == "table" and type(member.rank) == "string" and member.rank ~= "" then
      rankName = member.rank
    end
  end
  if not rankName then
    local board = type(om) == "table" and om.Board or nil
    if type(board) == "table" and type(board.RankOf) == "function" then
      local okRank, found = pcall(board.RankOf, sender)
      if okRank and type(found) == "string" and found ~= "" then rankName = found end
    end
  end
  local label = ""
  if rankName then label = " " .. OlyHex("muted") .. "<" .. rankName .. ">|r" end
  return dragon, label
end

local function Stamp(ts)
  if not ts or ts <= 0 then return "" end
  -- the sub grey of the current mode (dark 9ea6b0 as before, the light paper's darker sub)
  return OlyHex("muted") .. date("%H:%M", ts) .. "|r "
end

local function FormatLine(line)
  if line.system then return Stamp(line.ts) .. OlyHex("muted") .. line.text .. "|r" end
  -- our dragon BEFORE the name (tier ranks) and the rank label AFTER it; a Discord
  -- name without a character is no guild member, so it never wears either, even when
  -- the handle happens to match a member's first name
  local dragon, rankLabel = "", ""
  if not line.plain then dragon, rankLabel = SpeakerRank(line.sender) end
  -- an author who left the guild and whose name nobody knows any more: grey, not clickable
  local link = line.unknown and (OlyHex("muted") .. "[" .. line.sender .. "]|r")
    -- a Discord name without a character (Discord integration): Blizzard's Discord blue, not clickable
    or line.plain and ("|cffe0e3ff[" .. line.sender .. "]|r")
    or ("|Hplayer:" .. (line.senderFull or line.sender) .. "|h[" .. W.ClassName(line.sender, line.classFile) .. "]|h")
  -- written in Discord: the Discord icon in front, as in Blizzard's chat
  local icon = line.discord and "|A:UI-ChatIcon-Discord:0:0|a " or ""
  return Stamp(line.ts) .. icon .. dragon .. link .. rankLabel .. ": " .. (line.text or "")
end

-- Weekday of ts from a comma separated list starting with Sunday
local function Weekday(list, ts)
  local index = tonumber(date("%w", ts))
  for name in (list or ""):gmatch("[^,]+") do
    if index == 0 then return name end
    index = index - 1
  end
  return nil
end

-- 0 for today, 1 for yesterday, 2 for older days
local function DayAge(ts)
  local day, now = date("%Y-%m-%d", ts), ns.Now()
  if day == date("%Y-%m-%d", now) then return 0 end
  if day == date("%Y-%m-%d", now - 86400) then return 1 end
  return 2
end

-- "Today", "Yesterday" or the weekday with the date
local function DayLabel(ts)
  local L, age = ns.L, DayAge(ts)
  if age == 0 then return L.CHAT_TODAY end
  if age == 1 then return L.CHAT_YESTERDAY end
  local weekday = Weekday(L.WEEKDAYS, ts)
  return (weekday and weekday .. ", " or "") .. date(ns.DateFormat(true), ts)
end

-- Short day name for the timeline: "Today", "Yest.", the weekday within a week, else the date
local function DayShort(ts)
  local L, age = ns.L, DayAge(ts)
  if age == 0 then return L.CHAT_TODAY_SHORT end
  if age == 1 then return L.CHAT_YESTERDAY_SHORT end
  if ns.Now() - ts < 6 * 86400 then return Weekday(L.WEEKDAYS_SHORT, ts) or date(ns.DateFormat(), ts) end
  return date(ns.DateFormat(), ts)
end

-- The chat column shared by the chat tab and the communities view: history with day lines, the
-- "new since your last login" mark and the timeline in chatBox. opts: status() and onTop() for the
-- timeline. pane:Render(lines, r, g, b) shows lines (oldest first) in the channel's color.
function UI.ChatPane(chatBox, opts)
  local L = ns.L
  local pane = {}
  local messages = ns.CreateFrame("ScrollingMessageFrame", nil, chatBox)
  local Timeline = ns.ChatTimeline
  messages:SetPoint("TOPLEFT", 8, -(Timeline.HEADER_HEIGHT + 6)) -- strip on top for the pinned day
  messages:SetPoint("BOTTOMRIGHT", -(Timeline.RAIL_WIDTH + 8), 6)
  local fontObject = rawget(_G, "ChatFontNormal")
  if fontObject then
    messages:SetFontObject(fontObject)
    local font, size, flags = fontObject:GetFont()
    if font then messages:SetFont(font, (size or 13) + 1, flags or "") end
  end
  messages:SetJustifyH("LEFT")
  messages:SetFading(false)
  messages:SetMaxLines(4000)
  if messages.SetIndentedWordWrap then pcall(messages.SetIndentedWordWrap, messages, true) end
  if messages.SetHyperlinksEnabled then messages:SetHyperlinksEnabled(true) end
  messages:EnableMouseWheel(true)
  messages:SetScript("OnMouseWheel", function(self, delta)
    if IsShiftKeyDown() then
      if delta > 0 then self:ScrollToTop() else self:ScrollToBottom() end
    elseif delta > 0 then
      self:ScrollUp(); self:ScrollUp()
    else
      self:ScrollDown(); self:ScrollDown()
    end
    pane.Timeline:Update()
  end)
  messages:SetScript("OnHyperlinkClick", function(_, link, text, button)
    -- guild members: left click opens the character page, right click Guildy's menu; shift-click
    -- and everyone else keep Blizzard's behaviour
    local name = type(link) == "string" and link:match("^player:([^:]+)")
    local member = name and ns.Roster.Find(name)
    if member and button == "RightButton" then
      UI.MemberMenu(member)
      return
    elseif member and not IsShiftKeyDown() then
      UI.ShowMember(member)
      return
    end
    -- an invite link: joining is protected and would fail from Guildy's click, so it goes into
    -- Blizzard's chat window as a link to click there (Game/Communities.lua)
    if type(link) == "string" and link:match("^clubTicket:") and ns.Communities then
      ns.Communities.Redeem(link)
      return
    end
    local setItemRef = rawget(_G, "SetItemRef")
    if setItemRef then pcall(setItemRef, link, text, button, DEFAULT_CHAT_FRAME) end
  end)
  messages:SetScript("OnHyperlinkEnter", function(self, link, text)
    local kind = link:match("^(%a+):")
    -- a guild member's name: the click opens their page with Blizzard's member panel (UI/Notes.lua)
    local member = kind == "player" and ns.Roster.Find(link:match("^player:([^:]+)") or "")
    if member and UI.Notes then
      local offset, count = self:GetScrollOffset(), self:GetNumMessages()
      UI.Notes.HoverLink(self, member, function(button)
        local click = self:GetScript("OnHyperlinkClick")
        if click then click(self, link, text or link, button) end
      end, function() return self:GetScrollOffset() == offset and self:GetNumMessages() == count end)
    end
    if kind == "item" or kind == "spell" or kind == "enchant" or kind == "quest" or kind == "achievement" then
      GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
      pcall(GameTooltip.SetHyperlink, GameTooltip, link)
      GameTooltip:Show()
    end
  end)
  messages:SetScript("OnHyperlinkLeave", function() GameTooltip:Hide() end)
  pane.Messages = messages
  -- Olympus Guild: our mountain contour art behind the whole chat box, the same paper-topo the
  -- window's pages carry (UI/Skin.lua): filling the box edge to edge - under the messages
  -- (their day dividers and new-since line included), the timeline's pinned strip and rail,
  -- and the lockdown note, in empty, short and scrolled states alike (one static texture on
  -- chatBox; nothing here follows the scroll). Drawn at BORDER sublevel 0 so it sits ABOVE
  -- the box's own card backdrop (a BACKGROUND -7 texture hides under that opaque fill) but
  -- still under every child frame, and it never takes a click.
  -- Strength (the textures are opaque, so this alpha is the whole effect): the dark paper's
  -- contours sit ~0.12 of luminance from its base, the light paper's ~0.27, so the light alpha
  -- is the lower one for a like presence. At 0.32/0.22 the peaks read clearly as a silhouette
  -- behind the words while the swing under the ink stays small (~0.04 of luminance in dark,
  -- ~0.06 in light) and no text contrast is measurably lost. The mode is re-read live at
  -- every render (pane:Render).
  local WATERMARK_ALPHA_DARK = 0.32
  local WATERMARK_ALPHA_LIGHT = 0.22
  local function WatermarkPath()
    return (W and W.OlyDark and W.OlyDark())
      and "Interface\\AddOns\\OlympusMytikas\\Media\\paper-topo-dark"
      or "Interface\\AddOns\\OlympusMytikas\\Media\\paper-topo"
  end
  local function WatermarkAlpha()
    return (W and W.OlyDark and W.OlyDark()) and WATERMARK_ALPHA_DARK or WATERMARK_ALPHA_LIGHT
  end
  local watermark = chatBox:CreateTexture(nil, "BORDER", nil, 0)
  watermark:SetDrawLayer("BORDER", 0)
  watermark:SetAllPoints(chatBox)
  watermark:SetAlpha(WatermarkAlpha())
  pcall(watermark.SetTexture, watermark, WatermarkPath())
  pcall(watermark.EnableMouse, watermark, false)
  pane.Watermark = watermark
  -- at the top the timeline fetches older messages (they arrive as CLUB_MESSAGE_HISTORY_RECEIVED)
  pane.Timeline = Timeline.Create(chatBox, messages, {
    label = DayLabel, short = DayShort, newLabel = L.CHAT_NEW_SINCE, newShort = L.CHAT_NEW_SHORT,
    latestText = function(count) return count == 1 and L.CHAT_NEWER_ONE or L.CHAT_NEWER_MANY:format(count) end,
    status = opts.status,
    statusText = { loading = L.CHAT_LOADING_OLDER, start = L.CHAT_HISTORY_START },
    onTop = opts.onTop,
  })

  function pane:Render(lines, r, g, b)
    -- the watermark follows the dark mode (texture and strength re-read live at every render)
    if self.Watermark then
      pcall(self.Watermark.SetTexture, self.Watermark, WatermarkPath())
      pcall(self.Watermark.SetAlpha, self.Watermark, WatermarkAlpha())
    end
    -- keep the reading position when scrolled up: the offset counts from the bottom, so older lines
    -- added on top do not move what is shown
    local frame = self.Messages
    local offset = self.rendered and frame.GetScrollOffset and frame:GetScrollOffset() or 0
    self.Timeline.frozen = true -- emptying and filling the frame is not the player scrolling
    frame:Clear()
    local lastDay, days, count, newIndex = nil, {}, 0, nil
    local seen, prevTs = ns.Chat.SeenMark(), nil
    for _, line in ipairs(lines) do
      local day = line.ts and line.ts > 0 and date("%Y-%m-%d", line.ts)
      if day and day ~= lastDay then
        -- the day label in the current mode's heading ink (dark 0.840-family, light near-black)
        frame:AddMessage(OlyHex("heading") .. "—— " .. DayLabel(line.ts) .. " ——|r", 1, 1, 1)
        count = count + 1
        days[#days + 1] = { index = count, ts = line.ts }
        lastDay = day
      end
      -- "new since your last login" between the last line before the mark and the first after it
      if seen and not newIndex and prevTs and prevTs <= seen and (line.ts or 0) > seen then
        frame:AddMessage("|cffff8c40—— " .. L.CHAT_NEW_SINCE .. " ——|r", 1, 1, 1)
        count = count + 1
        newIndex = count
      end
      prevTs = line.ts or prevTs
      if line.system then
        frame:AddMessage(FormatLine(line), 0.63, 0.63, 0.63)
      else
        frame:AddMessage(FormatLine(line), r, g, b)
      end
      count = count + 1
    end
    -- Fewer lines than before (the chat opened again with its newest lines after the player had
    -- scrolled up through more): the old offset would lie above the first line, and the frame showed
    -- that line alone at its bottom edge, the rest empty (seen in game 2026-11-10). Never further up
    -- than a full view of the oldest lines.
    local visible = frame.GetNumVisibleLines and frame:GetNumVisibleLines() or 1
    if type(visible) ~= "number" or visible < 1 then visible = 1 end
    offset = math.min(offset, math.max(0, count - visible))
    if offset > 0 and frame.SetScrollOffset then frame:SetScrollOffset(offset) else frame:ScrollToBottom() end
    self.rendered = true
    self.lastDark = W.OlyDark and W.OlyDark() -- the greys are baked in: remember the mode they used
    self.Timeline.frozen = nil
    self.Timeline:SetDays(days, count, newIndex)
  end

  -- a different channel: start again at the bottom
  function pane:Reset()
    self.rendered = nil
  end

  return pane
end

-- The input line under a chat pane: the channel's name in its color left in the field, a placeholder
-- while empty, shift-clicked links go in while it has focus. onSend(text) on Enter.
function UI.ChatInput(parent, onSend)
  local input = ns.CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  input:SetPoint("BOTTOMLEFT", 6, 1)
  input:SetPoint("BOTTOMRIGHT", 0, 1)
  input:SetHeight(22)
  input:SetAutoFocus(false)
  input:SetMaxLetters(255)
  ns.Skin.Apply("EditBox", input)
  ns.Pad.MeasureLeft(input) -- as wide as the pane: the controller finds it above and below its left end
  -- the channel the line goes to, left in the field, plus a placeholder while empty
  input.Channel = W.Text(input, "ChatFontNormal")
  input.Channel:SetPoint("LEFT", 2, 0)
  input.Placeholder = W.Text(input, "GameFontDisable")
  input.Placeholder:SetPoint("LEFT", input.Channel, "RIGHT", 6, 0)
  input.Placeholder:SetTextColor(0.620, 0.650, 0.690)
  function input:ShowChannel(label, r, g, b, placeholder)
    self.Channel:SetText(label .. ":")
    self.Channel:SetTextColor(r, g, b)
    self.Placeholder:SetText(placeholder or "")
    -- the placeholder in the current mode's sub grey (dark 0.62-family, light its darker sub)
    local sub = OlyMode().muted
    self.Placeholder:SetTextColor(sub[1], sub[2], sub[3])
    self:SetTextInsets(math.ceil(self.Channel:GetStringWidth() or 40) + 8, 4, 0, 0)
    self.Placeholder:SetShown((self:GetText() or "") == "")
  end
  input:SetScript("OnTextChanged", function(self) self.Placeholder:SetShown((self:GetText() or "") == "") end)
  input:SetScript("OnEnterPressed", function(self)
    onSend(self:GetText())
    self:SetText("")
    self:ClearFocus()
  end)
  input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  -- shift-clicked links go into our input while it has focus
  local function InsertLink(link)
    if input:IsVisible() and input:HasFocus() and type(link) == "string" then input:Insert(link) end
  end
  if rawget(_G, "ChatEdit_InsertLink") then hooksecurefunc("ChatEdit_InsertLink", InsertLink) end

  return input
end

local SORTS = { level = true, name = true, zone = true }

local function SortOnline(list, field)
  local Search = ns.Search
  if field == "name" then return Search.SortMembers(list, "name") end
  if field == "zone" then return Search.SortMembers(list, "zone") end
  return Search.SortMembers(list, "level", true)
end

local function Build(panel)
  local L = ns.L
  ns.OlyTint.Watch(panel)
  local view = { kind = "guild" }

  -- right: online list -------------------------------------------------------------------------
  local page = W.Page(panel)
  local bar = page.Bar
  panel = page.Body
  local right = ns.CreateFrame("Frame", nil, panel)
  right:SetPoint("TOPRIGHT", 0, 0)
  right:SetPoint("BOTTOMRIGHT", 0, 0)
  right:SetWidth(W.SIDE)

  view.Count = W.Text(bar, "GameFontNormalSmall")
  view.SortButton = W.MenuButton(bar, L.SORT_LABEL_LEVEL, function()
    local items = {}
    for _, field in ipairs({ "level", "name", "zone" }) do
      items[#items + 1] = { text = L["SORT_BY_" .. field:upper()], checked = ns.Settings().listSort == field,
        onClick = function()
          ns.Settings().listSort = field
          view:Refresh()
        end }
    end
    return items
  end, 110)

  local listBox = W.Box(right)
  listBox:SetAllPoints()
  view.List = W.ScrollList(listBox, ROW, function(row)
    row:EnableMouse(true)
    row.Level = W.Text(row, "GameFontDisableSmall")
    row.Level:SetPoint("LEFT", 2, 0)
    row.Level:SetWidth(18)
    row.Level:SetJustifyH("RIGHT")
    row.Zone = W.Text(row, "GameFontDisableSmall")
    row.Zone:SetPoint("RIGHT", -2, 0)
    row.Zone:SetWidth(ZONE_WIDTH)
    row.Zone:SetJustifyH("RIGHT")
    row.Zone:SetWordWrap(false)
    row.Profs = {}
    for i = 1, 2 do
      row.Profs[i] = W.ProfIcon(row, 13)
      row.Profs[i]:SetPoint("RIGHT", row.Zone, "LEFT", -4 - (2 - i) * 15, 0)
    end
    row.Name = W.Text(row, "GameFontHighlightSmall")
    row.Name:SetPoint("LEFT", 24, 0)
    row.Name:SetPoint("RIGHT", row.Zone, "LEFT", -36, 0)
    row.Name:SetWordWrap(false)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(0.620, 0.650, 0.690, 0.12)
    row:SetScript("OnEnter", function(self) if self.member then UI.MemberTooltip(self, self.member) end end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnMouseUp", function(self, button)
      if not self.member then return end
      if button == "RightButton" then UI.MemberMenu(self.member, self) else UI.MemberClick(self.member) end
    end)
  end, function(row, m)
    row.member = m
    row.Level:SetText(m.level)
    -- an alt shows its main dimmed after its name ("Forever Andy · Ran Fred"): who is behind the twink
    -- (CurseForge, 2026-12-14); cut off at the end when the row is short, the alt's name stays whole
    -- Olympus Guild: our rank dragon before the name (the same coil everywhere in our addon)
    local name = UI.OlyDragon(m) .. UI.WithRankMark(W.ClassName(m.name, m.classFile), m.rankIndex)
    local mainKey = ns.GameActivity.MainOf(m.key)
    local main = mainKey and ns.Roster.Find(mainKey)
    -- the main behind the twink, dimmed in the current mode's sub grey (was a fixed warm brown)
    if main then name = name .. OlyHex("muted") .. L.SEP .. (ns.DisplayName(main.name) or main.name) .. "|r" end
    row.Name:SetText(name)
    row.Zone:SetText(m.zone or "")
    -- the two primary professions as icons, when switched on (settings.chatProfs, the options; off by
    -- default); without them the name takes their room
    local icons = ns.Settings().chatProfs == true
    row.Name:SetPoint("RIGHT", row.Zone, "LEFT", icons and -36 or -6, 0)
    local profs = icons and ns.TradeSkill.ProfsOf(m)
    local shown = 0
    if profs then
      for _, skillLine in ipairs(ns.Professions.ORDER) do
        if profs[skillLine] and ns.Professions.PRIMARY[skillLine] and shown < 2 then
          shown = shown + 1
          row.Profs[shown].Icon:SetTexture(ns.Professions.ICONS[skillLine])
          row.Profs[shown]:Show()
        end
      end
    end
    for i = shown + 1, 2 do row.Profs[i]:Hide() end
  end)
  view.List:SetPoint("TOPLEFT", 4, -4)
  view.List:SetPoint("BOTTOMRIGHT", -16, 4)
  W.SlimScrollBar(view.List, 4) -- same slim gold track as the chat timeline

  view.InviteButton = W.Button(bar, L.INVITE_MEMBER, nil, 120, { small = true })
  UI.SecureAction(view.InviteButton, function() return UI.InviteAction() end, nil,
    function() ns.Print(ns.L.INVITE_UNAVAILABLE) end)
  -- toolbar, from the right: invite, sort, the online count (the sort keeps its place without invite right)
  page:Right(view.InviteButton)
  view.SortButton:SetPoint("RIGHT", bar, "RIGHT", -(120 + 6), 0)
  view.Count:SetPoint("RIGHT", view.SortButton, "LEFT", -10, 0)

  -- left: chat ---------------------------------------------------------------------------------
  local left = ns.CreateFrame("Frame", nil, panel)
  left:SetPoint("TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT", -8, 0)

  view.Channel = W.MenuButton(bar, L.CHANNEL_GUILD, function()
    local items = { { text = L.CHANNEL_GUILD, checked = view.kind == "guild", onClick = function() view:SetKind("guild") end } }
    if ns.Roster.Can().officerChat then
      items[#items + 1] = { text = L.CHANNEL_OFFICER, checked = view.kind == "officer", onClick = function() view:SetKind("officer") end }
    end
    return items
  end, 130)
  page:Left(view.Channel)

  -- the input line closes the chat column at the body's bottom edge
  local chatBox = W.Box(left)
  chatBox:SetPoint("TOPLEFT", 0, 0)
  chatBox:SetPoint("BOTTOMRIGHT", 0, 28)
  -- The chat shows the newest lines (view.limit of them, Game/Chat.lua). At the top: first the
  -- older lines the client already has, a block at a time; then the server is asked for more, and
  -- what arrives is shown with the next render (view.grow).
  view.limit = ns.Chat.WINDOW
  view.Pane = UI.ChatPane(chatBox, {
    status = function()
      if view.more then return nil end
      return ns.Chat.HistoryState(view.kind)
    end,
    onTop = function()
      if view.more then
        view.limit = view.limit + ns.Chat.MORE
        view:RenderChat()
      elseif ns.Chat.LoadOlder(view.kind) then
        view.grow = true
      end
    end,
  })
  -- Chat messaging lockdown (battlegrounds, instances): the game gives addons the guild chat only as
  -- secret values, history and new lines alike, while Blizzard's own window still shows it. The chat
  -- column says so and opens that window (found in game 2026-11-20, Warsong Gulch).
  view.Locked = ns.CreateFrame("Frame", nil, chatBox)
  view.Locked:SetAllPoints(chatBox)
  view.Locked:SetFrameLevel(chatBox:GetFrameLevel() + 20)
  view.Locked:EnableMouse(true)
  -- Olympus Guild: our body face in our ink over the game's template face
  view.Locked.Text = W.Text(view.Locked, "GameFontHighlight", L.CHAT_LOCKDOWN)
  view.Locked.Text:SetPoint("LEFT", 24, 16)
  view.Locked.Text:SetPoint("RIGHT", -24, 16)
  view.Locked.Button = W.Button(view.Locked, L.CHAT_LOCKDOWN_OPEN, function()
    UI.ShowBlizzard(L.CHAT_LOCKDOWN_OPENED)
  end, 180)
  view.Locked.Button:SetPoint("TOP", view.Locked.Text, "BOTTOM", 0, -12)
  view.Locked:Hide()
  view.Messages = view.Pane.Messages
  view.Timeline = view.Pane.Timeline
  view.Input = UI.ChatInput(left, function(text) ns.Chat.Send(view.kind, text) end)
  function view.Input:ShowKind(kind)
    local r, g, b = ChatColor(kind)
    self:ShowChannel(kind == "officer" and L.CHANNEL_OFFICER or L.CHANNEL_GUILD, r, g, b,
      kind == "officer" and L.CHAT_PLACEHOLDER_OFFICER or L.CHAT_PLACEHOLDER_GUILD)
  end
  view.Input:ShowKind("guild")

  function view:SetKind(kind)
    self.kind = kind
    self.Channel:SetText(kind == "officer" and L.CHANNEL_OFFICER or L.CHANNEL_GUILD)
    self.Input:ShowKind(kind)
    ns.Chat.Focus(true, kind)
    self.Pane:Reset()
    self.limit, self.grow = ns.Chat.WINDOW, nil
    self:RenderChat()
  end

  function view:RenderChat()
    local locked = ns.ChatLockdown()
    -- the lockdown note's ink follows the current mode
    local ink = OlyMode().heading
    self.Locked.Text:SetTextColor(ink[1], ink[2], ink[3])
    self.Locked:SetShown(locked)
    if locked then
      self.more = false
      self.Pane:Render({}, ChatColor(self.kind)) -- nothing it could show behind the note
      return
    end
    local lines, more = ns.Chat.History(self.kind, self.limit)
    if self.grow and more then
      -- the older lines asked for at the top arrived
      self.limit, self.grow = self.limit + ns.Chat.MORE, nil
      lines, more = ns.Chat.History(self.kind, self.limit)
    end
    self.more = more
    self.Pane:Render(lines, ChatColor(self.kind))
  end

  function view:RenderList()
    local online, total = ns.Roster.Counts()
    self.Count:SetText(L.ONLINE_COUNT:format(online, total))
    local field = ns.Settings().listSort
    if not SORTS[field] then field = "level" end
    self.SortButton:SetText(L["SORT_LABEL_" .. field:upper()])
    self.List:SetItems(SortOnline(ns.Roster.Online(), field))
    self.InviteButton:SetShown(ns.Roster.Can().invite)
  end

  function view:Refresh(event, kind)
    if event == "CHAT" then
      if kind == nil or kind == self.kind then self:RenderChat() end
      return
    end
    if event == "ROSTER" or event == "PROFS" then
      self:RenderList()
      return
    end
    self:RenderList()
    self:RenderChat()
  end

  function view:OnShow()
    self.limit, self.grow = ns.Chat.WINDOW, nil -- opened again: the newest lines, at the bottom
    -- Olympus Guild: the theme may have turned while the tab was away - the chat's greys are
    -- baked into the strings at render time, so the lines are rebuilt once in the new ink
    -- (before the reset, so the reading position is kept during the rebuild)
    if self.Pane.lastDark ~= nil and self.Pane.lastDark ~= (W.OlyDark and W.OlyDark()) then
      self:RenderChat()
    end
    self.Pane:Reset()
    ns.Chat.Focus(true, self.kind)
  end

  function view:OnHide()
    ns.Chat.Focus(false)
  end

  return view
end

UI.RegisterTab("chat", 1, "TAB_CHAT", Build)
