-- Simulate a battleground transition where access changes before the chat lockdown flag (#82).
-- Plain Lua cannot mark a table restricted. Trap both iteration and indexing in this client.
local ns = {}
local env = setmetatable({}, { __index = _G })
env._G = env
local function Load(path)
  setfenv(assert(loadfile("Mytikas/Guild/" .. path .. ".lua")), env)("Mytikas", ns)
end
local function Denied()
  return setmetatable({}, { __index = function() error("indexed a restricted table") end })
end
local secret, restricted, denied = Denied(), Denied(), Denied()
env.issecretvalue = function(value) return value == secret end
env.issecrettable = function(value) return value == restricted end
env.canaccesstable = function(value) return value ~= denied end
local function Guard(iterator)
  return function(value)
    assert(value ~= secret and value ~= restricted and value ~= denied, "iterated a restricted table")
    return iterator(value)
  end
end
env.pairs, env.ipairs = Guard(pairs), Guard(ipairs)
Load("Core/Runtime")
Load("Core/Upgrades")
Load("Game/Communities")
Load("Game/Chat")
Load("Game/GearProbe")
Load("Game/Gear")

local streams, ranges, stats, tip
env.C_Club = {
  GetSubscribedClubs = function() return streams end,
  GetStreams = function() return streams end,
  GetMessageRanges = function() return ranges end,
}
env.C_Item = {
  GetItemInfo = function() return "Hat", "item:1", 2, 42, 40, nil, nil, nil, "INVTYPE_HEAD" end,
  GetItemStats = function() return stats end,
}
env.ITEM_MIN_SKILL = "Requires %s (%d)"
local function Tooltip() return tip end
local function Unknown(result, gone)
  assert(result == nil and not gone, "restricted result must stay unknown and retryable")
end

for _, blocked in ipairs({ denied, restricted, secret }) do
  streams, ranges, stats = blocked, blocked, blocked
  assert(#ns.Communities.List() == 0)
  assert(#ns.Communities.Streams(1) == 0)
  assert(ns.Chat.NewestRange(ranges) == nil)
  assert(ns.Chat.StreamLines(1, 2, "guild") == nil)
  Unknown(ns.GameGear.ItemStats(1))
  Unknown(ns.GameGear.ItemStats(1, true))
  for _, api in ipairs({ "GetItemByID", "GetHyperlink" }) do
    env.C_TooltipInfo = { [api] = Tooltip }
    for _, data in ipairs({ { lines = blocked }, blocked, { lines = { { leftText = "Hat" }, blocked } } }) do
      tip = data
      Unknown(ns.GameGear.ItemRequirements(1))
      if api == "GetHyperlink" then
        local lines, _, hidden = ns.GearProbe.TooltipLines("item:1")
        assert(hidden and #lines == 0, "partial tooltip must not enter enchant comparisons")
      end
    end
  end
end

tip = { lines = { { leftText = "Hat" }, { leftText = secret } } }
local partial, _, hidden = ns.GearProbe.TooltipLines("item:1")
assert(hidden and #partial == 0, "secret text must not leave a partial tooltip")

-- Same item and channel after restrictions lift, even on clients without the access predicates.
env.issecretvalue, env.issecrettable, env.canaccesstable = nil, nil, nil
streams = { { streamId = 2, name = "Channel" } }
assert(ns.Communities.Streams(1)[1].name == "Channel")
stats = { ITEM_MOD_STAMINA_SHORT = 7 }
assert(ns.GameGear.ItemStats(1, true).ITEM_MOD_STAMINA_SHORT == 7)
tip = { lines = { { leftText = "Requires Tailoring (250)" } } }
assert(ns.GameGear.ItemRequirements(1).rank == 250)
env.C_TooltipInfo = { GetItemByID = Tooltip }
assert(ns.GameGear.ItemRequirements(2).rank == 250)
print("Restricted tables: club, item stats and tooltip access and recovery passed")
