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
Load("Core/Stats")
Load("Core/Talents")
Load("Game/Stats")
Load("Game/Talents")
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

-- Equipment changes and PvP rank updates read all statistics. Keep the prior list intact if a
-- transition makes a category or even just the last statistic unavailable.
local categories, rank, quantity
env.GuildyDB = { statIds = { 17 } }
env.GetStatisticsCategoryList = function() return categories end
env.GetCategoryNumAchievements = function() return 1 end
env.GetStatistic = function(category) return category == 2 and quantity or "5", nil, category + 100 end
env.C_MajorFactions = { GetMajorFactionProgressionInfo = function() return rank end }
ns.GameStats.ReadGear = function() return {} end
ns.GameActivity = { OwnDays = function() return 1 end }
for _, blocked in ipairs({ denied, restricted, secret }) do
  categories, rank = blocked, blocked
  assert(ns.GameStats.ReadOwn() == nil)
  assert(ns.GameStats.OwnPvpRank() == nil)
end
categories, quantity = { 1, 2 }, secret
assert(ns.GameStats.ReadOwn() == nil and env.GuildyDB.statIds[1] == 17)

-- Both INSPECT_READY and the own update traverse the config. A partially read config must not
-- become a three-tree talent record, even when some earlier rows were readable.
local config, nodes, node, entry, currencies
env.UnitGUID = function() return "fixture" end
env.UnitClass = function() return "Warrior", "WARRIOR", 1 end
env.C_ClassTalents = { GetActiveConfigID = function() return 42 end }
env.C_Traits = {
  GetConfigInfo = function() return config end,
  GetTreeNodes = function(tree) return tree == 3 and nodes or { tree } end,
  GetNodeInfo = function(_, id) return id == 3 and node or { ranksPurchased = id } end,
  GetEntryInfo = function() return entry end,
  GetTreeCurrencyInfo = function() return currencies end,
}
local prior = { ts = 100, trees = { 10, 0, 0 } }
local guild = { talents = { owner = prior } }
ns.Anon = {}
ns.GuildData = function() return guild end
ns.PlayerName = function() return "Owner" end
ns.Names = { Key = string.lower }
ns.Print = function() end
local function BlockedTalents()
  assert(ns.GameTalents.ReadInspect("target", "fixture") == nil)
  ns.GameTalents.ReadOwn(true)
  assert(guild.talents.owner == prior, "partial talent read replaced prior data")
  ns.GameTalents.Probe()
end
for _, blocked in ipairs({ denied, restricted, secret }) do
  config, nodes, node, entry, currencies = blocked, blocked, blocked, blocked, blocked
  BlockedTalents()
  config = { treeIDs = blocked }
  BlockedTalents()
  config = { treeIDs = { 1, 2, 3 } }
  BlockedTalents()
  nodes = { 3 }
  BlockedTalents()
  entry = {}
  node = { ranksPurchased = 3, activeEntry = blocked, entryIDs = { 4 } }
  BlockedTalents()
  node = { ranksPurchased = 3, entryIDs = blocked }
  BlockedTalents()
  entry = blocked
  node = { ranksPurchased = 3, activeEntry = { entryID = 4 }, groupIDs = blocked }
  BlockedTalents()
  entry = { entryCost = blocked }
  ns.GameTalents.Probe()
end

-- Same reads after restrictions lift, even on clients without the access predicates.
env.issecretvalue, env.issecrettable, env.canaccesstable = nil, nil, nil
node, entry, currencies = { ranksPurchased = 3, activeEntry = { entryID = 4 } }, {}, {}
local talents = assert(ns.GameTalents.ReadInspect("target", "fixture"))
assert(table.concat(talents.trees, "/") == "1/2/3")
rank, quantity = { renownLevel = 5 }, "13"
local values = assert(ns.GameStats.ReadOwn())
assert(values[102] == 13 and values[ns.Stats.PVP_RANK] == 6 and env.GuildyDB.statIds[1] == 101)
streams = { { streamId = 2, name = "Channel" } }
assert(ns.Communities.Streams(1)[1].name == "Channel")
stats = { ITEM_MOD_STAMINA_SHORT = 7 }
local recovered = ns.GameGear.ItemStats(1, true)
assert(recovered and recovered.ITEM_MOD_STAMINA_SHORT == 7, "item stats failed to recover")
tip = { lines = { { leftText = "Requires Tailoring (250)" } } }
assert(ns.GameGear.ItemRequirements(1).rank == 250)
env.C_TooltipInfo = { GetItemByID = Tooltip }
assert(ns.GameGear.ItemRequirements(2).rank == 250)
print("Restricted tables: club, item stats, tooltips, talents and statistics access and recovery passed")
