-- How active the guild is: an activity score 0-100 per player from the game's statistics (Core/Stats.lua)
-- and from the days a member was seen online, the guild's pulse as their average, and the totals of the
-- month. Pure: takes and returns tables, the time and the date function are passed in.
--   member.seen = { [day] = true }      -- days (Activity.Day) on which this client saw the member online
--   guild.seenSince = day               -- the day this client began to count
--   guild.pulse = { ["2026-11"] = 74 }  -- the pulse last computed in each month
-- The score has two parts (Activity.MAX): presence (days online a week) and playing, one pot for
-- everything a player does: kills, honorable kills, quests, dungeon runs, dungeon bosses, raid bosses and
-- battlegrounds. Each is worth units (Activity.UNITS) so that the same play time brings about the same
-- units, and the units are bent by a saturating curve: a player reaches the top by questing alone, by
-- dungeons, by raiding or by PvP. A player without a current reading has no score, never a low one.
local _, ns = ...

local Activity = {}
ns.Activity = Activity

local DAY = 86400

Activity.DAYS_KEPT = 60
Activity.MAX = { presence = 30, playing = 70 }
-- Units of play per event, so that an hour brings about 12 whatever it is spent on: questing (some ten
-- quests and 120 kills), a dungeon run (entered once, its end boss killed, the kills inside), two
-- battlegrounds with some 20 honorable kills. The boss statistics count a dungeon's or raid's end boss
-- only (Stats.DUNGEONS), so a raid boss is a whole raid, worth an evening. Measured on a guild of 99
-- (2026-11): the same weekly play then lands in the same band, solo or in groups.
Activity.UNITS = { quests = 1, kills = 0.02, honorKills = 0.2, dungeons = 3, dungeonBosses = 6, raidBosses = 25,
  battlegrounds = 4 }
-- Units a week that fill 63 % of the playing part: some 15 hours of play. The scale is absolute, in hours a
-- week whatever they are spent on; with full presence 5 h make 50 (Active), 15 h make 75 (Very active),
-- 30 h some 90, and the full 100 come at about 70 h. Without presence (scaled) 15 h make 64, 30 h 87.
Activity.K = 175
Activity.FULL_PRESENCE = 5 -- days a week for the whole presence part
Activity.MIN_SPAN = 3      -- days between snapshot and reading below which there are no rates
Activity.CURRENT_DAYS = 7  -- a reading this young is current whatever the member did since
Activity.MIN_COUNTED = 7   -- days counted before presence is rated at all
Activity.FADE_FROM = 3     -- days since last online from which a score falls off ...
Activity.GONE_DAYS = 30    -- ... down to 0 at this many: who stopped playing is not active
Activity.VAGUE_DAYS = 28   -- a last online this long ago names no day (the game counts months as 30 days)
-- a reading this long before the last logout still counts as taken at it: the roster gives whole hours,
-- and a reading from the Battle.net profile (tools/bnet-sync) carries the time of the last login
Activity.LOGOUT_SLACK = DAY
Activity.PULSES_KEPT = 4

-- weekly counts of a rates table, and the statistic each comes from
local COUNTS = { kills = 107, honorKills = 588, quests = 98, dungeons = 932, battlegrounds = 839,
  raidBosses = "raidBosses", dungeonBosses = "dungeonBosses" }

-- days ----------------------------------------------------------------------------------------------------

-- The day a time lies in. Days are counted from a shift the game layer sets (Activity.SetDayShift: the
-- local time zone, the day changing at 5 in the morning), so an evening that runs past midnight is one
-- day; without it days change at midnight UTC.
local dayShift = 0
function Activity.SetDayShift(seconds)
  dayShift = type(seconds) == "number" and seconds or 0
end

function Activity.Day(ts)
  return math.floor((ts + dayShift) / DAY)
end

-- A time in the middle of a day (for the date of that day)
local function Noon(day)
  return day * DAY + DAY / 2 - dayShift
end
Activity.DayTime = Noon

-- The day a member was last online, from the roster: today when online, nil when the game does not say
-- or says it too vaguely. The game gives whole hours, so the logout was up to an hour earlier: half an
-- hour is taken off, else a logout shortly before the change of day would also mark the day after.
function Activity.LastSeenDay(now, online, daysOffline)
  if online then return Activity.Day(now) end
  if type(daysOffline) ~= "number" or daysOffline >= Activity.VAGUE_DAYS then return nil end
  return Activity.Day(now - daysOffline * DAY - 1800)
end

-- Marks day in member.seen and forgets the days too old to matter; true when it was new
function Activity.MarkSeen(member, day)
  if type(member.seen) ~= "table" then member.seen = {} end
  if member.seen[day] then return false end
  member.seen[day] = true
  for other in pairs(member.seen) do
    if type(other) ~= "number" or other <= day - Activity.DAYS_KEPT then member.seen[other] = nil end
  end
  return true
end

-- Days from fromDay to toDay marked in any of the seen tables (the characters of one player)
function Activity.SeenCount(seenList, fromDay, toDay)
  local count = 0
  for day = fromDay, toDay do
    for _, seen in ipairs(seenList) do
      if type(seen) == "table" and seen[day] then
        count = count + 1
        break
      end
    end
  end
  return count
end

-- rates ---------------------------------------------------------------------------------------------------

local function Value(values, id)
  return ns.Stats.Value({ v = values }, id, "all") or 0
end

-- The snapshot a window starts at: the first reading of the previous month, else of this month, else the
-- newest older one (a member who has not been read for months)
local function WindowStart(rec, now, date)
  local function Usable(snap)
    return type(snap) == "table" and type(snap.ts) == "number" and type(snap.v) == "table"
      and (rec.ts - snap.ts) / DAY >= Activity.MIN_SPAN and snap or nil
  end
  local this = ns.Stats.MonthKey(now, date)
  local previous = ns.Stats.PreviousMonth(this)
  if rec.months[previous] ~= nil or rec.months[this] ~= nil then
    return Usable(rec.months[previous] or rec.months[this])
  end
  local best
  for _, snap in pairs(rec.months) do
    if Usable(snap) and (not best or snap.ts > best.ts) then best = snap end
  end
  return best
end

-- What a character did per week between the first reading of the previous month (else of this month)
-- and its newest reading: { span = days, fromDay, toDay, kills, honorKills, quests, raidBosses,
-- dungeonBosses, dungeons, battlegrounds, ownDays }. ownDays is the growth of the member's own days
-- counter over the window (not per week), nil when the counter is younger than the window. untilTs
-- stretches the window past the reading (nothing happened after the last logout). nil without a
-- usable snapshot or with less than MIN_SPAN days. A statistic that went down counts as 0.
function Activity.Rates(rec, now, date, untilTs)
  if type(rec) ~= "table" or type(rec.v) ~= "table" or type(rec.ts) ~= "number" or type(rec.months) ~= "table" then
    return nil
  end
  local snap = WindowStart(rec, now, date)
  if not snap then return nil end
  local ends = math.max(rec.ts, untilTs or rec.ts)
  local span = (ends - snap.ts) / DAY
  local rates = { span = span, fromDay = Activity.Day(snap.ts), toDay = Activity.Day(ends) }
  for name, id in pairs(COUNTS) do
    rates[name] = math.max(0, Value(rec.v, id) - Value(snap.v, id)) / (span / 7)
  end
  local days, before = rec.v[ns.Stats.DAYS], snap.v[ns.Stats.DAYS]
  if type(days) == "number" and type(before) == "number" then rates.ownDays = math.max(0, days - before) end
  return rates
end

-- Adds the weekly counts of b into a (the characters of one player); returns a
function Activity.AddRates(a, b)
  for name in pairs(COUNTS) do a[name] = (a[name] or 0) + (b[name] or 0) end
  a.span = math.max(a.span or 0, b.span or 0)
  return a
end

-- Whether a statistics reading still says what the member has done: young enough, or taken at or after
-- the last logout of member m (the roster's last online), since nothing can have changed then
function Activity.IsCurrent(rec, m, now)
  if type(rec) ~= "table" or type(rec.ts) ~= "number" then return false end
  if rec.ts >= now - Activity.CURRENT_DAYS * DAY then return true end
  if m.online or type(m.daysOffline) ~= "number" then return false end
  return rec.ts >= now - m.daysOffline * DAY - Activity.LOGOUT_SLACK
end

-- score ---------------------------------------------------------------------------------------------------

local function Curve(max, x, k)
  return max * (1 - math.exp(-x / k))
end

-- Units of play a week from weekly rates: the total and { [source] = units } for each of Activity.UNITS
function Activity.Units(rates)
  local total, by = 0, {}
  for name, worth in pairs(Activity.UNITS) do
    by[name] = (tonumber(rates[name]) or 0) * worth
    total = total + by[name]
  end
  return total, by
end

-- Score 0-100 and its parts { presence, playing } in points, from weekly rates (of one character or
-- added up over a player's) and the days online a week. Without presence (days not counted long enough)
-- playing is scaled up to 100.
function Activity.Score(rates, presence)
  local max = Activity.MAX
  local parts = {
    presence = presence and max.presence * math.min(1, presence / Activity.FULL_PRESENCE) or 0,
    playing = Curve(max.playing, (Activity.Units(rates)), Activity.K),
  }
  local sum = parts.presence + parts.playing
  if not presence then sum = sum * 100 / max.playing end
  return math.min(100, math.floor(sum + 0.5)), parts
end

-- players -------------------------------------------------------------------------------------------------

-- How recently a member was online, for picking a player's lead character: smaller is more recent
local function Away(m)
  if m.online then return -1 end
  return type(m.daysOffline) == "number" and m.daysOffline or math.huge
end

local function ScorePlayer(player, recordOf, now, date, since)
  local lead = player.chars[1]
  for _, m in ipairs(player.chars) do
    if Away(m) < Away(lead) then lead = m end
  end
  player.lead = lead
  local sum, seen, ownDays
  local chars = {}
  for _, m in ipairs(player.chars) do
    local record = recordOf(m)
    local stats = record and record.stats
    if record then seen = seen or {}; seen[#seen + 1] = record.seen end
    local current = Activity.IsCurrent(stats, m, now)
    -- a reading that is only current because the member has not played since counts up to now
    local stale = current and stats.ts < now - Activity.CURRENT_DAYS * DAY
    local rates = current and Activity.Rates(stats, now, date, stale and now or nil)
    if m == lead and not rates then return end
    if rates then
      if m == lead then table.insert(chars, 1, m.key) else chars[#chars + 1] = m.key end
      -- the days of the player, not of each character: the most any of them counted
      if rates.ownDays then ownDays = math.max(ownDays or 0, rates.ownDays * 7 / rates.span) end
      if m == lead then
        sum = Activity.AddRates(rates, sum or {})
      else
        sum = Activity.AddRates(sum or { span = 0 }, rates)
      end
    end
  end
  local presence
  local today = Activity.Day(now)
  if since and sum.fromDay then
    local from = math.max(since, sum.fromDay)
    local counted = today - from + 1
    if counted >= Activity.MIN_COUNTED then presence = Activity.SeenCount(seen or {}, from, today) / counted * 7 end
  end
  if ownDays then presence = math.max(presence or 0, math.min(7, ownDays)) end
  local score, parts = Activity.Score(sum, presence)
  -- who has not been online for days is less active than their last weeks say: from FADE_FROM days the
  -- score falls off evenly, down to 0 at GONE_DAYS
  local away = Away(lead)
  local fade, awayDays
  if away > Activity.FADE_FROM and away ~= math.huge then
    local keep = math.max(0, 1 - (away - Activity.FADE_FROM) / (Activity.GONE_DAYS - Activity.FADE_FROM))
    score = math.floor(score * keep + 0.5)
    for name, points in pairs(parts) do parts[name] = points * keep end
    fade, awayDays = keep, away
  end
  player.score, player.parts = score, parts
  -- what the score was made of, for the character page's panel: the weekly rates and the units of each
  local summed = {}
  for name in pairs(COUNTS) do summed[name] = sum[name] or 0 end
  local _, units = Activity.Units(summed)
  player.detail = { rates = summed, units = units, presence = presence, scaled = presence == nil, fade = fade,
    away = awayDays, chars = chars, fromDay = sum.fromDay, toDay = sum.toDay }
end

-- The players of a roster: a main with its twinks is one (mains = Family.Mains: { [key] = mainKey }), a
-- member without family is one alone. recordOf(m) -> the saved member record ({ stats, seen }) or nil;
-- since = guild.seenSince. Returns players { {key, chars = { m, ... }, lead = m, score = n | nil,
-- parts = t | nil} } in roster order and byKey { [memberKey] = player }.
function Activity.Players(members, mains, recordOf, now, date, since)
  local players, byMain, byKey = {}, {}, {}
  for _, m in ipairs(members) do
    local main = mains and mains[m.key] or m.key
    local player = byMain[main]
    if not player then
      player = { key = main, chars = {} }
      byMain[main] = player
      players[#players + 1] = player
    end
    player.chars[#player.chars + 1] = m
    byKey[m.key] = player
  end
  for _, player in ipairs(players) do ScorePlayer(player, recordOf, now, date, since) end
  return players, byKey
end

-- Bar of a score: 1 very active (75+), 2 active (50+), 3 occasional (25+), 4 hardly, 5 no score
function Activity.Bucket(score)
  if not score then return 5 end
  if score >= 75 then return 1 end
  if score >= 50 then return 2 end
  if score >= 25 then return 3 end
  return 4
end

-- { buckets = { n1 .. n5 }, scored = n, pulse = mean of the scores (one decimal), median }; pulse and
-- median are nil when nobody has a score
function Activity.Summary(players)
  local summary = { buckets = { 0, 0, 0, 0, 0 }, scored = 0 }
  local scores, sum = {}, 0
  for _, player in ipairs(players) do
    local bucket = Activity.Bucket(player.score)
    summary.buckets[bucket] = summary.buckets[bucket] + 1
    if player.score then
      scores[#scores + 1] = player.score
      sum = sum + player.score
    end
  end
  summary.scored = #scores
  if #scores > 0 then
    summary.pulse = math.floor(sum / #scores * 10 + 0.5) / 10
    table.sort(scores)
    local mid = math.floor((#scores + 1) / 2)
    summary.median = #scores % 2 == 1 and scores[mid] or (scores[mid] + scores[mid + 1]) / 2
  end
  return summary
end

-- Remembers the pulse of a month (the last one computed in it); a nil pulse stores nothing
function Activity.StorePulse(guild, monthKey, pulse)
  if type(pulse) ~= "number" then return end
  if type(guild.pulse) ~= "table" then guild.pulse = {} end
  guild.pulse[monthKey] = pulse
  local keys = {}
  for key in pairs(guild.pulse) do keys[#keys + 1] = key end
  table.sort(keys)
  for i = 1, #keys - Activity.PULSES_KEPT do guild.pulse[keys[i]] = nil end
end

-- pulse minus the pulse stored for the previous month (one decimal), nil when either is unknown
function Activity.PulseChange(guild, pulse, previousKey)
  local before = type(guild.pulse) == "table" and guild.pulse[previousKey]
  if type(pulse) ~= "number" or type(before) ~= "number" then return nil end
  return math.floor((pulse - before) * 10 + 0.5) / 10
end

-- month ---------------------------------------------------------------------------------------------------

Activity.MONTH_ROWS = { "raidBosses", "dungeonBosses", 932, 98, 588, "days" }

-- First and last day (Activity.Day) of the month ts lies in
local function MonthDays(ts, date)
  local key = ns.Stats.MonthKey(ts, date)
  local first, last = Activity.Day(ts), Activity.Day(ts)
  while ns.Stats.MonthKey(Noon(first - 1), date) == key do first = first - 1 end
  while ns.Stats.MonthKey(Noon(last + 1), date) == key do last = last + 1 end
  return first, last
end

local function Round1(value)
  return math.floor(value * 10 + 0.5) / 10
end

-- The rows of "This month": { {id, value, last, compare} } in the order of MONTH_ROWS. value = what the
-- guild did this month so far, last = in the whole month before, compare = last scaled to the share of
-- this month that has passed (a month ten days old is compared with a third of the last one); last and
-- compare are nil when nothing is known of last month. entries = { {rec} } (GameStats.Entries); a record
-- without a start value for a month is left out of that month. The "days" row is the mean number of
-- days online per player (players = Activity.Players, recordOf as there), over the players seen at all;
-- its last is nil while this client has not counted (since) the whole of last month.
function Activity.Month(entries, players, recordOf, now, date, since)
  local first, last = MonthDays(now, date)
  local today = Activity.Day(now)
  local share = (today - first + 1) / (last - first + 1)
  local rows = {}
  for i, id in ipairs(Activity.MONTH_ROWS) do
    local row = { id = id, value = 0 }
    if id == "days" then
      local beforeFirst, beforeLast = MonthDays(Noon(first - 1), date)
      local known = since and since <= beforeFirst
      local count, sum, sumBefore = 0, 0, 0
      for _, player in ipairs(players) do
        local seen = {}
        for _, m in ipairs(player.chars) do
          local record = recordOf(m)
          if record and type(record.seen) == "table" and next(record.seen) then seen[#seen + 1] = record.seen end
        end
        if #seen > 0 then
          count = count + 1
          sum = sum + Activity.SeenCount(seen, first, today)
          sumBefore = sumBefore + Activity.SeenCount(seen, beforeFirst, beforeLast)
        end
      end
      if count > 0 then
        row.value = Round1(sum / count)
        if known then row.last = Round1(sumBefore / count) end
      end
    else
      for _, entry in ipairs(entries) do
        local value = ns.Stats.Value(entry.rec, id, "month", now, date)
        if value then row.value = row.value + value end
        local before = ns.Stats.Value(entry.rec, id, "last", now, date)
        if before then row.last = (row.last or 0) + before end
      end
    end
    if row.last then row.compare = Round1(row.last * share) end
    rows[i] = row
  end
  return rows
end
