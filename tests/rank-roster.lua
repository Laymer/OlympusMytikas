-- From the repository root: lua5.1 tests/rank-roster.lua
Mytikas, MytikasDB = {}, {}
local function noop() end
function CreateFrame()
    return { RegisterEvent = noop, SetScript = noop }
end
local rows = {}
function GetNumGuildMembers() return #rows end
function GetGuildRosterInfo(i) return unpack(rows[i]) end
dofile("Mytikas/RankDragons.lua")
local ranks = Mytikas.RankDragons
local function scan(...)
    rows = {...}
    assert(ranks.RefreshRoster() == #rows)
end
local a = {"Robin Lake", "Valar", 1}
local b = {"Robin Hill", "Maiar", 2}
scan(a, b)
assert(ranks.TierFromFirstName("Robin") == nil, "ambiguous first name")
scan(a)
assert(ranks.TierFromFirstName("Robin") == "silver", "departed namesake still blocks the mark")
local lookup, calls = ranks.ChatTier, 0
ranks.ChatTier = function(...)
    calls = calls + 1
    return lookup(...)
end
for i = 1, 10000 do
    scan(a)
    assert(ranks.TierFromFirstName("Robin") == "silver")
    assert(calls == i, "duplicate lookup after roster refresh")
end
scan()
assert(ranks.TierFromFirstName("Robin") == nil and calls == 10000)
scan(b)
assert(ranks.TierFromFirstName("Robin") == "bronze")
print("Rank marks: ambiguity, departure, 10000 refreshes and replacement passed")
rows = {a, {" ROBIN LAKE-Realm", "Maiar", 2}, {"", "Valar", 1}}
assert(ranks.RefreshRoster() == 1)
assert(ranks.ChatTier("Robin Lake") == "bronze")
assert(ranks.TierFromFirstName("Robin") == "bronze")
