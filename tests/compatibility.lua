local loadAddon = assert(loadfile("tests/addon-load.lua"))
for _, interface in ipairs({ 11509, 16001, 20506 }) do
    local env, ns, fire = loadAddon("fixture", interface)
    local errors = {}
    env.geterrorhandler = function() return function(e) errors[#errors + 1] = tostring(e) end end
    fire("ADDON_LOADED", "Mytikas")
    fire("PLAYER_LOGIN")
    fire("PLAYER_ENTERING_WORLD", true, false)
    assert(#errors == 0, table.concat(errors, "\n"))
    assert(ns.GameReadiness.Supported() == (interface == 16001), "unexpected readiness support")
    for _, name in ipairs({ "MytikasDB", "MytikasRecruitDB", "KillOnSightDB", "BigBookDB", "GuildyDB" }) do
        assert(type(rawget(env, name)) == "table", "missing saved root " .. name)
    end
    for _, name in ipairs({ "MytikasRecruit_Post", "MytikasRecruit_UI", "MytikasBigBook_UI" }) do
        assert(type(rawget(env, name)) == "function", "missing binding " .. name)
    end
    assert(env.MytikasVersion.prefix == "OMVER")
    local p = ns.Protocol
    assert(p.PREFIX == "GUILDY" and p.VERSION == 1 and p.MAX_PART == 250 and p.MAX_PARTS == 64)
    assert(p.Chunk("id", "data")[1] == "~id:1/1:data")
    local encoded = p.Encode("GEAR", { m = "Fixture" }, "2.4.1")
    local lib = p.Deflate()
    local wire = ns.json.decode(lib:DecompressDeflate(lib:DecodeForWoWAddonChannel(encoded)))
    assert(wire.p == 1 and wire.t == "GEAR" and wire.d.m == "Fixture" and wire.v == "2.4.1")
    print("Startup and contracts passed for " .. interface)
end

local env, ns, fire = loadAddon("fixture")
env.MytikasLoaded, env.Mytikas_Minimap = nil, nil
fire("ADDON_LOADED", "Mytikas")
fire("PLAYER_LOGIN")
local toggle = env.SlashCmdList.KILLONSIGHT
toggle("minimap")
assert(ns.db().minimap == false, "without Shell the legacy toggle still hides")
toggle("minimap")
assert(ns.db().minimap == true, "without Shell the legacy toggle still shows")
