-- What happened in the guild while the player was away, pure: counted from what Guildy already knows (the
-- guild event log, the guild news, the bank's logs) since the last logout (Game/Chat.lua's seen mark,
-- which a /reload keeps). Game/Away.lua shows it after a login, in a window (UI/Away.lua) or as a chat line;
-- the Info & Log tab marks the place in its feed (News.Feed).
local _, ns = ...

local Away = {}
ns.Away = Away

Away.SHORTEST = 600 -- seconds away that are worth a summary (a quick relog is not)
Away.MODES = { "window", "chat", "off" }

local LOG = { join = "joined", quit = "left", remove = "left", invite = "invited", promote = "promoted", demote = "demoted" }

local function Newest(list)
  table.sort(list, function(a, b) return (a.at or 0) > (b.at or 0) end)
  return list
end

-- { joined, left, invited, promoted, demoted, loot, legacy, levels, goldIn, goldOut, repairs, itemsIn,
--   itemsOut, topItem = { nm, net } or nil, any = whether anything happened,
--   list = { joined, left, ranks, levels, loot, legacy } (newest first) } since `since`.
-- logLines: the guild event log, { kind, at, p1, p2, rank } (p1: who did it; p2: to whom, for invite,
-- remove, promote and demote), news: guild news entries ({ k, p, at, i, q, z, m }), bankRows: Bank.Ledger
-- rows ({ e, log }).
function Away.Summary(since, logLines, news, bankRows)
  local s = { joined = 0, left = 0, invited = 0, promoted = 0, demoted = 0, loot = 0, legacy = 0, levels = 0,
    goldIn = 0, goldOut = 0, repairs = 0, itemsIn = 0, itemsOut = 0 }
  local list = { joined = {}, left = {}, ranks = {}, levels = {}, loot = {}, legacy = {} }
  for _, line in ipairs(logLines or {}) do
    local field = LOG[line.kind]
    if field and (line.at or 0) >= since then
      s[field] = s[field] + 1
      local kind = line.kind
      if kind == "join" then
        list.joined[#list.joined + 1] = { name = line.p1, at = line.at }
      elseif kind == "quit" then
        list.left[#list.left + 1] = { name = line.p1, at = line.at, kind = kind }
      elseif kind == "remove" then
        list.left[#list.left + 1] = { name = line.p2, by = line.p1, at = line.at, kind = kind }
      elseif kind == "promote" or kind == "demote" then
        list.ranks[#list.ranks + 1] = { name = line.p2, by = line.p1, rank = line.rank, up = kind == "promote",
          at = line.at }
      end
    end
  end
  for _, e in ipairs(news or {}) do
    if (e.at or 0) >= since then
      if e.k == "loot" then
        s.loot = s.loot + 1
        list.loot[#list.loot + 1] = { name = e.p, i = e.i, q = e.q, z = e.z, m = e.m, at = e.at }
      elseif e.k == "legacy" then
        s.legacy = s.legacy + 1
        list.legacy[#list.legacy + 1] = { name = e.p, i = e.i, at = e.at }
      elseif e.k == "level" then
        s.levels = s.levels + 1
        list.levels[#list.levels + 1] = { name = e.p, i = e.i, at = e.at }
      end
    end
  end
  local Bank = ns.Bank
  local flow, names = {}, {}
  for _, row in ipairs(bankRows or {}) do
    local e = row.e
    if e.k ~= "gap" and (e.ts or 0) >= since then
      if row.log == Bank.MONEY then
        if Bank.PLUS[e.k] then s.goldIn = s.goldIn + (e.c or 0) end
        if Bank.MINUS[e.k] then s.goldOut = s.goldOut + (e.c or 0) end
        if e.k == "repair" then s.repairs = s.repairs + (e.c or 0) end
      elseif e.k == "deposit" or e.k == "withdraw" then
        local n = e.n or 1
        if e.k == "deposit" then s.itemsIn = s.itemsIn + n else s.itemsOut = s.itemsOut + n end
        local key = Bank.ItemKey(e)
        if key then
          flow[key] = (flow[key] or 0) + (e.k == "deposit" and n or -n)
          names[key] = names[key] or e.nm or e.i
        end
      end
    end
  end
  for key, net in pairs(flow) do
    local top = s.topItem
    if net ~= 0 and (not top or math.abs(net) > math.abs(top.net)
      or (math.abs(net) == math.abs(top.net) and tostring(key) < top.key)) then
      s.topItem = { key = key, nm = names[key], net = net }
    end
  end
  for _, field in ipairs({ "joined", "left", "ranks", "levels", "loot", "legacy" }) do Newest(list[field]) end
  s.list = list
  s.any = false
  for _, field in ipairs({ "joined", "left", "invited", "promoted", "demoted", "loot", "legacy", "levels", "goldIn",
    "goldOut", "itemsIn", "itemsOut" }) do
    if s[field] > 0 then s.any = true end
  end
  return s
end

-- The zone most of the loot came from and how many: zone, count (nil without loot that names one)
function Away.TopZone(s)
  local counts, best, most = {}, nil, 0
  for _, e in ipairs(s.list and s.list.loot or {}) do
    if e.z then
      counts[e.z] = (counts[e.z] or 0) + 1
      if counts[e.z] > most or (counts[e.z] == most and e.z < best) then best, most = e.z, counts[e.z] end
    end
  end
  return best, best and most or nil
end

-- The parts of the summary as texts, in a fixed order, only those that happened. L: the texts,
-- money(copper): gold as text.
function Away.Parts(s, L, money)
  local parts = {}
  local function Count(value, text) if value > 0 then parts[#parts + 1] = text:format(value) end end
  Count(s.joined, L.AWAY_JOINED)
  Count(s.left, L.AWAY_LEFT)
  Count(s.invited, L.AWAY_INVITED)
  Count(s.promoted, L.AWAY_PROMOTED)
  Count(s.demoted, L.AWAY_DEMOTED)
  Count(s.levels, L.AWAY_LEVELS)
  Count(s.loot, L.AWAY_LOOT)
  Count(s.legacy, L.AWAY_LEGACY)
  if s.goldIn > 0 or s.goldOut > 0 then
    parts[#parts + 1] = L.AWAY_GOLD:format(money(s.goldIn), money(s.goldOut))
  end
  if s.itemsIn > 0 or s.itemsOut > 0 then
    parts[#parts + 1] = L.AWAY_ITEMS:format(s.itemsIn, s.itemsOut)
  end
  return parts
end

-- Whether a summary is due: away long enough, and not said yet for this logout (a /reload keeps it)
function Away.Due(since, now, said)
  return type(since) == "number" and now - since >= Away.SHORTEST and said ~= since
end

-- How it is shown after a login (settings.awayMode): "window" (the default), "chat" or "off".
-- settings.awaySummary == false (the switch before there was a window) counts as "off".
function Away.Mode(settings)
  local mode = type(settings) == "table" and settings.awayMode
  for _, known in ipairs(Away.MODES) do
    if mode == known then return mode end
  end
  if type(settings) == "table" and settings.awaySummary == false then return "off" end
  return "window"
end
