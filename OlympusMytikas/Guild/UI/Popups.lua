-- Member context menu (whisper, group invite, rank, removal, notes in Blizzard's window), the member tooltip and the
-- guild-invite box with suggestions.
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

-- "84/150", or "laut Notiz" for professions only known from a guild note
-- Olympus Guild: the popups' own ink, resolved LIVE at every show with palette values of our
-- own (the OlyStats pattern). W.Text froze the build-time mode in these boxes, the member
-- card's greys were dark-mode literals and its default text colour was white, so titles,
-- hints, fact labels and values stayed near-black or vanished on the wrong ground. Colours
-- of their own (class names, online green, cooldown oranges) stay untouched.
local function PopInkRGB(slot)
  if W and W.OlyDark and W.OlyDark() then
    if slot == "muted" then return 0.620, 0.650, 0.690 end
    if slot == "soft" then return 0.580, 0.600, 0.640 end
    return 0.840, 0.850, 0.870
  end
  if slot == "muted" then return 0.450, 0.470, 0.500 end
  if slot == "soft" then return 0.500, 0.520, 0.550 end
  return 0.078, 0.082, 0.090
end
local function PopInk(text, slot)
  if not text or type(text.SetTextColor) ~= "function" then return end
  pcall(text.SetTextColor, text, PopInkRGB(slot))
end

function UI.ProfLevel(prof)
  if prof.rank then return prof.rank .. (prof.max and ("/" .. prof.max) or "") end
  if prof.src == "note" then return "|cff999999–|r" end
  return "?"
end

local function SpecId(prof)
  local spec = type(prof) == "table" and prof.spec
  return type(spec) == "table" and type(spec.id) == "number" and spec.id > 0 and spec.id or nil
end

-- Short tag of a profession's specialization ("Goblin"), nil when none is known
function UI.SpecTag(prof)
  local id = SpecId(prof)
  if not id then return nil end
  local key = "SPEC_" .. id
  local text = ns.L[key]
  return text ~= key and text or nil
end

-- Full name of a profession's specialization in the client's language (the spell's name)
function UI.SpecName(prof)
  local id = SpecId(prof)
  return id and (ns.TradeSkill.RecipeName(id) or UI.SpecTag(prof)) or nil
end

-- Time left on a cooldown: "ready" in green, else "in 14 h"
function UI.CooldownLeft(entry)
  local L = ns.L
  if entry.left <= 0 then return "|cff4ce64c" .. L.CD_READY .. "|r" end
  local unit, count = ns.Cooldowns.Span(entry.left)
  return L.CD_LEFT:format((unit == "m" and L.CD_M or unit == "h" and L.CD_H or L.SPAN_D):format(count))
end

-- Whether the player hid a cooldown craft from the displays (options, professions: settings.hiddenCooldowns
-- = { [spellID] = true }). Only what Guildy shows: the readings are still taken and shared.
function UI.CooldownHidden(spell)
  local hidden = ns.Settings().hiddenCooldowns
  return type(hidden) == "table" and hidden[spell] == true
end

-- A member's cooldowns { { spell, readyAt, left } }, of one profession or all (skillLine nil), and when
-- they were read; nil when nothing is known of them. Hidden crafts are left out.
function UI.CooldownsOf(m, skillLine)
  local guild = ns.GuildData()
  local book = guild and guild.cooldowns
  local list = book and ns.Cooldowns.Of(book, m.key, ns.Now())
  if not list then return nil end
  local watched = ns.Cooldowns.Watched(ns.DB() and ns.DB().cooldownSpells)
  local out = {}
  for _, entry in ipairs(list) do
    if (not skillLine or watched[entry.spell] == skillLine) and not UI.CooldownHidden(entry.spell) then
      out[#out + 1] = entry
    end
  end
  return out, book[m.key].ts
end

-- "as of 3 h ago" for a reading older than an hour, nil for a fresh one
function UI.CooldownAge(ts)
  local age = ns.Now() - (ts or 0)
  if age < 3600 then return nil end
  return ns.L.CD_AS_OF:format(ns.Roster.LastOnlineText({ online = false, daysOffline = age / 86400 }))
end

function UI.Whisper(name)
  local tell = rawget(_G, "ChatFrame_SendTell") or (ChatFrameUtil and ChatFrameUtil.SendTell)
  if tell then pcall(tell, name) end
end

-- A 1x1 frame at the mouse, for menus opened where no frame sits (names in the chat)
local cursorAnchor
function UI.CursorAnchor()
  cursorAnchor = cursorAnchor or ns.CreateFrame("Frame", nil, UIParent)
  cursorAnchor:SetSize(1, 1)
  local x, y = GetCursorPosition()
  local scale = UIParent:GetEffectiveScale() or 1
  cursorAnchor:ClearAllPoints()
  cursorAnchor:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (x or 0) / scale, (y or 0) / scale)
  return cursorAnchor
end

-- WoW has no clipboard access: a small box with the text selected, Ctrl+C copies and closes it.
-- hint: the line above the text (default: how to copy)
local copyBox
function UI.CopyText(text, hint)
  local L = ns.L
  if not copyBox then
    copyBox = ns.Pad.Popup(W.Box(UIParent, 0.06, 0.95))
    ns.OlyTint.Watch(copyBox)
    copyBox:SetFrameStrata("DIALOG")
    copyBox:SetSize(320, 74) -- room for the longest hint ("/ginvite …", frFR)
    copyBox:EnableMouse(true)
    copyBox.Title = W.Text(copyBox, "GameFontNormalSmall", L.COPY_HINT)
    copyBox.Title:SetPoint("TOP", 0, -12)
    copyBox.Edit = W.EditBox(copyBox, 280)
    copyBox.Edit:SetPoint("TOP", copyBox.Title, "BOTTOM", 0, -10)
    copyBox.Edit:SetScript("OnEscapePressed", function() copyBox:Hide() end)
    copyBox.Edit:SetScript("OnEnterPressed", function() copyBox:Hide() end)
    -- typing must not change the text: put it back and select it again
    copyBox.Edit:SetScript("OnTextChanged", function(self, user)
      if user and self:GetText() ~= copyBox.text then self:SetText(copyBox.text); self:HighlightText() end
    end)
    copyBox.Edit:SetScript("OnKeyDown", function(_, key)
      if key == "C" and IsControlKeyDown() then C_Timer.After(0, function() copyBox:Hide() end) end
    end)
    copyBox:HookScript("OnHide", function() copyBox.Edit:ClearFocus() end)
    tinsert(UISpecialFrames, "GuildyCopyBox")
    _G.GuildyCopyBox = copyBox
  end
  copyBox.text = text
  copyBox.Title:SetText(hint or L.COPY_HINT)
  PopInk(copyBox.Title, "heading") -- the box's texts follow the mode live, whenever it shows
  PopInk(copyBox.Edit, "heading")
  copyBox:ClearAllPoints()
  copyBox:SetPoint("TOPLEFT", UI.CursorAnchor(), "TOPLEFT", -20, 20)
  copyBox:SetClampedToScreen(true)
  copyBox:Show()
  copyBox.Edit:SetText(text)
  copyBox.Edit:SetFocus()
  copyBox.Edit:HighlightText()
end

-- Text of many lines to copy (the bank ledger as a table, UI/TabBank.lua): a larger window in the middle
-- of the screen, all of it selected. Ctrl+C copies, Escape or the button closes it. hint: the line under
-- the title (default: how to copy). range (optional): a row "From ... to ..." over the text, with
-- range.from and range.to typed in at first; its button calls range.apply(from, to), which returns the new
-- text and title, or nil when the days are no days (the hint then says how to type them).
local copyArea
function UI.CopyLines(text, title, hint, range)
  local L = ns.L
  if not copyArea then
    copyArea = ns.Pad.Popup(W.Box(UIParent, 0.06, 0.95))
    ns.OlyTint.Watch(copyArea)
    copyArea:SetFrameStrata("DIALOG")
    copyArea:SetSize(620, 380)
    copyArea:EnableMouse(true)
    copyArea.Title = W.Text(copyArea, "GameFontNormal")
    copyArea.Title:SetPoint("TOPLEFT", 14, -12)
    copyArea.Title:SetPoint("RIGHT", -14, 0)
    copyArea.Title:SetJustifyH("LEFT")
    copyArea.Hint = W.Text(copyArea, "GameFontDisableSmall", L.COPY_LINES_HINT)
    copyArea.Hint:SetPoint("TOPLEFT", copyArea.Title, "BOTTOMLEFT", 0, -6)
    copyArea.Hint:SetPoint("RIGHT", -14, 0)
    copyArea.Hint:SetJustifyH("LEFT")
    -- the days to copy: From [ ] to [ ] [Show]
    local row = ns.CreateFrame("Frame", nil, copyArea)
    copyArea.Range = row
    row:SetPoint("TOPLEFT", copyArea.Hint, "BOTTOMLEFT", 0, -8)
    row:SetPoint("RIGHT", -14, 0)
    row:SetHeight(22)
    row.FromLabel = W.Text(row, "GameFontNormalSmall", L.COPY_RANGE_FROM)
    row.FromLabel:SetPoint("LEFT", 0, 0)
    row.From = W.EditBox(row, 96)
    row.From:SetPoint("LEFT", row.FromLabel, "RIGHT", 8, 0)
    row.ToLabel = W.Text(row, "GameFontNormalSmall", L.COPY_RANGE_TO)
    row.ToLabel:SetPoint("LEFT", row.From, "RIGHT", 10, 0)
    row.To = W.EditBox(row, 96)
    row.To:SetPoint("LEFT", row.ToLabel, "RIGHT", 8, 0)
    local function Apply()
      local r = copyArea.range
      if not r then return end
      row.From:ClearFocus()
      row.To:ClearFocus()
      local newText, newTitle = r.apply(row.From:GetText(), row.To:GetText())
      if not newText then
        copyArea.Hint:SetText(L.COPY_RANGE_BAD)
        return
      end
      copyArea.text = newText
      copyArea.Title:SetText(newTitle or "")
      copyArea.Hint:SetText(copyArea.hint or L.COPY_LINES_HINT)
      local edit = copyArea.Area.EditBox
      edit:SetText(newText)
      edit:SetFocus()
      edit:HighlightText()
    end
    row.Apply = W.Button(row, L.COPY_RANGE_APPLY, Apply, 80, { small = true })
    row.Apply:SetPoint("LEFT", row.To, "RIGHT", 10, 0)
    row.From:SetScript("OnEnterPressed", Apply)
    row.To:SetScript("OnEnterPressed", Apply)
    copyArea.Area = W.InputArea(copyArea)
    copyArea.Area:SetPoint("BOTTOMRIGHT", -34, 44)
    local edit = copyArea.Area.EditBox
    edit:SetWidth(570)
    edit:SetFontObject("GameFontHighlightSmall")
    edit:SetScript("OnEscapePressed", function() copyArea:Hide() end)
    -- typing must not change the text: put it back and select it again
    edit:SetScript("OnTextChanged", function(self, user)
      if user and self:GetText() ~= copyArea.text then self:SetText(copyArea.text); self:HighlightText() end
    end)
    edit:SetScript("OnKeyDown", function(_, key)
      if key == "C" and IsControlKeyDown() then C_Timer.After(0, function() copyArea:Hide() end) end
    end)
    copyArea.Close = W.Button(copyArea, L.BATCH_CLOSE, function() copyArea:Hide() end, 100, { small = true })
    copyArea.Close:SetPoint("BOTTOMRIGHT", -14, 12)
    copyArea:HookScript("OnHide", function() edit:ClearFocus() end)
    tinsert(UISpecialFrames, "GuildyCopyLines")
    _G.GuildyCopyLines = copyArea
  end
  copyArea.text = text
  copyArea.Title:SetText(title or "")
  copyArea.hint = hint
  copyArea.Hint:SetText(hint or L.COPY_LINES_HINT)
  PopInk(copyArea.Title, "heading") -- the box's texts follow the mode live, whenever it shows
  PopInk(copyArea.Hint, "soft")
  PopInk(copyArea.Range.FromLabel, "muted")
  PopInk(copyArea.Range.ToLabel, "muted")
  PopInk(copyArea.Area.EditBox, "heading")
  copyArea.range = range
  copyArea.Range:SetShown(range ~= nil)
  if range then
    copyArea.Range.From:SetText(range.from or "")
    copyArea.Range.To:SetText(range.to or "")
  end
  copyArea.Area:ClearAllPoints()
  copyArea.Area:SetPoint("TOPLEFT", range and copyArea.Range or copyArea.Hint, "BOTTOMLEFT", 0, -10)
  copyArea.Area:SetPoint("BOTTOMRIGHT", -34, 44)
  copyArea:ClearAllPoints()
  copyArea:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  copyArea:Show()
  local edit = copyArea.Area.EditBox
  edit:SetText(text)
  edit:SetFocus()
  edit:HighlightText()
end

-- The player's own note on a member (Core/MyNotes.lua): a small box at the mouse, Enter keeps the text,
-- Escape leaves it as it was, an empty text removes the note. Only this computer keeps it.
local noteBox
function UI.EditMyNote(m)
  local L = ns.L
  if not m or not m.key then return end
  if not noteBox then
    noteBox = ns.Pad.Popup(W.Box(UIParent, 0.06, 0.95))
    ns.OlyTint.Watch(noteBox)
    noteBox:SetFrameStrata("DIALOG")
    noteBox:SetSize(360, 96)
    noteBox:EnableMouse(true)
    noteBox.Title = W.Text(noteBox, "GameFontNormalSmall")
    noteBox.Title:SetPoint("TOPLEFT", 14, -12)
    noteBox.Title:SetPoint("RIGHT", -14, 0)
    noteBox.Title:SetJustifyH("LEFT")
    noteBox.Title:SetWordWrap(false)
    noteBox.Edit = W.EditBox(noteBox, 326)
    noteBox.Edit:SetPoint("TOPLEFT", noteBox.Title, "BOTTOMLEFT", 4, -8)
    noteBox.Edit:SetMaxLetters(ns.MyNotes.MAX)
    noteBox.Edit:SetScript("OnEscapePressed", function() noteBox:Hide() end)
    noteBox.Edit:SetScript("OnEnterPressed", function(self)
      local db, key = ns.DB(), noteBox.key
      noteBox:Hide()
      if db and key then
        ns.MyNotes.Set(db, key, self:GetText())
        ns.Fire("MYNOTE", key)
      end
    end)
    noteBox.Hint = W.Text(noteBox, "GameFontDisableSmall", L.MY_NOTE_HINT)
    noteBox.Hint:SetPoint("TOPLEFT", noteBox.Edit, "BOTTOMLEFT", -4, -6)
    noteBox.Hint:SetPoint("RIGHT", -14, 0)
    noteBox.Hint:SetJustifyH("LEFT")
    noteBox:HookScript("OnHide", function() noteBox.Edit:ClearFocus() end)
    tinsert(UISpecialFrames, "GuildyMyNoteBox")
    _G.GuildyMyNoteBox = noteBox
  end
  noteBox.key = m.key
  noteBox.Title:SetText(L.MY_NOTE_FOR:format(W.ClassName(m.name, m.classFile)))
  PopInk(noteBox.Title, "heading") -- the box's texts follow the mode live, whenever it shows
  PopInk(noteBox.Hint, "soft")
  PopInk(noteBox.Edit, "heading")
  noteBox:ClearAllPoints()
  noteBox:SetPoint("TOPLEFT", UI.CursorAnchor(), "TOPLEFT", -20, 20)
  noteBox:SetClampedToScreen(true)
  noteBox:Show()
  noteBox.Edit:SetText(ns.MyNotes.Get(ns.DB(), m.key) or "")
  noteBox.Edit:SetFocus()
  noteBox.Edit:HighlightText()
end

-- Main and alts set by hand (Family.SetManual, GuildyDB.myMains): only this computer keeps them, and they
-- count before what notes and other Guildy users say. Fires "FAMILY" when it changed.
function UI.SetMyMain(m, mainKey)
  local db = ns.DB()
  if not (db and m and m.key) then return false end
  if not ns.Family.SetManual(db, m.key, mainKey) then return false end
  ns.Fire("FAMILY")
  return true
end

-- Completes a member's name at each letter typed at the end of the box, as Blizzard's own name boxes do:
-- the added part is marked, so the next letter replaces it. (OnChar does not come for deleting, so a
-- deleted part stays gone.) except: the member left out.
local function CompleteMember(edit, except)
  local text = edit:GetText() or ""
  if edit:GetCursorPosition() ~= #text then return end
  local names = {}
  for _, member in ipairs(ns.Roster.Members()) do
    if member.key ~= except then names[#names + 1] = member.name end
  end
  local full = ns.Names.Complete(text, names)
  if not full then return end
  edit:SetText(full)
  edit:HighlightText(#text, #full)
  edit:SetCursorPosition(#text)
end

-- A small box at the mouse: the name of the member's main, completed while typing. Enter keeps it when a
-- member of that name is in the guild, an empty name makes it automatic again, Escape leaves it as it was.
local mainBox
function UI.EditMyMain(m)
  local L = ns.L
  if not m or not m.key then return end
  if not mainBox then
    mainBox = ns.Pad.Popup(W.Box(UIParent, 0.06, 0.95))
    ns.OlyTint.Watch(mainBox)
    mainBox:SetFrameStrata("DIALOG")
    mainBox:SetSize(360, 96)
    mainBox:EnableMouse(true)
    mainBox.Title = W.Text(mainBox, "GameFontNormalSmall")
    mainBox.Title:SetPoint("TOPLEFT", 14, -12)
    mainBox.Title:SetPoint("RIGHT", -14, 0)
    mainBox.Title:SetJustifyH("LEFT")
    mainBox.Title:SetWordWrap(false)
    mainBox.Edit = W.EditBox(mainBox, 326)
    mainBox.Edit:SetPoint("TOPLEFT", mainBox.Title, "BOTTOMLEFT", 4, -8)
    mainBox.Edit:SetMaxLetters(64)
    mainBox.Edit:SetScript("OnChar", function(self) CompleteMember(self, mainBox.member.key) end)
    mainBox.Edit:SetScript("OnEscapePressed", function() mainBox:Hide() end)
    mainBox.Edit:SetScript("OnEnterPressed", function(self)
      local member = mainBox.member
      local text = (self:GetText() or ""):match("^%s*(.-)%s*$")
      if text == "" then
        UI.SetMyMain(member, nil)
        mainBox:Hide()
        return
      end
      local main = ns.Roster.Find(text)
      if not main or main.key == member.key then
        mainBox.Hint:SetText("|cffff5a4a" .. L.MY_MAIN_UNKNOWN:format(text) .. "|r")
        return
      end
      UI.SetMyMain(member, main.key)
      mainBox:Hide()
    end)
    mainBox.Hint = W.Text(mainBox, "GameFontDisableSmall", L.MY_MAIN_HINT)
    mainBox.Hint:SetPoint("TOPLEFT", mainBox.Edit, "BOTTOMLEFT", -4, -6)
    mainBox.Hint:SetPoint("RIGHT", -14, 0)
    mainBox.Hint:SetJustifyH("LEFT")
    mainBox:HookScript("OnHide", function() mainBox.Edit:ClearFocus() end)
    tinsert(UISpecialFrames, "GuildyMyMainBox")
    _G.GuildyMyMainBox = mainBox
  end
  mainBox.member = m
  mainBox.Title:SetText(L.MY_MAIN_FOR:format(W.ClassName(m.name, m.classFile)))
  mainBox.Hint:SetText(L.MY_MAIN_HINT)
  PopInk(mainBox.Title, "heading") -- the box's texts follow the mode live, whenever it shows
  PopInk(mainBox.Hint, "soft")
  PopInk(mainBox.Edit, "heading")
  mainBox:ClearAllPoints()
  mainBox:SetPoint("TOPLEFT", UI.CursorAnchor(), "TOPLEFT", -20, 20)
  mainBox:SetClampedToScreen(true)
  mainBox:Show()
  local current = ns.Family.Manual(ns.DB())[m.key]
  local main = current and ns.Roster.Find(current)
  mainBox.Edit:SetText(main and main.name or "")
  mainBox.Edit:SetFocus()
  mainBox.Edit:HighlightText()
end

-- The menu entries for it: set the main, and either "no alt" or back to automatic
function UI.MyMainEntries(m)
  local L = ns.L
  local set = ns.Family.Manual(ns.DB())[m.key]
  local entries = { { text = L.MY_MAIN_EDIT, onClick = function() UI.EditMyMain(m) end } }
  if set ~= nil then
    entries[2] = { text = L.MY_MAIN_AUTO, onClick = function() UI.SetMyMain(m, nil) end }
  else
    entries[2] = { text = L.MY_MAIN_NONE, onClick = function() UI.SetMyMain(m, false) end }
  end
  return entries
end

-- A member's join date set by hand (Core/Tenure.lua, guild.joinedByHand): a box at the mouse like the
-- main's. Enter keeps a date in the player's date style (or 2025-03-14), an empty one makes it automatic
-- again, Escape leaves it as it was.
local joinBox
local function JoinExample()
  return ns.GameStats.Date(ns.DateFormat(true), ns.Now())
end
function UI.EditJoined(m)
  local L = ns.L
  if not m or not m.key then return end
  if not joinBox then
    joinBox = ns.Pad.Popup(W.Box(UIParent, 0.06, 0.95))
    ns.OlyTint.Watch(joinBox)
    joinBox:SetFrameStrata("DIALOG")
    joinBox:SetSize(360, 96)
    joinBox:EnableMouse(true)
    joinBox.Title = W.Text(joinBox, "GameFontNormalSmall")
    joinBox.Title:SetPoint("TOPLEFT", 14, -12)
    joinBox.Title:SetPoint("RIGHT", -14, 0)
    joinBox.Title:SetJustifyH("LEFT")
    joinBox.Title:SetWordWrap(false)
    joinBox.Edit = W.EditBox(joinBox, 326)
    joinBox.Edit:SetPoint("TOPLEFT", joinBox.Title, "BOTTOMLEFT", 4, -8)
    joinBox.Edit:SetMaxLetters(16)
    joinBox.Edit:SetScript("OnEscapePressed", function() joinBox:Hide() end)
    joinBox.Edit:SetScript("OnEnterPressed", function(self)
      local member = joinBox.member
      local text = (self:GetText() or ""):match("^%s*(.-)%s*$")
      if text == "" then
        ns.Roster.SetJoinedByHand(member, nil)
        joinBox:Hide()
        return
      end
      local day = ns.Tenure.ParseDate(text, ns.DateStyle(), ns.Tenure.Day(ns.Now()))
      if not day then
        joinBox.Hint:SetText("|cffff5a4a" .. L.MY_JOINED_BAD:format(text, JoinExample()) .. "|r")
        return
      end
      ns.Roster.SetJoinedByHand(member, day)
      joinBox:Hide()
    end)
    joinBox.Hint = W.Text(joinBox, "GameFontDisableSmall")
    joinBox.Hint:SetPoint("TOPLEFT", joinBox.Edit, "BOTTOMLEFT", -4, -6)
    joinBox.Hint:SetPoint("RIGHT", -14, 0)
    joinBox.Hint:SetJustifyH("LEFT")
    joinBox:HookScript("OnHide", function() joinBox.Edit:ClearFocus() end)
    tinsert(UISpecialFrames, "GuildyJoinedBox")
    _G.GuildyJoinedBox = joinBox
  end
  joinBox.member = m
  joinBox.Title:SetText(L.MY_JOINED_FOR:format(W.ClassName(m.name, m.classFile)))
  joinBox.Hint:SetText(L.MY_JOINED_HINT:format(JoinExample()))
  PopInk(joinBox.Title, "heading") -- the box's texts follow the mode live, whenever it shows
  PopInk(joinBox.Hint, "soft")
  PopInk(joinBox.Edit, "heading")
  joinBox:ClearAllPoints()
  joinBox:SetPoint("TOPLEFT", UI.CursorAnchor(), "TOPLEFT", -20, 20)
  joinBox:SetClampedToScreen(true)
  joinBox:Show()
  local day = ns.Tenure.ByHand(ns.GuildData())[m.key]
  joinBox.Edit:SetText(day and ns.GameStats.Date(ns.DateFormat(true), day * 86400 + 43200) or "")
  joinBox.Edit:SetFocus()
  joinBox.Edit:HighlightText()
end

-- The menu entries for it: set the date, and back to automatic when one is set
function UI.JoinedEntries(m)
  local L = ns.L
  local entries = { { text = L.MY_JOINED_EDIT, onClick = function() UI.EditJoined(m) end } }
  if ns.Tenure.ByHand(ns.GuildData())[m.key] then
    entries[2] = { text = L.MY_JOINED_AUTO, onClick = function() ns.Roster.SetJoinedByHand(m, nil) end }
  end
  return entries
end

-- Left click on a member anywhere: the character page; shift-click whispers
function UI.MemberClick(m)
  if not m then return end
  if IsShiftKeyDown() then UI.Whisper(m.fullName) else UI.ShowMember(m) end
end

-- Context menu for a roster member (right click anywhere). Officers get one step up and one step down,
-- each naming the rank it leads to (one rank per click, see UI/Commands.lua). anchor defaults to the
-- mouse position.
function UI.MemberMenu(m, anchor)
  local L, R = ns.L, ns.Roster
  local can = R.Can()
  local items = {
    { text = W.ClassName(m.name, m.classFile), isTitle = true },
    { text = L.MEMBER_OPEN_PAGE, onClick = function() UI.ShowMember(m) end },
    { text = L.WHISPER, onClick = function() UI.Whisper(m.fullName) end, disabled = not m.online },
    { text = L.GROUP_INVITE, onClick = function() R.GroupInvite(m) end, disabled = not m.online },
    { text = L.COPY_NAME, onClick = function() UI.CopyText(m.name) end },
    { text = L.MY_NOTE_EDIT, onClick = function() UI.EditMyNote(m) end },
  }
  for _, entry in ipairs(UI.MyMainEntries(m)) do items[#items + 1] = entry end
  for _, entry in ipairs(UI.JoinedEntries(m)) do items[#items + 1] = entry end
  -- professions that are wrong: thrown away, the next reading starts from nothing
  items[#items + 1] = { text = L.MEMBER_FORGET_PROFS, onClick = function()
    if ns.TradeSkill.Forget(m) then ns.Print(L.MEMBER_FORGOT_PROFS:format(m.name)) end
  end }
  local rights = R.Rights(m)
  -- rank and notes: Blizzard's own member panel beside the character page (UI/Notes.lua)
  if can.editPublic or can.editOfficer then
    -- notes are edited on the character page (UI/Notes.lua)
    items[#items + 1] = { text = L.NOTES_IN_BLIZZARD, onClick = function() UI.ShowMember(m) end }
  end
  -- removal last and red, always behind a confirmation
  if can.remove then
    items[#items + 1] = { text = L.REMOVE, disabled = not rights.remove, color = { 1, 0.25, 0.2 },
      onClick = function() UI.ConfirmRemove(m) end }
  end
  W.OpenMenu(anchor or UI.CursorAnchor(), items, 210)
end

-- A right-click on a member in Guildy opens Blizzard's guild member menu, not Guildy's (UI/Notes.lua:
-- the secure pick button right-clicks the member's row in Blizzard's list). Guildy's own entries that
-- must stay reachable go into that menu (Blizzard's Menu.ModifyMenu).
function UI.HookMemberMenu()
  local menu = rawget(_G, "Menu")
  if not (menu and menu.ModifyMenu) then return end
  pcall(menu.ModifyMenu, "MENU_UNIT_COMMUNITIES_GUILD_MEMBER", function(_, root, context)
    -- the gamepad interface: the entry would break the menu's protected actions (ns.GamepadUI)
    if ns.GamepadUI() or not root or type(context) ~= "table" or ns.AnySecret(context.guid, context.name) then return end
    local m = ns.Roster.FindByGuid(context.guid) or ns.Roster.Find(context.name)
    if not m then return end
    root:CreateDivider()
    -- the player's own note, kept only on this computer
    root:CreateButton(ns.L.MY_NOTE_EDIT, function() UI.EditMyNote(m) end)
    -- main and alts set by hand, also only on this computer
    for _, entry in ipairs(UI.MyMainEntries(m)) do root:CreateButton(entry.text, entry.onClick) end
    -- the join date set by hand, also only on this computer
    for _, entry in ipairs(UI.JoinedEntries(m)) do root:CreateButton(entry.text, entry.onClick) end
    -- professions that are wrong: thrown away, the next reading starts from nothing
    root:CreateButton(ns.L.MEMBER_FORGET_PROFS, function()
      if ns.TradeSkill.Forget(m) then ns.Print(ns.L.MEMBER_FORGOT_PROFS:format(m.name)) end
    end)
    -- Blizzard's menu has no removal: the entry opens Guildy's confirmation, whose button runs
    -- Blizzard's secure /gremove (UI/Commands.lua), so no member page has to be opened for it
    if ns.Roster.Can().remove and ns.Roster.Rights(m).remove then
      root:CreateButton("|cffff4033" .. ns.L.REMOVE .. "|r", function() UI.ConfirmRemove(m) end)
    end
  end)
end

-- Guild invite for a player outside the guild (the player menus of the chat and unit frames,
-- Game/Blacklist.lua): "/ginvite Name-Realm" in the copy box, the player pastes it into the chat.
-- Nothing an addon puts there can invite: a name it writes into Blizzard's invite dialog or a command
-- it puts into the chat box taints Blizzard's code that reads it, and the invite is blocked
-- (ADDON_ACTION_FORBIDDEN Invite(), verified 2026-11-27). Text the player pasted is the player's own.
-- /ginvite wants the name as the invite dialog does, with the hyphen (Names.ToServer).
function UI.CopyInvite(name)
  if not name then return end
  UI.CopyText("/ginvite " .. ns.Names.ToServer(name), ns.L.INVITE_COPY_HINT)
end

-- Where a member's tooltip stands (settings.tooltipAnchor, Guildy's options):
--   "cursor"  = at the mouse (default)
--   "window"  = beside Guildy's window at the row's height, so it never covers the list
--   "row"     = beside the hovered row
--   "default" = the game's own spot
UI.TOOLTIP_ANCHORS = { "cursor", "window", "row", "default" }
function UI.TooltipAnchor()
  local chosen = ns.Settings().tooltipAnchor
  for _, known in ipairs(UI.TOOLTIP_ANCHORS) do
    if chosen == known then return chosen end
  end
  return "cursor"
end

-- The member tooltip: a panel of Guildy's own (W.FloatingPanel, the look of the score panel and the item
-- tooltips), laid out like a card. One column: name, who and where, the facts with their labels in a
-- column of their own, professions, cooldowns, the click hint, with hairlines between the groups. Every
-- caller hides it with GameTooltip:Hide() (hooked below), as it did when it was the game's tooltip.
local TIP_PAD, TIP_MIN, TIP_MAX = 12, 290, 460
local function TipInk(slot) return { PopInkRGB(slot) } end -- the card greys, read in the current mode
local tip

-- The icon of each class's three talent trees in tab order, and of the feral druid's two forms
local TREE_ICONS = {
  WARRIOR = { "Ability_Rogue_Eviscerate", "Ability_Warrior_InnerRage", "INV_Shield_06" },
  PALADIN = { "Spell_Holy_HolyBolt", "Spell_Holy_DevotionAura", "Spell_Holy_AuraOfLight" },
  HUNTER = { "Ability_Hunter_BeastTaming", "Ability_Marksmanship", "Ability_Hunter_SwiftStrike" },
  ROGUE = { "Ability_Rogue_Eviscerate", "Ability_BackStab", "Ability_Stealth" },
  PRIEST = { "Spell_Holy_WordFortitude", "Spell_Holy_HolyBolt", "Spell_Shadow_ShadowWordPain" },
  SHAMAN = { "Spell_Nature_Lightning", "Spell_Nature_LightningShield", "Spell_Nature_MagicImmunity" },
  MAGE = { "Spell_Holy_MagicalSentry", "Spell_Fire_FireBolt02", "Spell_Frost_FrostBolt02" },
  WARLOCK = { "Spell_Shadow_DeathCoil", "Spell_Shadow_Metamorphosis", "Spell_Shadow_RainOfFire" },
  DRUID = { "Spell_Nature_StarFall", "Ability_Racial_BearForm", "Spell_Nature_HealingTouch" },
}
local FORM_ICONS = { DRUID_CAT = "Ability_Druid_CatForm", DRUID_BEAR = "Ability_Racial_BearForm" }
UI.TREE_ICONS = TREE_ICONS

-- The talent spec of m as an icon and the tree's name, nil when it is not known (Game/Talents.lua)
function UI.TalentSpec(m)
  local guild = ns.GuildData()
  local tal = guild and type(guild.talents) == "table" and guild.talents[m.key] or nil
  if type(tal) ~= "table" or not ns.GameGear then return nil end
  local rec = type(guild.gear) == "table" and guild.gear[m.key] or nil
  local spec, tree = ns.GameGear.SpecFor(m, rec, tal)
  if not spec then return nil end
  local icons = TREE_ICONS[m.classFile]
  local icon = FORM_ICONS[spec] or (icons and icons[tree])
  local name = ns.GameTalents and ns.GameTalents.TreeName(m.classFile, tree)
  if name and spec == "DRUID_CAT" then name = ns.L.TALENT_CAT:format(name)
  elseif name and spec == "DRUID_BEAR" then name = ns.L.TALENT_BEAR:format(name) end
  return { icon = icon and ("Interface\\Icons\\" .. icon) or nil, name = name }
end

local function Acquire(pool, make)
  pool.used = pool.used + 1
  local object = pool[pool.used]
  if not object then
    object = make()
    pool[pool.used] = object
  end
  object:Show()
  return object
end

local function Tip()
  if tip then return tip end
  tip = W.FloatingPanel(W.Box(UIParent))
  ns.OlyTint.Watch(tip)
  tip:Hide()
  tip.texts, tip.icons, tip.rules = { used = 0 }, { used = 0 }, { used = 0 }
  -- gone with the mouse (or the controller's cursor): callers hide the game's tooltip on leave; this is
  -- the net under that
  tip:SetScript("OnUpdate", function(self)
    local owner = self.owner
    if owner and (not owner:IsVisible() or not ns.Pointed(owner)) then self:Hide() end
  end)
  local hook = rawget(_G, "hooksecurefunc")
  if hook and GameTooltip then
    hook(GameTooltip, "Hide", function() if not tip.showing then tip:Hide() end end)
    hook(GameTooltip, "SetOwner", function() if not tip.showing then tip:Hide() end end)
  end
  return tip
end
UI.MemberTip = function() return tip end

-- Building the card: rows first, then one layout pass once the width is known
local Card = {}
Card.__index = Card

local function NewCard(frame)
  for _, pool in pairs({ frame.texts, frame.icons, frame.rules }) do
    for i = 1, pool.used do pool[i]:Hide() end
    pool.used = 0
  end
  return setmetatable({ frame = frame, rows = {} }, Card)
end

function Card:Text(text, template, color)
  local frame = self.frame
  local fs = Acquire(frame.texts, function() return W.Text(frame, "GameTooltipText") end)
  fs:SetFontObject(template or "GameTooltipText")
  fs:SetWidth(0)
  fs:SetWordWrap(false)
  fs:SetJustifyH("LEFT")
  fs:SetText(text or "")
  local c = color or { PopInkRGB("heading") } -- no colour of its own: the ink (white vanished on light)
  fs:SetTextColor(c[1], c[2], c[3])
  return fs
end

function Card:Icon(path, size, atlas)
  local frame = self.frame
  local icon = Acquire(frame.icons, function() return frame:CreateTexture(nil, "ARTWORK") end)
  if atlas then
    icon:SetAtlas(atlas)
    icon:SetTexCoord(0, 1, 0, 1)
  else
    icon:SetTexture(path)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  end
  icon:SetSize(size, size)
  return icon
end

-- A line: icons, then the left text, a right text at the right edge; gap = space above it, wrap = may
-- take more lines where the tooltip is at its widest, free = does not widen the tooltip
function Card:Line(left, right, opts)
  opts = opts or {}
  self.rows[#self.rows + 1] = { kind = "line", left = left, right = right, icons = opts.icons, gap = opts.gap or 0,
    wrap = opts.wrap, free = opts.free }
end

-- A label in the muted column and its value beside it (wraps)
function Card:Fact(label, value)
  self.rows[#self.rows + 1] = { kind = "fact", left = self:Text(label, "GameTooltipText", TipInk("muted")),
    right = self:Text(value), gap = 2 }
end

function Card:Rule()
  self.rows[#self.rows + 1] = { kind = "rule" }
end

local function Width(fs) return fs and fs:GetStringWidth() or 0 end

function Card:Layout()
  local frame, width, labelW = self.frame, TIP_MIN, 0
  for _, row in ipairs(self.rows) do
    if row.kind == "fact" then labelW = math.max(labelW, Width(row.left)) end
  end
  for _, row in ipairs(self.rows) do
    local need = 0
    if row.kind == "fact" then
      need = labelW + 14 + Width(row.right)
    elseif row.kind == "line" and not row.free then
      -- as the layout below places them: icons 4 apart and 2 more before the text, 12 before a right text
      for _, icon in ipairs(row.icons or {}) do need = need + icon:GetWidth() + 4 end
      if row.icons and #row.icons > 0 then need = need + 2 end
      need = need + Width(row.left) + (row.right and (Width(row.right) + 12) or 0)
    end
    width = math.max(width, need + 2 * TIP_PAD + 4) -- (+4: the font's rounding never breaks a line that fits)
  end
  width = math.min(TIP_MAX, math.ceil(width))
  local inner, y = width - 2 * TIP_PAD, -TIP_PAD
  for _, row in ipairs(self.rows) do
    if row.kind == "rule" then
      local rule = Acquire(frame.rules, function()
        local t = frame:CreateTexture(nil, "ARTWORK")
        t:SetColorTexture(W.GOLD[1], W.GOLD[2], W.GOLD[3], 0.3)
        t:SetHeight(1)
        return t
      end)
      y = y - 8
      rule:ClearAllPoints()
      rule:SetPoint("TOPLEFT", frame, "TOPLEFT", TIP_PAD, y)
      rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -TIP_PAD, y)
      y = y - 9
    else
      y = y - row.gap
      local x, height = TIP_PAD, 0
      for _, icon in ipairs(row.icons or {}) do
        icon:ClearAllPoints()
        icon:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y)
        x = x + icon:GetWidth() + 4
        height = math.max(height, icon:GetHeight())
      end
      if x > TIP_PAD then x = x + 2 end
      local rightW = Width(row.right)
      if row.right then
        row.right:ClearAllPoints()
        if row.kind == "fact" then
          row.right:SetPoint("TOPLEFT", frame, "TOPLEFT", TIP_PAD + labelW + 14, y)
          row.right:SetWidth(math.max(1, inner - labelW - 14))
          row.right:SetWordWrap(true)
          height = math.max(height, row.right:GetStringHeight())
        else
          local offset = height > 0 and math.max(0, (height - row.right:GetStringHeight()) / 2) or 0
          row.right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -TIP_PAD, y - offset)
        end
      end
      if row.left then
        local room = inner - (x - TIP_PAD) - (rightW > 0 and rightW + 12 or 0)
        if row.kind == "fact" then room = labelW + 4 end
        row.left:SetWidth(math.max(1, room))
        row.left:SetWordWrap(row.wrap == true)
        local offset = height > 0 and math.max(0, (height - row.left:GetStringHeight()) / 2) or 0
        row.left:ClearAllPoints()
        row.left:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y - offset)
        height = math.max(height, row.left:GetStringHeight())
      end
      y = y - height
    end
  end
  frame:SetSize(width, math.ceil(-y + TIP_PAD))
end

local TOOLTIP_ROOM = 320 -- what a member tooltip needs beside the window
local function Place(frame, owner)
  local mode = UI.TooltipAnchor()
  frame:ClearAllPoints()
  if mode == "default" then
    frame:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -13, 64)
    return
  end
  local window = UI.frame
  local target = mode == "row" and owner or window
  local left, right = target and target:GetLeft(), target and target:GetRight()
  local screen = UIParent:GetWidth()
  if mode == "cursor" or not (window and left and right and screen) then
    -- right of and below the pointer; above it, or left of it, where the screen has no room
    local getCursor = rawget(_G, "GetCursorPosition")
    local x, y
    if getCursor then x, y = getCursor() end
    local scale = UIParent:GetEffectiveScale() or 1
    x, y = (x or 0) / scale, (y or 0) / scale
    local w, h = frame:GetWidth(), frame:GetHeight()
    local px = (screen and x + 18 + w > screen) and (x - 12 - w) or (x + 18)
    local py = (y - 14 - h < 0) and (y + 8 + h) or (y - 14)
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", px, py)
    return
  end
  -- at the row's height; right of the target where there is room (past the window's side tabs), else left
  local top, targetTop = owner:GetTop(), target:GetTop()
  local y = (top and targetTop) and (top - targetTop) or 0
  local scale = target.GetEffectiveScale and UIParent.GetEffectiveScale and target:GetEffectiveScale()
  local base = scale and UIParent:GetEffectiveScale()
  local factor = (type(scale) == "number" and type(base) == "number" and base > 0) and scale / base or 1
  y = y * factor -- the tooltip's units, not the window's (UI.SetScale)
  local gap = mode == "row" and 8 or 66
  if mode == "row" then
    -- a row at the window's right edge (the chat's online list): the tooltip on its left
    if left * factor >= TOOLTIP_ROOM then
      frame:SetPoint("TOPRIGHT", target, "TOPLEFT", -8, y)
    else
      frame:SetPoint("TOPLEFT", target, "TOPRIGHT", 8, y)
    end
  elseif screen - right * factor >= TOOLTIP_ROOM + gap then
    frame:SetPoint("TOPLEFT", target, "TOPRIGHT", gap, y)
  else
    frame:SetPoint("TOPRIGHT", target, "TOPLEFT", -8, y)
  end
end

local function Hex(c) return ("|cff%02x%02x%02x"):format(c[1] * 255, c[2] * 255, c[3] * 255) end

-- Tooltip for a roster member (owner frame given); hint replaces the default click hint
-- Olympus Guild: a member name in one comparable word (lowercase, no spaces)
local function OlySquash(name)
  if type(name) ~= "string" then return nil end
  return name:lower():gsub("%s+", "")
end

function UI.MemberTooltip(owner, m, hint)
  local L, SEP = ns.L, ns.L.SEP
  -- the click on this member also picks them in Blizzard's list, for their notes (UI/Notes.lua)
  if UI.Notes then UI.Notes.HoverMember(owner, m, hint) end
  local frame = Tip()
  frame.showing = true
  GameTooltip:Hide()
  frame.showing = false
  local card = NewCard(frame)

  -- the name, then race, class and talent tree as icons before "Stufe 60 Priesterin · Offizier" (the tree only as its icon)
  card:Line(card:Text(W.ClassName(m.name, m.classFile), "GameTooltipHeaderText"))
  local icons, who = {}, { L.LEVEL_CLASS:format(m.level or 0, m.className or "") }
  local race = UI.RaceInfo and UI.RaceInfo(m)
  if race and (race.icon or race.atlas) then icons[#icons + 1] = card:Icon(race.icon, 16, race.atlas) end
  local coords = rawget(_G, "CLASS_ICON_TCOORDS")
  local c = m.classFile and coords and coords[m.classFile]
  if c then
    local icon = card:Icon("Interface\\TargetingFrame\\UI-Classes-Circles", 16)
    icon:SetTexCoord(c[1], c[2], c[3], c[4])
    icons[#icons + 1] = icon
  end
  local spec = UI.TalentSpec(m)
  if spec and spec.icon then icons[#icons + 1] = card:Icon(spec.icon, 16) end
  if m.rank and m.rank ~= "" then who[#who + 1] = m.rank end
  card:Line(card:Text(table.concat(who, SEP), "GameTooltipText", TipInk("muted")), nil, { icons = icons, gap = 4, wrap = true })
  -- online and where, or when last seen
  local status
  if m.online then
    status = "|cff4ce64c" .. L.ONLINE .. "|r" .. ((m.zone and m.zone ~= "") and (Hex(TipInk("muted")) .. SEP .. "|r" .. m.zone) or "")
  else
    status = Hex(TipInk("muted")) .. L.LAST_ONLINE .. "|r  " .. ns.Roster.LastOnlineText(m)
  end
  card:Line(card:Text(status), nil, { gap = 4 })
  -- a twink names its main (Family.Mains, kept with the activity scores: no family work per hover)
  local mainKey = m.key and ns.GameActivity.MainOf(m.key)
  local main = mainKey and ns.Roster.Find(mainKey)
  if main then
    card:Line(card:Text("|cff8f8268" .. L.TWINK_OF:format(W.ClassName(main.name, main.classFile) .. "|cff8f8268")
      .. "|r"), nil, { gap = 2 })
  end

  -- the facts, each only with a value
  local facts = {}
  local since = ns.Roster.TenureText(m, true)
  if since then facts[#facts + 1] = { L.MEMBER_SINCE, since } end
  local guildy = UI.GuildyVersionText and UI.GuildyVersionText(m)
  if guildy then facts[#facts + 1] = { L.COL_GUILDY, guildy } end
  do -- Olympus Guild: our marks, only for members our own client knows
    local om = rawget(_G, "OlympusMytikas")
    if type(om) == "table" then
      local mine = OlySquash(m.name)
      local okKos, kosList = pcall(om.KosList)
      if okKos and type(kosList) == "table" and mine then
        for _, e in ipairs(kosList) do
          if type(e) == "table" and OlySquash(e.name) == mine then
            facts[#facts + 1] = { "Olympus Mytikas", "on the Kill on Sight board" }
            break
          end
        end
      end
      local sorted = type(om.BigBook) == "table" and om.BigBook.Sorted or nil
      local okBook, records = pcall(sorted)
      if okBook and type(records) == "table" and mine then
        local n = 0
        for _, r in ipairs(records) do
          if type(r) == "table" and OlySquash(r.name) == mine then n = n + 1 end
        end
        if n > 0 then facts[#facts + 1] = { "Olympus Mytikas", n .. " page(s) in the Big Book of Dickheads" } end
      end
    end
  end
  if m.note and m.note ~= "" then facts[#facts + 1] = { L.NOTE, m.note } end
  if m.officerNote and m.officerNote ~= "" and ns.Roster.Can().viewOfficer then
    facts[#facts + 1] = { L.OFFICER_NOTE, m.officerNote }
  end
  local mine = ns.MyNotes.Get(ns.DB(), m.key)
  if mine then facts[#facts + 1] = { L.MY_NOTE, mine } end
  if #facts > 0 then
    card:Rule()
    for _, fact in ipairs(facts) do card:Fact(fact[1], fact[2]) end
  end

  local record = ns.TradeSkill.Record(m)
  if record and next(record.profs or {}) then
    card:Rule()
    card:Line(card:Text(L.PROFESSIONS, "GameTooltipText", TipInk("heading")))
    for _, skillLine in ipairs(ns.Professions.ORDER) do
      local prof = record.profs[skillLine]
      if prof then
        local tag = UI.SpecTag(prof)
        local full = type(prof.rank) == "number" and type(prof.max) == "number" and prof.rank >= prof.max
        card:Line(card:Text(ns.TradeSkill.Name(skillLine) .. (tag and ("  " .. Hex(TipInk("soft")) .. tag .. "|r") or "")),
          card:Text(UI.ProfLevel(prof), "GameTooltipText", full and TipInk("heading") or TipInk("muted")),
          { icons = { card:Icon(ns.Professions.ICONS[skillLine], 16) }, gap = 5 })
      end
    end
  end

  local cooldowns, readAt = UI.CooldownsOf(m)
  if cooldowns and #cooldowns > 0 then
    card:Line(card:Text(L.COOLDOWNS, "GameTooltipText", TipInk("heading")),
      card:Text(UI.CooldownAge(readAt) or "", "GameTooltipTextSmall", TipInk("soft")), { gap = 10 })
    for _, entry in ipairs(cooldowns) do
      local left = UI.CooldownLeft(entry)
      card:Line(card:Text(ns.TradeSkill.RecipeName(entry.spell) or ("#" .. entry.spell)),
        card:Text(entry.left > 0 and ("|cffff9a5a" .. left .. "|r") or left), { gap = 3 })
    end
  end

  card:Rule()
  card:Line(card:Text(hint or L.MEMBER_CLICK_HINT, "GameTooltipTextSmall", TipInk("soft")), nil, { wrap = true })
  card:Layout()
  frame.owner = owner
  Place(frame, owner)
  frame:Show()
end

-- Guild invite: Blizzard's invite dialog (UI/Commands.lua) with the unguilded target filled in and
-- recent whisperers as suggestions

local function TargetSuggestion()
  if not UnitExists("target") or not UnitIsPlayer("target") or UnitIsUnit("target", "player") then return nil end
  if GetGuildInfo("target") then return nil end
  local name = (rawget(_G, "GetUnitName") and GetUnitName("target", true)) or UnitName("target")
  if ns.IsSecret(name) then return nil end -- names in instances can be secret
  return name
end

function UI.InviteAction()
  local L = ns.L
  local target = TargetSuggestion()
  local suggestions = {}
  if target then suggestions[#suggestions + 1] = { label = L.INVITE_TARGET:format(ns.Names.Normalize(target)), value = target } end
  for _, w in ipairs(ns.Chat.RecentWhispers()) do
    if #suggestions < 5 and not (target and ns.Names.Same(w.full, target)) then
      suggestions[#suggestions + 1] = { label = L.INVITE_WHISPERED:format(w.name), value = w.full }
    end
  end
  return UI.Action.InviteWith(target, suggestions)
end