-- Who has just reached the top level: the levels of one roster scan against the scan before.
-- Pure: takes and returns tables.
local _, ns = ...

local Ding = {}
ns.Ding = Ding

-- The members who were one level below max in the scan before and are at it now, and the levels of
-- this scan for the next call. before = { [key] = level }, nil on the first scan: then nobody is found.
-- A member who was not in the scan before (joined at the top level, or left and came back) is not
-- found either. Nor is a jump over several levels: scans are seconds apart, so that is a roster that
-- was wrong for a moment (the roster gives level 1 for a level the game did not send), and a banner
-- for somebody who has been 60 for months is worse than one missed.
function Ding.Find(before, members, max)
  local found, levels = {}, {}
  for _, m in ipairs(members) do
    if m.key ~= nil and type(m.level) == "number" then
      levels[m.key] = m.level
      local was = before and before[m.key]
      if was == max - 1 and m.level >= max then found[#found + 1] = m end
    end
  end
  return found, levels
end

-- Who reached the top level while the player was offline: the members kept from the last session
-- (saved = { [key] = level }, Ding.Keep) below max and at it now. Several levels at once count here (a
-- session can lie days back); a kept level 1 does not, that is the roster's level for a level the game did
-- not send. A member not kept (joined meanwhile) is not found.
function Ding.Missed(saved, members, max)
  local found = {}
  if type(saved) ~= "table" then return found end
  for _, m in ipairs(members) do
    local was = m.key ~= nil and saved[m.key]
    if type(was) == "number" and was >= 2 and was < max and type(m.level) == "number" and m.level >= max then
      found[#found + 1] = m
    end
  end
  return found
end

-- The levels to keep for the next session: each member's highest level seen (a roster that falls back
-- for a moment does not lower it); who is not in the roster any more is dropped.
function Ding.Keep(saved, members)
  local kept = {}
  for _, m in ipairs(members) do
    if m.key ~= nil and type(m.level) == "number" then
      local was = type(saved) == "table" and saved[m.key]
      kept[m.key] = (type(was) == "number" and was > m.level) and was or m.level
    end
  end
  return kept
end
