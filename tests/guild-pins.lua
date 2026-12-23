-- Feed the real 15-second ticker and bundled pin provider. All players and
-- map geometry are synthetic, and all outgoing messages stay in this process.
local fixture = assert(loadfile("scripts/map-fixture.lua"))
for _, interface in ipairs({11509, 16001, 20506}) do
    local env, _, fire, tick = fixture(interface, 1429)
    local map, api = env.WorldMapFrame, env.C_Map
    local pins = env.LibStub("HereBeDragons-Pins-2.0")
    local tracked = env.MytikasVersion.tracked()
    local now, sent, member = 1000, {}, true
    env.GetTime = function() return now end
    env.IsInGuild = function() return member end
    env.C_ChatInfo.SendAddonMessage = function(prefix, msg, channel)
        sent[#sent + 1] = channel .. " " .. prefix .. " " .. msg
    end
    local function receive(msg, sender)
        fire("CHAT_MSG_ADDON", "OMVER", msg, "GUILD", sender or "Ally-Fixture")
    end

    -- The synthetic world's elevation is 35. Neither protocol should see
    -- this as the map ID, including when C_Map has no position available.
    tick(15)
    assert(#sent == 0, "live location shared without opt-in")
    env.SlashCmdList.MYTIKAS("track on")
    assert(sent[1] == "GUILD OMVER P\t1429\t0.500\t0.500", "guild fallback zone conversion")
    api.GetPlayerMapPosition = function() return {x = 0.4212, y = 0.5873} end
    tick(15)
    assert(sent[3] == "GUILD OMVER P\t1429\t0.421\t0.587", "guild zone point ignored")
    assert(sent[4] and sent[4]:match("^GUILD OFAGuildPos P\t1429\t4212\t5873\tWarrior\t60\t%x+$"),
        "OneForAll zone point")
    api.GetPlayerMapPosition = function() return {GetXY = function() return 0, 1 end} end
    tick(15)
    assert(sent[5] == "GUILD OMVER P\t1429\t0.000\t1.000", "guild vector or map boundary lost")
    api.GetPlayerMapPosition = function() return {x = 0.3, y = 0.4} end
    env.canaccesstable = function() return false end
    tick(15)
    assert(#sent == 6, "restricted guild position sent")
    env.canaccesstable = nil
    api.GetPlayerMapPosition = function() return {x = 0, y = 0} end
    api.GetBestMapForUnit = function() return 1415 end
    tick(15)
    assert(#sent == 6, "invalid position used stale fallback zone")
    api.GetBestMapForUnit = function() return 1429 end
    env.SlashCmdList.MYTIKAS("track off")
    assert(sent[7] == "GUILD OFAGuildPos X", "guild sharing stop message")

    -- A listener can receive valid guild positions with both sharing and
    -- the separate Kill on Sight board disabled.
    env.MytikasDB.kosEnabled = false
    local point = "P\t1429\t0.420\t0.580"
    receive(point, "Tester-Fixture")
    assert(not next(tracked), "own guild position echoed")
    receive(point)
    tick(15)
    assert(#sent == 7 and tracked.ally, "guild positions require sharing")
    local mini, miniData = next(pins.minimapPins)
    assert(mini and miniData.uiMapID == 1429 and not miniData.floatOnEdge, "guild minimap registration")
    local world, placed = next(map.placed)
    assert(world and placed.x == 0.42 and placed.y == 0.58, "guild world map placement")
    assert(pins.worldmapPins[world].worldMapShowFlag == env.HBD_PINS_WORLDMAP_SHOW_CONTINENT,
        "guild continent visibility")

    for _, bad in ipairs({"0\t.4\t.5", "1.5\t.4\t.5", "1429\t0\t0", "1429\t-1\t.5", "1429\t.4\t1e999"}) do
        receive("P\t" .. bad)
        assert(tracked.ally.map == 1429 and tracked.ally.x == 0.42 and tracked.ally.y == 0.58,
            "invalid guild point replaced a valid pin")
    end
    tick(15)
    assert(map.placed[world] == placed, "stationary guild pin rebuilt")

    -- A temporary rejection must not cache the failed draw as a success.
    local addWorld, addMini = pins.AddWorldMapIconMap, pins.AddMinimapIconMap
    pins.AddWorldMapIconMap = function() return false end
    receive("P\t1429\t0.250\t0.750")
    tick(15)
    assert(not next(map.placed) and next(pins.minimapPins), "world pin rejection hid minimap")
    pins.AddWorldMapIconMap = addWorld
    tick(15)
    assert(map.placed[world] and map.placed[world].x == 0.25, "guild world pin retry")
    pins.AddMinimapIconMap = function() error("simulated minimap failure") end
    receive(point)
    tick(15)
    assert(next(map.placed) and not next(pins.minimapPins), "minimap error hid world pin")
    pins.AddMinimapIconMap = addMini
    tick(15)
    assert(next(pins.minimapPins), "guild minimap retry")

    env.C_InputInterfaceStyle.GetCurrentStyle = function() return env.Enum.InputDeviceInterfaceType.Gamepad end
    tick(15)
    assert(not next(map.placed) and next(pins.minimapPins), "guild gamepad transition")
    env.C_InputInterfaceStyle.GetCurrentStyle = function() return 0 end
    now = now + 89
    tick(15)
    assert(next(map.placed), "guild map did not recover after gamepad")
    now = now + 1
    tick(15)
    assert(not next(tracked) and not next(map.placed) and not next(pins.minimapPins), "guild pin expiry")

    -- Simulate losing access between the two sends, before a roster event.
    receive(point)
    tick(15)
    assert(next(map.placed), "guild pin missing before leave")
    api.GetPlayerMapPosition = function() return {x = 0.2, y = 0.3} end
    env.C_ChatInfo.SendAddonMessage = function(prefix)
        sent[#sent + 1] = prefix
        member = false
    end
    env.MytikasVersion.trackCommand("on")
    assert(#sent == 8 and sent[8] == "OMVER", "guild position sent after membership loss")
    tick(15)
    assert(not next(tracked) and not next(map.placed) and not next(pins.minimapPins), "guild pins survived access loss")
    receive(point)
    assert(not next(tracked), "former member accepted a guild pin")
    print("PASS: live guild pins on " .. interface)
end
