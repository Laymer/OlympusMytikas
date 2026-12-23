-- Let the initial redraw finish before changing the board. A startup refresh
-- or a manual /kos pins can otherwise mask a missed update.
local env, ns, fire, tick = assert(loadfile("scripts/map-fixture.lua"))(16001, 1429)
local pins, now = ns.MapPins, env.GetServerTime()
local library = env.LibStub("HereBeDragons-Pins-2.0")
local function check(x, message)
    tick(1)
    local count = x and 1 or 0
    assert(pins.pinCount == count and pins.worldCount == count and pins.miniCount == count, message)
    if x then
        local active = pins.active[1]
        assert(active and active.spot.x == x and active.spot.map == 1429, message)
        local placed = env.WorldMapFrame.placed[active.world]
        assert(placed and math.abs(placed.x - x / 1000) < 0.0001, message)
        assert(library.minimapPins[active.mini], message)
    else
        assert(not next(env.WorldMapFrame.placed) and not next(library.minimapPins), message)
    end
end
local function spot(x, kind)
    return {map=1429, x=x, y=300, at=now, kind=kind or "exact"}
end
local function row(id, name, stamp, point)
    return {guid=id, name=name, stamp=stamp, spot=point, kills=1, victims={}, claims={},
        at=now, killAt=now, quiet=true}
end

check(nil, "expected an empty board after login")
local guid = "Player-1-0A0B0C0D"
local entry = assert(ns.AddKill(guid, "Example", "MAGE", "death", nil, spot(200, "nearby")))
check(200, "local death did not draw a pin")

-- A bounty click while the killer is visible improves the nearby death spot.
local unitGUID = env.UnitGUID
env.UnitExists = function(unit) return unit == "target" or unit == "player" end
env.UnitGUID = function(unit) return unit == "target" and guid or unitGUID(unit) end
env.C_Map.GetPlayerMapPosition = function() return {GetXY=function() return 0.4, 0.5 end} end
ns.StartJob(entry, false)
check(400, "bounty sighting did not move the pin")
assert(pins.active[1].spot.kind == "exact", "bounty sighting still marked nearby")

ns.ApplyEntry(row(guid, "Example", entry.stamp, spot(600)), "Witness")
check(600, "equal stamp merge did not move the pin")
ns.ApplyEntry(row(guid, "Example", entry.stamp + 1), "Witness")
check(nil, "replacement without a sighting left a pin")
ns.ApplyEntry(row(guid, "Example", ns.Entry(guid).stamp, spot(700)), "Witness")
check(700, "equal stamp merge did not add the first pin")

now = now + 1800
env.GetServerTime = function() return now end
check(nil, "sighting still pinned after 30 minutes")

-- Retiring a name-only entry must drop its pin, including when a real row
-- already exists and a local kill does not supply a new location.
ns.ApplyEntry(row("n:loose", "Loose", 10, spot(800)), "Witness")
check(800, "name-only pin missing")
ns.ApplyEntry(row("Player-1-11112222", "Loose", 11), "Witness")
check(nil, "shared replacement kept the name-only pin")
ns.ApplyEntry(row("n:example", "Example", 12, spot(900)), "Witness")
check(900, "second name-only pin missing")
ns.AddKill(guid, "Example", "MAGE", "death")
check(nil, "local replacement kept the name-only pin")

-- Fill a board with ordinary rows. The oldest has the only recent sighting.
local store = ns.KosStore()
store.entries = {}
for i = 1, 120 do
    local key = ("Player-1-%08X"):format(1000 + i)
    local e = row(key, "Fixture" .. i, i, i == 1 and spot(350) or nil)
    e.killAt = now - 121 + i
    store.entries[key] = e
end
fire("PLAYER_ENTERING_WORLD")
check(350, "oldest pin missing before trim")
ns.AddKill("Player-1-11114444", "New", "MAGE", "death")
check(nil, "board trim left a pin")
print("PASS: automatic KoS pin updates, removal and expiry")
