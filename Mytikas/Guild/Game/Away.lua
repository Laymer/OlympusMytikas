-- What happened while the player was away (Core/Away.lua), shown once after a login: who joined, left or
-- changed rank, the guild news and the bank's movements since the last logout. In a window (UI/Away.lua,
-- the default) or as a chat line, or not at all (settings.awayMode, Options, General). /guildy away opens
-- the window at any time; /guildy away test shows the last 48 hours, whenever the last visit was.
local _, ns = ...

local GameAway = {}
ns.GameAway = GameAway

-- When after the login: the guild event log comes from the server within seconds, but loot, level 60s,
-- legacy challenges and the bank come from other Guildy users, after the own summary (10-20 s after the
-- login, Game/Sync.lua) and their answers at under one message a second. So the first look is after FIRST
-- seconds, and the summary waits until no news or bank data arrived for QUIET seconds, LATEST at the most.
-- What arrives later still redraws the open window (UI/Away.lua).
GameAway.FIRST, GameAway.QUIET, GameAway.LATEST, GameAway.STEP = 30, 15, 120, 5
GameAway.TEST_HOURS = 48
GameAway.COMBAT_WAIT = 5 -- seconds between looks while in combat (the window waits for the fight's end)

-- The summary since `since` from what Guildy knows now
function GameAway.Summary(since)
  local guild = ns.GuildData()
  local lines = ns.UI.EventLines and ns.UI.EventLines() or {}
  local news = ns.News.Sorted(ns.GameNews.Fresh() or {})
  local rows = guild and type(guild.bank) == "table" and ns.Bank.Ledger(ns.Bank.Get(guild), { since = since }) or {}
  return ns.Away.Summary(since, lines, news, rows)
end

-- The chat line, nil when nothing happened
function GameAway.Text(summary, since, now)
  if not summary.any then return nil end
  local parts = ns.Away.Parts(summary, ns.L, ns.UI.BankMoney)
  local ago = ns.Roster.LastOnlineText({ online = false, daysOffline = math.max(0, now - since) / 86400 })
  return ns.L.AWAY_SUMMARY:format(ago, table.concat(parts, ", "))
end

local function ShowWindow(summary, since, test)
  if InCombatLockdown() then
    C_Timer.After(GameAway.COMBAT_WAIT, function() ns.SafeCall(ShowWindow, summary, since, test) end)
    return
  end
  ns.UI.ShowAway(summary, since, test)
end

-- how: nil after the login (as the option says, once per logout), "open" (/guildy away: the window
-- since the last visit, whatever the option) or "test" (/guildy away test: the window for the last 48 hours)
function GameAway.Report(how)
  if not IsInGuild() then return end
  local settings, now = ns.Settings(), ns.Now()
  if how == "test" then
    local since = now - GameAway.TEST_HOURS * 3600
    ShowWindow(GameAway.Summary(since), since, true)
    return
  end
  local since = ns.Chat.SeenMark()
  local mode = ns.Away.Mode(settings)
  if not how and (mode == "off" or not ns.Away.Due(since, now, settings.awaySaid)) then return end
  if type(since) ~= "number" then
    ns.Print(ns.L.AWAY_UNKNOWN)
    return
  end
  if not how then settings.awaySaid = since end
  local summary = GameAway.Summary(since)
  if how == "open" or mode == "window" then
    -- after the login only when something happened; asked for, also to say that nothing did
    if summary.any or how == "open" then ShowWindow(summary, since, false) end
    return
  end
  local text = GameAway.Text(summary, since, now)
  if text then ns.Print(text) end
end

local lastData = 0 -- GetTime() of the last news or bank data that arrived
ns.On("NEWS", function() lastData = GetTime() end)
ns.On("BANK", function() lastData = GetTime() end)

-- Whether the sharing after the login has settled: waited is how long since the login
function GameAway.Settled(waited, sinceData)
  return waited >= GameAway.LATEST or (waited >= GameAway.FIRST and sinceData >= GameAway.QUIET)
end

function GameAway.Start()
  local started = GetTime()
  -- (looks are counted too: a clock that stands still, as in tests/wow.lua, still ends at LATEST)
  local looks = 0
  local function Look()
    looks = looks + 1
    local now = GetTime()
    local waited = math.max(now - started, GameAway.FIRST + (looks - 1) * GameAway.STEP)
    if GameAway.Settled(waited, now - lastData) then
      ns.SafeCall(GameAway.Report)
    else
      C_Timer.After(GameAway.STEP, Look)
    end
  end
  C_Timer.After(GameAway.FIRST, Look)
end
