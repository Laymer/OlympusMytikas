-- Real bundled map libraries, synthetic map geometry and a manually driven clock.
local interface, zone = ...
local env, ns, fire, Widget = assert(loadfile("tests/addon-load.lua"))("fixture", interface)
local ticks = {}
local newTicker = env.C_Timer.NewTicker
env.C_Timer.NewTicker = function(seconds, fn)
    local file = debug.getinfo(fn, "S").source
    if (seconds == 1 and file:match("/KoS.lua$")) or (seconds == 15 and file:match("/Shell.lua$")) then
        assert(not ticks[seconds], "ambiguous map ticker")
        ticks[seconds] = fn
    end
    return newTicker(seconds, fn)
end
env.WOW_PROJECT_CAMELOT = 99
env.WOW_PROJECT_BURNING_CRUSADE_CLASSIC = 5
env.WOW_PROJECT_ID = ({[11509] = 2, [16001] = 99, [20506] = 5})[interface]
env.Enum = { UIMapType = { Continent = 2, Zone = 3, Micro = 5 }, InputDeviceInterfaceType = { Gamepad = 1 } }
env.securecallfunction = function(fn, ...) return fn(...) end
env.GetCVar = function() return "0" end
env.Minimap.GetZoom = function() return 0 end
env.CreateFramePool = function() return {} end
local map = env.WorldMapFrame
map.pinPools, map.placed, map.id = {}, {}, zone
map.GetMapID = function() return map.id end
map.AddDataProvider = function(_, provider) map.provider = provider end
map.AcquirePin = function(_, _, icon, x, y)
    map.placed[icon] = { icon = icon, x = x, y = y }
end
map.EnumeratePinsByTemplate = function()
    local key
    return function()
        key = next(map.placed, key)
        return map.placed[key]
    end
end
map.RemovePin = function(_, pin) map.placed[pin.icon] = nil end
map.RemoveAllPinsByTemplate = function() map.placed = {} end
env.CreateFromMixins = function() return { GetMap = function() return map end } end
local api = env.C_Map
api.GetMapInfo = function(id)
    if id == zone then return {name = "Zone", mapType = 3, parentMapID = 1415} end
    if id == 1415 then return {name = "Continent", mapType = 2, parentMapID = 947} end
end
api.GetBestMapForUnit = function() return zone end
api.GetMapWorldSize = function(id)
    if id == zone then return 1000, 1000 end
    return 2000, 2000
end
api.GetWorldPosFromMapPos = function()
    return 0, { GetXY = function() return -9000, 500 end }
end
env.UnitPosition = function(unit)
    if unit == "player" then return -9000, 500, 35, 0 end
end
env.LibStub = nil
for _, lib in ipairs({"LibStub", "CallbackHandler-1.0", "HereBeDragons-2.0", "HereBeDragons-Pins-2.0"}) do
    setfenv(assert(loadfile("Mytikas/libs/" .. lib .. ".lua")), env)()
end
fire("ADDON_LOADED", "Mytikas")
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD", true, false)
return env, ns, fire, function(seconds) ticks[seconds]() end, Widget
