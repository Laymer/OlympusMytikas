-- Guildy's requests to the server, pure: what was asked and when, so a throttle message of the server
-- ("Ihr macht das zu schnell", ERR_GENERIC_THROTTLE) can be laid at Guildy's door when Guildy had just asked
-- for something. The server names no sender, so without Guildy's own note nobody would know who caused it.
-- Laid at its door only when Guildy asked for the same thing more than once just before (Asks.Blame).
-- Reported to the error handler (BugGrabber, BugSack) by Core/Init.lua. Every throttle message is kept
-- with what Guildy asked before it, also when it asked nothing: /guildy throttle lists them, and while
-- /guildy sync is on each one shows in the chat as it comes.
local _, ns = ...

local Asks = {}
ns.Asks = Asks

Asks.GAP = 2            -- seconds a request may lie before the message to be blamed
Asks.WINDOW = 10        -- seconds of requests the report also lists
Asks.REPORT_GAP = 60    -- seconds between two reports
Asks.KEEP = 20          -- requests remembered
Asks.HISTORY = 10       -- throttle messages /guildy throttle lists

function Asks.New()
  return { list = {}, reported = -math.huge, throttles = {}, count = 0, others = {} }
end

-- The addon behind a request, from the call stack of a hook on it (debugstack): the first addon folder
-- that is not Guildy's, else Blizzard's own code folder (FrameXML, SharedXML), else "?"
function Asks.Caller(stack)
  if type(stack) ~= "string" then return "?" end
  for line in stack:gmatch("[^\n]+") do
    local addon = line:match("AddOns[/\\]([^/\\]+)[/\\]")
    if addon and addon ~= "Guildy" then return addon end
    if not addon then
      local folder = line:match("Interface[/\\](%a+)[/\\]")
      if folder then return folder end
    end
  end
  return "?"
end

-- Notes a request someone else made (a hook on it, Core/Runtime.lua). One call seen through two names
-- of the same function (GuildRoster and C_GuildInfo.GuildRoster) counts once.
function Asks.NoteOther(log, name, by, at)
  local list = log.others
  local last = list[#list]
  if last and last.name == name and last.by == by and last.at == at then return end
  list[#list + 1] = { name = name, by = by, at = at }
  while #list > Asks.KEEP do table.remove(list, 1) end
end

-- The others' requests in the WINDOW seconds before `at`, for a throttle message's text: "" when none
function Asks.Others(log, at)
  local counts, order = {}, {}
  for _, ask in ipairs(log.others) do
    if ask.at <= at and at - ask.at <= Asks.WINDOW then
      local key = ask.name .. " by " .. ask.by
      if not counts[key] then order[#order + 1] = key end
      counts[key] = (counts[key] or 0) + 1
    end
  end
  if #order == 0 then return "" end
  for n, key in ipairs(order) do
    if counts[key] > 1 then order[n] = key .. " x" .. counts[key] end
  end
  return "; others in the last " .. Asks.WINDOW .. " s: " .. table.concat(order, ", ")
end

function Asks.Note(log, name, at)
  local list = log.list
  list[#list + 1] = { name = name, at = at }
  while #list > Asks.KEEP do table.remove(list, 1) end
end

-- What a throttle message at `at` says about Guildy: nil when Guildy asked nothing in the GAP seconds before.
-- Otherwise the text, and whether it is Guildy's fault: only when Guildy asked for the same thing more than
-- once within WINDOW seconds. The message is the server's for anyone's requests: loading into a battleground
-- or an instance many addons and Blizzard's own frames ask at once, and a single request of Guildy's that
-- happened to come last was blamed as an error (reported 2026-12-05, one roster and one event log in 10 s).
-- A fault is reported at most once every REPORT_GAP seconds: the second value is false then as well.
function Asks.Blame(log, at, message)
  local list = log.list
  local last = list[#list]
  if not last or at - last.at > Asks.GAP or at < last.at then return nil, false end
  local counts, order, repeated = {}, {}, false
  for n = 1, #list - 1 do
    local ask = list[n]
    if at - ask.at <= Asks.WINDOW then
      if not counts[ask.name] then order[#order + 1] = ask.name end
      counts[ask.name] = (counts[ask.name] or 0) + 1
      if counts[ask.name] > 1 or ask.name == last.name then repeated = true end
    end
  end
  local text = ('Olympus Guild: the server said "%s" %.1f s after %s'):format(tostring(message), at - last.at, last.name)
  if #order > 0 then
    local others = {}
    for n, name in ipairs(order) do others[n] = counts[name] > 1 and (name .. " x" .. counts[name]) or name end
    text = text .. " (also in the last " .. Asks.WINDOW .. " s: " .. table.concat(others, ", ") .. ")"
  end
  if not repeated or at - log.reported < Asks.REPORT_GAP then return text, false end
  log.reported = at
  return text, true
end

-- The text for a throttle message at `at` after which Blame found nothing of Guildy's: what Guildy asked
-- last, when that was within WINDOW seconds (so a request just outside the GAP still shows)
function Asks.Nothing(log, at, message)
  local text = ('Olympus Guild: the server said "%s", Olympus Guild asked nothing in the %d s before'):format(tostring(message), Asks.GAP)
  local last = log.list[#log.list]
  if last and at >= last.at and at - last.at <= Asks.WINDOW then
    text = text .. (" (last: %s %.1f s before)"):format(last.name, at - last.at)
  end
  return text
end

-- Keeps a throttle message for /guildy throttle: clock is the time of day it came, fault whether it was
-- reported as Guildy's. The last HISTORY are kept, all are counted.
function Asks.Remember(log, clock, text, fault)
  local list = log.throttles
  list[#list + 1] = { clock = clock, text = text, fault = fault and true or false }
  while #list > Asks.HISTORY do table.remove(list, 1) end
  log.count = log.count + 1
end

-- Lines for /guildy throttle
function Asks.Lines(log)
  if log.count == 0 then return { 'throttle: no "too fast" from the server since login' } end
  local lines = { ('throttle: %d "too fast" since login, the last %d:'):format(log.count, #log.throttles) }
  for _, entry in ipairs(log.throttles) do
    lines[#lines + 1] = entry.clock .. " " .. entry.text .. (entry.fault and " [reported as Olympus Guild's fault]" or "")
  end
  return lines
end
