-- Startup and event wiring (loaded last).
local _, ns = ...

local frame = ns.CreateFrame("Frame")
local scanTimer

local function ScheduleTradeScan()
  ns.TradeSkill.events = (ns.TradeSkill.events or 0) + 1
  -- at most 0.5 s after the first event: a stream of updates must not postpone the scan forever
  if scanTimer then return end
  scanTimer = C_Timer.NewTimer(0.5, function()
    scanTimer = nil
    ns.SafeCall(ns.TradeSkill.ScanOpen)
  end)
end

local function OnGuildChat(kind, text, sender, ...)
  local guid = select(10, ...)
  ns.Chat.OnGuildMessage(kind, text, sender, guid)
  if kind == "guild" then ns.GameEvents.OnGuildLine(text) end
  ns.TradeSkill.OnChatMessage(text, sender, guid)
end

local HANDLERS = {
  ADDON_LOADED = function(name)
    if name == ns.ADDON then
      GuildyDB = ns.Store.Init(rawget(_G, "GuildyDB"))
      -- a /guildy shots all cut off by a crash or a logout: language and size back, before they apply
      if ns.ShotRun.Recover(GuildyDB, ns.Now()) then
        C_Timer.After(5, function() ns.Print("shots: the run over all languages was cut off, language and size are back") end)
      end
      -- the language chosen in the options, else the client's (Locales/Locales.lua)
      ns.Locale.Apply(ns.Locale.Resolve(GuildyDB.settings.language, GetLocale()))
      ns.Chat.InitSeen(GuildyDB.settings, ns.Now())
      ns.Perf.Enable(GuildyDB.settings.perf) -- /guildy perf on: measuring from the login on
      -- Olympus Guild: our addon's saved variables are read by now - take its dark mode, and
      -- follow its theme toggle live (our addon calls OnThemeChanged; we re-apply before it)
      if ns.Widgets and ns.Widgets.OlyApplyTheme then pcall(ns.Widgets.OlyApplyTheme) end
      do
        local om = rawget(_G, "OlympusMytikas")
        local w = type(om) == "table" and om.Widgets or nil
        if w and not w.OlyHooked then
          w.OlyHooked = true
          local prev = om.OnThemeChanged
          if type(prev) == "function" then
            om.OnThemeChanged = function(...)
              pcall(w.OlyApplyTheme)
              return prev(...)
            end
          end
        end
      end
    end
  end,
  TRADE_SKILL_CLOSE = function() ns.TradeSkill.OnClose() end,
  PLAYER_LOGIN = function()
    if rawget(_G, "SetItemRef") then
      hooksecurefunc("SetItemRef", function(link) ns.SafeCall(ns.TradeSkill.OnLinkClicked, link) end)
    end
    ns.WatchOtherAsks() -- who else asks the server, named by /guildy throttle (Core/Runtime.lua)
    ns.Harvest.RestoreSound() -- a run cut off by /reload or a crash left the sound effects off
    ns.GameBlacklist.HookTooltip()
    ns.GameBlacklist.HookMenu()
    ns.UI.HookMemberMenu()
    ns.Sync.Register()
    ns.Roster.Request(true)
    C_Timer.After(3, function() ns.SafeCall(ns.TradeSkill.ScanSkills) end)
    -- the client's language: tools/bnet-sync asks the profile API in it
    GuildyDB.clientLocale = ns.Try(rawget(_G, "GetLocale"))
    C_Timer.After(6, function() ns.SafeCall(ns.GameCooldowns.Read) end)
    C_Timer.After(8, function() ns.SafeCall(ns.TradeSkill.InferAll) end)
    C_Timer.After(12, function() ns.SafeCall(ns.TradeSkill.RememberNames) end)
    C_Timer.After(15, function() ns.SafeCall(ns.TradeSkill.SearchNames) end)
    ns.Sync.Start()
    ns.GameStats.Start()
    ns.GameDing.Start()
    ns.GameEvents.Start()
    ns.GameAway.Start()
    C_Timer.After(9, function() ns.SafeCall(ns.GameGear.Start) end)
    -- items, stats and the index of the guild upgrades in before the character page is opened
    C_Timer.After(ns.GameGear.WARM_DELAY, function() ns.SafeCall(ns.GameGear.WarmUp) end)
    ns.UI.ResumeShots() -- /guildy shots all goes on after its reload
  end,
  PLAYER_ENTERING_WORLD = function() ns.Creator.HookTooltip() end,
  PLAYER_LOGOUT = function()
    ns.Chat.OnLogout(ns.Settings(), ns.Now())
    ns.GameStats.UpdateOwn()
  end,
  PLAYER_LEVEL_UP = function(level) ns.GameDing.OnLevelUp(level) end,
  GET_ITEM_INFO_RECEIVED = function(itemID, success)
    ns.GameGear.OnItemInfo(itemID, success, "GET_ITEM_INFO_RECEIVED")
    ns.GameNews.OnItemInfo(itemID, success)
  end,
  -- the answer to C_Item.RequestLoadItemDataByID: it fires no GET_ITEM_INFO_RECEIVED
  ITEM_DATA_LOAD_RESULT = function(itemID, success)
    ns.GameGear.OnItemInfo(itemID, success, "ITEM_DATA_LOAD_RESULT")
    ns.GameNews.OnItemInfo(itemID, success)
  end,
  PLAYER_TARGET_CHANGED = function()
    ns.GameStats.TryUnit("target")
    ns.GameBlacklist.OnUnit("target", "seen")
  end,
  -- the guild's blacklist (Game/Blacklist.lua): a listed player shows up or deals with the player
  NAME_PLATE_UNIT_ADDED = function(unit) ns.GameBlacklist.OnUnit(unit, "seen") end,
  GROUP_ROSTER_UPDATE = function() ns.GameBlacklist.OnGroup() end,
  PARTY_INVITE_REQUEST = function(name) ns.GameBlacklist.OnName(name, "invite") end,
  TRADE_SHOW = function() ns.GameBlacklist.OnUnit("NPC", "trade") end,
  PLAYER_EQUIPMENT_CHANGED = function() ns.GameStats.OnEquipmentChanged() end,
  CHARACTER_POINTS_CHANGED = function() ns.GameTalents.OnPointsChanged() end,
  TRAIT_CONFIG_UPDATED = function() ns.GameTalents.OnPointsChanged() end, -- WoW Forever's trait talents
  TRAIT_CONFIG_LIST_UPDATED = function() ns.GameTalents.OnPointsChanged() end, -- the config is ready
  UPDATE_MOUSEOVER_UNIT = function()
    ns.GameStats.TryUnit("mouseover")
    ns.GameBlacklist.OnUnit("mouseover", "seen")
  end,
  INSPECT_ACHIEVEMENT_READY = function(guid) ns.GameStats.OnComparisonReady(guid) end,
  INSPECT_READY = function(guid) ns.GameStats.OnInspectReady(guid) end,
  INSPECT_HONOR_UPDATE = function() ns.GameStats.OnInspectHonor() end,
  -- Forever's PvP rank is the renown level of the rank points faction (Game/Stats.lua)
  MAJOR_FACTION_RENOWN_LEVEL_CHANGED = function(factionID) if factionID == 2800 then ns.GameStats.OnPvpRankChanged() end end,
  PLAYER_PVP_RANK_CHANGED = function(unit) if unit == nil or unit == "player" then ns.GameStats.OnPvpRankChanged() end end,
  PLAYER_GUILD_UPDATE = function()
    ns.Roster.Request(true)
    ns.Fire("GUILD")
    -- the guild name can arrive a moment later
    C_Timer.After(2, function() ns.Fire("GUILD") end)
  end,
  GUILD_ROSTER_UPDATE = function()
    ns.Perf.Mark("roster update from the game")
    ns.Roster.ScheduleScan()
  end,
  GUILD_EVENT_LOG_UPDATE = function()
    ns.Roster.ScheduleScan()
    ns.Fire("INFO")
  end,
  GUILD_MOTD = function(text)
    ns.Roster.NoteMotd(text)
    ns.Fire("INFO")
  end,
  GUILD_RANKS_UPDATE = function() ns.Fire("INFO") end,
  GUILD_PREFERRED_PLAY_SETTINGS_UPDATED = function() ns.Fire("INFO") end,
  CHAT_MSG_GUILD = function(text, sender, ...) OnGuildChat("guild", text, sender, ...) end,
  CHAT_MSG_OFFICER = function(text, sender, ...) OnGuildChat("officer", text, sender, ...) end,
  CHAT_MSG_SYSTEM = function(text) ns.Chat.OnSystemMessage(text) end,
  CHAT_MSG_WHISPER = function(text, sender, ...)
    ns.GameBlacklist.OnName(sender, "whisper")
    ns.Chat.OnWhisper(sender)
    ns.TradeSkill.OnChatMessage(text, sender, select(10, ...))
  end,
  CHAT_MSG_CHANNEL = function(text, sender, ...) ns.TradeSkill.OnChatMessage(text, sender, select(10, ...)) end,
  CHAT_MSG_SAY = function(text, sender, ...) ns.TradeSkill.OnChatMessage(text, sender, select(10, ...)) end,
  CHAT_MSG_PARTY = function(text, sender, ...) ns.TradeSkill.OnChatMessage(text, sender, select(10, ...)) end,
  CHAT_MSG_ADDON = function(...) ns.Sync.OnAddonMessage(...) end,
  -- the guild news (Game/News.lua): loot of guild members, legacy challenges completed while playing
  CHAT_MSG_LOOT = function(text) ns.GameNews.OnLoot(text) end,
  UI_ERROR_MESSAGE = function(errorType, message) ns.OnUiError(errorType, message) end,
  ACHIEVEMENT_EARNED = function(id) ns.GameNews.OnAchievement(id) end,
  -- "Interface action failed because of an AddOn": which addon and which function (shown by /guildy sync)
  ADDON_ACTION_BLOCKED = function(addon, func) ns.Sync.OnBlocked("blocked", addon, func) end,
  ADDON_ACTION_FORBIDDEN = function(addon, func) ns.Sync.OnBlocked("forbidden", addon, func) end,
  -- the guild bank answers only while its window is open at a banker (Game/Bank.lua)
  PLAYER_INTERACTION_MANAGER_FRAME_SHOW = function(kind) ns.GameBank.OnInteraction(kind, true) end,
  PLAYER_INTERACTION_MANAGER_FRAME_HIDE = function(kind) ns.GameBank.OnInteraction(kind, false) end,
  GUILDBANKFRAME_OPENED = function() ns.GameBank.OnOpened() end,
  GUILDBANKFRAME_CLOSED = function() ns.GameBank.OnClosed() end,
  GUILDBANK_UPDATE_TABS = function() ns.GameBank.OnTabsChanged() end,
  GUILDBANKLOG_UPDATE = function() ns.GameBank.OnChanged() end,
  GUILDBANKBAGSLOTS_CHANGED = function() ns.GameBank.OnSlotsChanged() end,
  GUILDBANK_UPDATE_MONEY = function() ns.GameBank.OnMoneyChanged() end,
  GUILDBANK_UPDATE_WITHDRAWMONEY = function() ns.GameBank.OnChanged() end,
  GUILDBANK_UPDATE_TEXT = function() ns.GameBank.OnChanged() end,
  CLUB_MESSAGE_ADDED = function(clubId, streamId)
    if not ns.Communities.OnMessageAdded(clubId, streamId) then ns.Fire("CHAT") end
  end,
  CLUB_ADDED = function() ns.Communities.Changed() end,
  CLUB_REMOVED = function() ns.Communities.Changed() end,
  CLUB_UPDATED = function() ns.Communities.Changed() end,
  CLUB_FAVORITES_UPDATED = function() ns.Communities.Changed() end,
  CLUB_STREAMS_LOADED = function() ns.Communities.Changed() end,
  CLUB_STREAM_ADDED = function() ns.Communities.Changed() end,
  CLUB_STREAM_REMOVED = function() ns.Communities.Changed() end,
  CLUB_STREAM_UPDATED = function() ns.Communities.Changed() end,
  CLUB_MEMBER_ADDED = function() ns.Communities.Changed() end,
  CLUB_MEMBER_REMOVED = function() ns.Communities.Changed() end,
  CLUB_MEMBER_UPDATED = function() ns.Communities.Changed() end,
  CLUB_MEMBER_PRESENCE_UPDATED = function() ns.Communities.Changed() end,
  CLUB_INVITATIONS_RECEIVED_FOR_SELF = function() ns.Communities.Changed() end,
  CLUB_INVITATION_ADDED_FOR_SELF = function() ns.Communities.Changed() end,
  CLUB_INVITATION_REMOVED_FOR_SELF = function() ns.Communities.Changed() end,
  CLUB_MESSAGE_HISTORY_RECEIVED = function(clubId, streamId)
    ns.Chat.OnHistoryReceived(clubId, streamId)
    ns.Fire("CHAT")
  end,
  -- the guild's calendar events (Game/Events.lua)
  CALENDAR_UPDATE_GUILD_EVENTS = function() ns.GameEvents.OnGuildEvents() end,
  CALENDAR_UPDATE_EVENT_LIST = function() ns.GameEvents.OnGuildEvents() end,
  CALENDAR_OPEN_EVENT = function(calendarType) ns.GameEvents.OnOpenEvent(calendarType) end,
  CALENDAR_UPDATE_INVITE_LIST = function() ns.GameEvents.OnEventChanged() end,
  CALENDAR_NEW_EVENT = function() ns.GameEvents.CheckCreated() end,
  CALENDAR_ACTION_PENDING = function() ns.GameEvents.CheckCreated() end,
  CALENDAR_UPDATE_EVENT = function() ns.GameEvents.OnEventChanged() end,
  CALENDAR_UPDATE_ERROR = function(message) ns.GameEvents.OnError(message) end,
  CALENDAR_UPDATE_ERROR_WITH_COUNT = function(message, count) ns.GameEvents.OnError(message, count) end,
  CALENDAR_UPDATE_ERROR_WITH_PLAYER_NAME = function(message, name) ns.GameEvents.OnError(message, name) end,
  TRADE_SKILL_SHOW = ScheduleTradeScan,
  TRADE_SKILL_LIST_UPDATE = ScheduleTradeScan,
  CRAFT_SHOW = ScheduleTradeScan,
  CRAFT_UPDATE = ScheduleTradeScan,
  SKILL_LINES_CHANGED = function() C_Timer.After(1, function() ns.SafeCall(ns.TradeSkill.ScanSkills) end) end,
  -- a specialization is a spell: learning one changes no skill line. Forever's client knows only the
  -- second name (seen 2026-11-23: a specialization learned showed up nowhere until the next skill-up)
  LEARNED_SPELL_IN_TAB = function() C_Timer.After(1, function() ns.SafeCall(ns.TradeSkill.ScanSkills) end) end,
  LEARNED_SPELL_IN_SKILL_LINE = function() C_Timer.After(1, function() ns.SafeCall(ns.TradeSkill.ScanSkills) end) end,
  SPELL_UPDATE_COOLDOWN = function() ns.GameCooldowns.Schedule() end,
  BAG_UPDATE_COOLDOWN = function() ns.GameCooldowns.Schedule() end,
}

frame:SetScript("OnEvent", function(_, event, ...)
  local handler = HANDLERS[event]
  if not handler then return end
  -- chat events: skip messages whose text, sender or guid are secret (instances, encounters)
  if event:find("^CHAT_MSG_") and ns.AnySecret(select(1, ...), select(2, ...), select(4, ...), select(12, ...)) then
    return
  end
  ns.Perf.Call("event", event, ns.SafeCall, handler, ...)
end)

-- frames slower than Perf.HITCH_MS, whatever spent the time (/guildy perf "hitch" lines)
do
  local watch = ns.CreateFrame("Frame")
  watch:SetScript("OnUpdate", function(_, elapsed) if ns.Perf.on then ns.Perf.Frame((elapsed or 0) * 1000) end end)
end

-- Work that runs from timers, outside the events above (/guildy perf)
ns.Perf.Wrap(ns.Roster, "Scan", "scan", "roster")
ns.Perf.Wrap(ns.TradeSkill, "ScanOpen", "scan", "profession window")
ns.Perf.Wrap(ns.TradeSkill, "ScanSkills", "scan", "own skills")
ns.Perf.Wrap(ns.GameStats, "UpdateOwn", "scan", "own statistics")
ns.Perf.Wrap(ns.GameBank, "Read", "scan", "guild bank")
ns.Perf.Wrap(ns.Chat, "History", "read", "chat history")
ns.Perf.Wrap(ns.UI, "MemberTooltip", "tooltip", "member")

-- /guildy perf: on | off | reset | copy, without a word the report
local function PerfCommand(word)
  local Perf = ns.Perf
  if word == "on" or word == "off" then
    ns.Settings().perf = (word == "on") or nil
    Perf.Enable(word == "on")
    if word == "on" then Perf.Reset() end
    ns.Print("perf " .. word .. (word == "on" and ": use Olympus Guild as usual, then /guildy perf" or ""))
    return
  end
  if word == "reset" then
    Perf.Reset()
    ns.Print("perf reset")
    return
  end
  if not Perf.on then
    ns.Print("perf is off. /guildy perf on starts measuring (it stays on over /reload and logins).")
    return
  end
  local online, total = ns.Roster.Counts()
  local memory = ""
  local update, usage = rawget(_G, "UpdateAddOnMemoryUsage"), rawget(_G, "GetAddOnMemoryUsage")
  if update and usage then
    update()
    memory = (" · %.1f MB"):format((ns.Try(usage, ns.ADDON) or 0) / 1024)
  end
  local context = ("Olympus Guild %s · %d members, %d online%s"):format(ns.Version(), total, online, memory)
  local lines = Perf.Lines(context, word == "copy" and 40 or 15)
  GuildyDB.perfReport = lines -- also in the SavedVariables after /reload
  if word == "copy" then
    ns.UI.CopyText(table.concat(lines, "\n"))
  else
    for _, line in ipairs(lines) do ns.Print(line) end
  end
end
for event in pairs(HANDLERS) do
  pcall(frame.RegisterEvent, frame, event) -- some events may not exist on this client
end

-- Olympus Guild keeps Guildy's own /guildy command and every /guildy subcommand unchanged
SLASH_GUILDY1 = "/guildy"
SlashCmdList.GUILDY = function(msg)
  local raw = (msg or ""):match("^%s*(.-)%s*$")
  msg = raw:lower()
  if msg:match("^probelater") then
    -- same as probe, but from a timer (no key press behind it)
    local args = raw:sub(11)
    ns.Print("probelater: opening in 2 seconds ...")
    C_Timer.After(2, function() ns.TradeSkill.Probe(args) end)
  elseif msg:match("^probe") then
    ns.TradeSkill.Probe(raw:sub(6))
  elseif msg == "bl" or msg:match("^bl ") then
    ns.UI.BlacklistAdd(ns.Names.Trim(raw:sub(3)))
  elseif msg == "shots backdrop" then
    ns.UI.ToggleShotBackdrop()
  elseif msg == "shots anon" then
    ns.UI.ToggleShotNames()
  elseif msg == "shots all" then
    ns.UI.TakeAllShots()
  elseif msg == "shots bank" then
    ns.UI.TakeBankShots()
  elseif msg == "shots stop" then
    ns.UI.StopShots()
  elseif msg == "shots" then
    ns.UI.TakeShots()
  elseif msg == "cpu" then
    ns.CpuProbe.Run()
  elseif msg:match("^perf") then
    PerfCommand(msg:match("^perf%s+(%a+)"))
  elseif msg:match("^rights") then
    ns.Roster.DebugRights(raw:sub(8))
  elseif msg == "chatdebug" then
    for _, line in ipairs(ns.Chat.Debug("guild")) do ns.Print(line) end
    local view = ns.UI.TabView("chat")
    if view and view.Messages then
      local m = view.Messages
      ns.Print("frame lines " .. tostring(m.GetNumMessages and m:GetNumMessages()) .. " offset "
        .. tostring(m.GetScrollOffset and m:GetScrollOffset()) .. " max " .. tostring(m.GetMaxScrollRange and m:GetMaxScrollRange()))
      local ok, err = pcall(view.RenderChat, view)
      ns.Print("render ok " .. tostring(ok) .. " " .. tostring(err))
    end
  elseif msg:match("^stress") then
    ns.Stress.Toggle(msg:match("^stress%s+(%d+)"))
  elseif msg == "holes" then
    ns.UI.PrintHoles()
  elseif msg == "biglist" then
    ns.UI.Notes.ToggleBigTest()
  elseif msg == "notedebug" then
    for _, line in ipairs(ns.UI.Notes.Debug()) do ns.Print(line) end
  elseif msg == "communitydebug" then
    for _, line in ipairs(ns.Communities.Debug()) do ns.Print(line) end
  elseif msg == "statdebug" then
    ns.GameStats.debug = not ns.GameStats.debug
    ns.Print("statdebug " .. (ns.GameStats.debug and "on" or "off"))
  elseif msg:match("^modeltest") then
    ns.GearProbe.ModelTest(raw:sub(10))
  elseif msg == "talentprobe" then
    ns.GameTalents.Probe()
  elseif msg == "craftprobe" then
    ns.GearProbe.CraftProbe()
  elseif msg:match("^upgradeprobe") then
    ns.GameGear.UpgradeProbe(raw:sub(13))
  elseif msg:match("^gearshow") then
    ns.GameGear.Show(raw:sub(9))
  elseif msg:match("^statshow") then
    ns.GameStats.Show(raw:sub(10))
  elseif msg == "scanreset" then
    ns.Harvest.ResetMarks()
  elseif msg == "statreset" then
    ns.GameStats.ResetWaits()
  elseif msg == "bank reset" then
    -- forgets what was read of the bank on this account (it comes back from the next reading or from the guild)
    local guild = ns.GuildData()
    if guild then guild.bank = nil end
    ns.GameBank.OnClosed()
    ns.Fire("BANK")
    ns.Print("bank: stored data removed")
  elseif msg == "sync" then
    ns.Sync.ToggleDebug()
  elseif msg == "throttle" then
    -- the server's last "too fast" messages and what Guildy asked before each (Core/Asks.lua)
    for _, line in ipairs(ns.Asks.Lines(ns.asks or ns.Asks.New())) do ns.Print(line) end
  elseif msg == "bank" then
    ns.GameBank.OnOpened() -- typed at the banker: start reading now, whatever the events did
    ns.GameBank.OnChanged()
    ns.GameBank.AskAgain()
    for _, line in ipairs(ns.GameBank.Debug()) do ns.Print(line) end
  elseif msg == "events glow" then
    ns.GameEvents.TestGlow()
  elseif msg == "events" then
    for _, line in ipairs(ns.GameEvents.Debug()) do ns.Print(line) end
  elseif msg == "ding" then
    ns.GameDing.Test()
  elseif msg == "away test" then
    ns.GameAway.Report("test")
  elseif msg == "away" then
    ns.GameAway.Report("open")
  elseif msg == "activity" then
    ns.Print(ns.GameActivity.Report())
  elseif msg == "statmouse" then
    ns.GameStats.ToggleMouseover()
  elseif msg == "statdump" then
    -- every statistic of this character into GuildyDB.statDump (read from SavedVariables after /reload)
    local dump, count = {}, 0
    local list = ns.Try(rawget(_G, "GetStatisticsCategoryList")) or {}
    for _, categoryID in ipairs(list) do
      local name, parent = ns.Try(rawget(_G, "GetCategoryInfo"), categoryID)
      local entry = { id = categoryID, name = name, parent = parent, stats = {} }
      for i = 1, ns.Try(rawget(_G, "GetCategoryNumAchievements"), categoryID) or 0 do
        local quantity, skip, statID = ns.Try(rawget(_G, "GetStatistic"), categoryID, i)
        if statID then
          local _, statName = ns.Try(rawget(_G, "GetAchievementInfo"), statID)
          entry.stats[#entry.stats + 1] = { id = statID, name = statName, value = quantity, skip = skip }
          count = count + 1
        end
      end
      dump[#dump + 1] = entry
    end
    GuildyDB.statDump = dump
    ns.Print(("statdump: %d categories, %d statistics stored. /reload to write them to disk."):format(#dump, count))
  elseif msg == "cd" then
    ns.GameCooldowns.Debug()
  elseif msg == "spec" then
    ns.TradeSkill.SpecDebug()
  elseif msg == "profdump" then
    ns.TradeSkill.ProfDump()
  elseif msg == "debug" then
    ns.TradeSkill.Debug()
  elseif msg == "sync" then
    ns.Sync.SendSummary()
    ns.Print(ns.L.SYNC_SENT)
  else
    ns.UI.Toggle()
  end
end
