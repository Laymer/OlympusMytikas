-- Real manifest and client adapters with synthetic guild access and no server.
local loadAddon = assert(loadfile("tests/addon-load.lua"))
local barrow, hyjal, lair = "barrow-deeps", "hyjal-summit", "onyxias-lair"
local tab = "raidguide"
local roles = { "all", "tank", "melee", "ranged", "healer" }

local function fixture(interface)
    local env, ns, fire, Widget = loadAddon("fixture", interface)
    assert(ns.RaidGuideData and ns.RaidGuideData.raids, "guide data absent from manifest")
    local UI, errors = ns.UI, {}
    env.geterrorhandler = function() return function(e) errors[#errors + 1] = tostring(e) end end
    local function clean()
        assert(#errors == 0, "caught UI error " .. table.concat(errors, "\n"))
    end
    -- addon-load's generic widgets have no anchoring or lifecycle. Model the
    -- actual content insets and synchronous show/hide callbacks for the host.
    local create = Widget.CreateTexture
    function Widget:CreateTexture(name, layer, ...)
        local widget = create(self, name, layer, ...)
        widget.drawLayer = layer
        return widget
    end
    function Widget:SetAllPoints(target) self.fill = target or self.parent end
    function Widget:SetPoint(...) self.anchor = { ... } end
    function Widget:SetClipsChildren(value) self.clipsChildren = value end
    function Widget:GetWidth()
        if UI.frame and self == UI.frame.Content then return UI.frame.width - 22 end
        return self.fill and self.fill:GetWidth() or self.width
    end
    function Widget:GetHeight()
        if UI.frame and self == UI.frame.Content then return UI.frame.height - 74 end
        return self.fill and self.fill:GetHeight() or self.height
    end
    function Widget:GetSize() return self:GetWidth(), self:GetHeight() end
    function Widget:Show()
        if self.shown then return end
        self.shown = true
        if self.scripts.OnShow then self.scripts.OnShow(self) end
    end
    function Widget:Hide()
        if not self.shown then return end
        self.shown = false
        if self.scripts.OnHide then self.scripts.OnHide(self) end
    end
    function Widget:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
    function Widget:Disable() self.disabled = true end
    function Widget:AddLine() end
    env.InCombatLockdown = function() return false end
    env.UIParent:SetSize(4000, 2400)
    fire("ADDON_LOADED", "Mytikas")
    fire("PLAYER_LOGIN")
    fire("PLAYER_ENTERING_WORLD", true, false)
    ns.Settings().width, ns.Settings().height = 1130, 560
    clean()
    return env, ns, Widget, clean
end

local function locales(ns)
    local required = "ALL EVERYONE TANK MELEE RANGED HEALER MAP WIPE WHOLE MANUAL SCALE SINGLE VERIFIED " ..
        "UNKNOWN UNPLACED ENTRY ORDER BRING WAYPOINT FAILED UNSUPPORTED NO_ART ANY LISTED OPTIONAL AIR GROUND FEAR " ..
        "BODY GHOST MOUNTED FLEE BURN LIGHT DARK ORBS ADVANCE HUMAN RAVEN SPIDER LIZARD WILD FIRE FROST"
    local languages = ns.Locale.Languages()
    assert(#languages == 8)
    for _, code in ipairs(languages) do
        local t = ns.LocaleTables[code]
        assert(rawget(t, "TAB_RAIDGUIDE"), "guide locale missing " .. code .. " tab")
        for suffix in required:gmatch("%S+") do
            local value = rawget(t, "RG_" .. suffix)
            assert(type(value) == "string" and value:find("%S"), "guide locale missing " .. code .. " RG_" .. suffix)
        end
        local formats = {}
        for spec in t.RG_VERIFIED:gmatch("%%.") do formats[#formats + 1] = spec end
        assert(table.concat(formats) == "%s%d", "guide placeholder order " .. code)
    end
end

local function pages(ns)
    local expected, actual = {}, ns.RaidGuide.Pages()
    local function add(raid, boss, phase)
        expected[#expected + 1] = { raid = raid, boss = boss, phase = phase }
    end
    for _, raid in ipairs(ns.RaidGuideData.raids) do
        add(raid.id)
        for _, section in ipairs(raid.sections) do
            for _, slug in ipairs(section.bosses) do
                for i in ipairs(ns.RaidGuideData.encounters[slug].phases) do add(raid.id, slug, i) end
            end
        end
    end
    assert(#actual == #expected and #actual >= 26, "page enumeration count")
    for i, e in ipairs(expected) do
        local a = actual[i]
        assert(a.raid == e.raid and a.boss == e.boss and (not e.phase or a.phase == e.phase) and a.role == "all",
            "page enumeration order " .. i)
    end
    return expected
end

local function selection(core)
    local saved = { raid = lair, boss = "onyxia", role = "healer", phase = 3 }
    local current = core.Resolve(saved, 2981)
    assert(current.raid == hyjal, "current raid wins")
    assert(not current.boss, "cross-raid boss on opening")
    assert(saved.raid == lair and saved.boss == "onyxia" and saved.role == "healer", "opening overwrote settings")
    local state = core.Resolve(saved)
    assert(state.raid == lair and state.boss == "onyxia", "saved raid restored")
    assert(not core.Resolve({ raid = barrow, boss = "onyxia" }).boss, "cross-raid boss restored")
    assert(not core.Select(current, { boss = "onyxia" }).boss, "cross-raid boss selected")
    assert(state.role == "healer", "saved role restored")
    assert(state.phase == 1 and not state.hover)
    local invalid = core.Resolve({ raid = "gone", boss = "missing", role = "other" })
    assert(invalid.raid == barrow and not invalid.boss and invalid.role == "all")
    local first = core.Resolve({ raid = barrow, boss = "chillhowl", role = "tank" })
    first.phase, first.hover = 2, { role = "ranged" }
    local nextBoss = core.Select(first, { boss = "elder-tangleclaw" })
    assert(nextBoss.boss == "elder-tangleclaw" and nextBoss.phase == 1 and not nextBoss.hover, "boss phase reset")
    assert(first.phase == 2 and first.hover and first.boss == "chillhowl", "selection mutated input")
    assert(not core.Select(first, { raid = hyjal }).boss and not core.Select(first, { map = true }).boss)
end

local function command(commands, id)
    for _, c in ipairs(commands) do if c.id == id then return c end end
end

local function hasText(commands, text)
    for _, c in ipairs(commands) do if c.text == text then return c end end
end

local function drawing(ns)
    local core, data = ns.RaidGuide, ns.RaidGuideData
    local function draw(s, w, h) return core.Draw(s, w or 1108, h or 486, ns.L) end
    local raid = data.raids[1]
    local placement = raid.heads.chillhowl
    raid.heads.chillhowl = false
    local map = draw(core.Resolve({ raid = barrow }))
    assert(command(map, "unplaced:chillhowl") and not command(map, "map:chillhowl"), "unknown placement")
    raid.heads.chillhowl = placement
    local badges = { "1", "A1", "A2", "A3", "B1", "B2", "B3", "C1", "C2", "C3", "11", "12", "13" }
    local summit, index = draw(core.Resolve({ raid = hyjal })), 0
    for _, section in ipairs(data.raids[2].sections) do
        for _, slug in ipairs(section.bosses) do
            index = index + 1
            assert(badges[index] == data.raids[2].badges[slug] and hasText(summit, badges[index]), "badge ordering " .. slug)
        end
    end
    assert(index == #badges)
    local state = core.Resolve({ raid = lair, boss = "onyxia", role = "healer" })
    for _, size in ipairs({ {1108,486}, {1578,826}, {1108,826}, {1898,486}, {3978,2326} }) do
        local w, h = unpack(size)
        local side = math.min(h - 72, w - 694)
        local room
        for _, c in ipairs(draw(state, w, h)) do if c.asset == "onyxia" then room = c end end
        assert(room and room.x == 0 and room.y == 72 + (h - 72 - side) / 2 and room.w == side and room.h == side,
            "room geometry " .. w .. "x" .. h)
    end
    -- Isolate evidence, missing information and cross-highlighting from edits
    -- to published tactics. Both links use different roles and area numbers.
    local phase = data.encounters.onyxia.phases[1]
    local lines, spots, zones = phase.lines, phase.spots, phase.zones
    phase.lines = {
        { role = "all", text = "Stay alert." },
        { role = "tank", text = "Hold here.", n = { 1 }, single = true },
        { role = "melee", text = "Move here.", n = { 2 } },
        { role = "ranged", unknown = true },
        { role = "healer", text = "Heal." },
    }
    phase.spots = {
        { role = "tank", tag = "MT", at = { 0.3, 0.4 } },
        { role = "melee", tag = "M", at = { 0.7, 0.5 } },
        { role = "healer", tag = "H", at = { 0.3, 0.8 } },
    }
    phase.zones = {
        { n = 1, shape = "circle", at = { 0.3, 0.5 }, r = 0.15, kind = "danger" },
        { n = 2, shape = "circle", at = { 0.7, 0.6 }, r = 0.15, kind = "go" },
    }
    local cmds = draw(state)
    local function marks(list)
        local count = 0
        for _, c in ipairs(list) do if c.text == "?" then count = count + 1 end end
        return count
    end
    phase.lines[2].single = false
    assert(marks(cmds) == 1 + marks(draw(state)), "single source marker")
    assert(hasText(cmds, ns.L.RG_UNKNOWN), "unknown role")
    for i, role in ipairs(roles) do
        local line = command(cmds, "line:" .. i)
        assert(line and line.role == role and line.alpha > 0 and
            ((line.alpha == 1) == (role == "all" or role == "healer")), "highlight rows " .. role)
    end
    local hovered = core.Select(state, { hover = command(cmds, "line:2") })
    local fromLine = draw(hovered)
    assert(command(fromLine, "zone:1").alpha == 1 and command(fromLine, "zone:2").alpha < 1 and
        command(fromLine, "spot:1").alpha == 1 and command(fromLine, "spot:2").alpha < 1, "line to map")
    local fromMap = draw(core.Select(state, { hover = command(cmds, "zone:2") }))
    assert(command(fromMap, "line:3").alpha == 1 and command(fromMap, "line:2").alpha < 1 and
        command(fromMap, "line:1").alpha == 1, "map to line")
    local restored = draw(core.Select(hovered, { hover = false }))
    assert(command(restored, "line:5").alpha == 1 and command(restored, "line:2").alpha < 1, "hover restoration")
    phase.lines, phase.spots, phase.zones = lines, spots, zones
    local checked = {}
    for _, page in ipairs(core.Pages()) do
        for _, c in ipairs(draw(page)) do
            if c.asset and not checked[c.asset] then
                local path = core.AssetPath(c.asset):gsub("\\", "/"):gsub("^Interface/AddOns/", "")
                if not path:match("%.tga$") then path = path .. ".tga" end
                local file = assert(io.open(path, "rb"), "guide asset path " .. path)
                file:close()
                checked[c.asset] = true
            end
        end
    end
    for slug in pairs(data.encounters) do assert(checked[slug], "missing room " .. slug) end
end

local function instance(env, id, kind)
    local calls = 0
    env.GetInstanceInfo = function()
        calls = calls + 1
        return "Fixture", kind or "raid", 1, "Normal", 40, 0, false, id, 40
    end
    return function() return calls end
end

local function instances(env, game)
    for _, id in ipairs({ 3052, 2981, 249 }) do
        instance(env, id)
        assert(game.CurrentRaid() == id, "raid instance ID " .. id)
    end
    instance(env, 249, "party")
    assert(game.CurrentRaid() == nil, "invalid instance result for party")
    instance(env, 249)
    env.issecretvalue = function(value) return value == 249 end
    assert(game.CurrentRaid() == nil, "invalid instance result for hidden ID")
    env.issecretvalue = function() return false end
    for _, id in ipairs({ 9999, "249", 0/0, false }) do
        instance(env, id)
        assert(game.CurrentRaid() == nil, "invalid instance result " .. tostring(id))
    end
    env.GetInstanceInfo = function() error("unavailable") end
    assert(game.CurrentRaid() == nil, "invalid instance result on failure")
end

local function heads(env, game)
    local frame = env.CreateFrame("Frame")
    local model = env.CreateFrame("PlayerModel", nil, frame)
    local target = { initials = frame:CreateFontString(), portrait = frame:CreateTexture(), model = model }
    local npc = { id = 10184, displayID = 8570 }
    env.SetPortraitTextureFromCreatureDisplayID = function(tex, id) tex.display = id end
    assert(game.Head(target, npc, "ON") == "portrait" and target.portrait.display == 8570 and
        target.portrait:IsShown() and not target.initials:IsShown(), "display portrait")
    function model:SetCreature(id) self.creature = id end
    function model:GetModelFileID() return self.fileID end
    model.fileID = 23
    env.SetPortraitTextureFromCreatureDisplayID = function() error("unavailable") end
    assert(game.Head(target, npc, "ON") == "model" and model.creature == 10184 and
        model:IsShown() and not target.initials:IsShown() and not target.portrait:IsShown(), "model fallback")
    assert(game.Head(target, { id = 1 }, "XY") == "model" and model.creature == 1, "model fallback without display")
    model.fileID = nil
    game.Head(target, npc, "ON")
    local callback = model:GetScript("OnModelLoaded")
    assert(callback and target.initials:IsShown(), "pending model shows letters")
    model.SetCreature = function() return false end
    assert(game.Head(target, { id = 2 }, "ZZ") == "initials" and target.initials:IsShown() and
        target.initials:GetText() == "ZZ" and not model:IsShown(), "initials fallback")
    model.fileID = 43
    callback(model)
    assert(target.initials:IsShown() and target.initials:GetText() == "ZZ" and not model:IsShown(), "stale model callback")
    model.GetModelFileID = false -- mask the stub fallback for missing getters
    model.SetCreature = function() end
    assert(game.Head(target, npc, "ON") == "initials" and target.initials:IsShown(), "letters until load event")
    model:GetScript("OnModelLoaded")(model)
    assert(not target.initials:IsShown() and model:IsShown(), "loaded portrait replaces letters")
    target.model = nil
    assert(game.Head(target, {}, "XX") == "initials" and target.initials:GetText() == "XX", "initials fallback without model")
end

local function waypoints(env, game)
    local entry = { mapID = 1445, at = { 52, 77 } }
    local sent, access = {}, env.IsInGuild
    local function point(mapID, x, y) return { uiMapID = mapID, position = { x = x, y = y } } end
    env.UiMapPoint = { CreateFromCoordinates = point }
    env.C_Map.SetUserWaypoint = function(p) sent[#sent + 1] = p return true end
    local function can(id) return id == 1445 end
    env.C_Map.CanSetUserWaypointOnMap = can
    assert(game.CanWaypoint(entry) and #sent == 0, "waypoint needs a click")
    env.IsInGuild = function() return false end
    assert(not game.CanWaypoint(entry) and not game.Waypoint(entry) and #sent == 0, "waypoint permission revoked")
    env.IsInGuild = access
    env.UiMapPoint.CreateFromCoordinates = function(...)
        env.IsInGuild = function() return false end
        return point(...)
    end
    assert(not game.Waypoint(entry) and #sent == 0, "waypoint permission before dispatch")
    env.IsInGuild = access
    env.UiMapPoint.CreateFromCoordinates = point
    env.C_Map.CanSetUserWaypointOnMap = function() return false end
    assert(not game.Waypoint(entry) and #sent == 0, "waypoint permission on map")
    env.C_Map.CanSetUserWaypointOnMap = can
    for _, at in ipairs({ false, { 101, 50 }, { 0/0, 20 }, { -1, 3 }, { "52", 77 } }) do
        assert(not game.Waypoint({ mapID = 1445, at = at }), "invalid waypoint coordinates")
    end
    env.UiMapPoint.CreateFromCoordinates = function() return point(1445, 0, 0) end
    assert(not game.Waypoint(entry) and #sent == 0, "invalid waypoint result")
    env.UiMapPoint.CreateFromCoordinates = point
    assert(game.Waypoint(entry) and #sent == 1 and sent[1].uiMapID == 1445 and
        sent[1].position.x == 0.52 and sent[1].position.y == 0.77, "waypoint coordinates")
    env.C_Map.SetUserWaypoint = function() error("unavailable") end
    assert(not game.Waypoint(entry), "waypoint failed setter")
    env.C_Map.SetUserWaypoint = nil
    assert(not game.CanWaypoint(entry), "waypoint missing API")
end

local function traffic(env, ns)
    local roster, network = 0, 0
    local function request() roster = roster + 1 end
    local function send() network = network + 1 end
    env.GuildRoster, env.C_GuildInfo.GuildRoster, ns.Roster.Request = request, request, request
    env.SendChatMessage, env.SendAddonMessage, env.NotifyInspect = send, send, send
    env.C_ChatInfo.SendAddonMessage, env.C_ChatInfo.SendAddonMessageLogged = send, send
    env.C_ChatInfo.SendChatMessage, env.GetItemInfo, env.GetItemStats = send, send, send
    env.C_Item = { GetItemInfo = send, GetItemStats = send, RequestLoadItemDataByID = send, GetItemInfoInstant = send }
    return function()
        assert(roster == 0, "guide roster request")
        assert(network == 0, "guide network traffic")
    end
end

local function captures(env, ns, view, expected)
    local UI, settings = ns.UI, ns.Settings()
    local queue, shots = {}, {}
    env.C_Timer.After = function(delay, fn) queue[#queue + 1] = { delay, fn } end
    local function drain()
        local budget = 1000
        while #queue > 0 do
            local due = queue
            queue = {}
            table.sort(due, function(a, b) return a[1] < b[1] end)
            for _, item in ipairs(due) do
                budget = budget - 1
                assert(budget > 0, "screenshot timer never stopped")
                item[2]()
            end
        end
    end
    local function unchanged()
        local s = settings.raidGuide
        return s and s.raid == lair and s.boss == "onyxia" and s.role == "melee" and not s.hover and not s.phase
    end
    env.Screenshot = function()
        local s = view.state
        shots[#shots + 1] = { raid = s.raid, boss = s.boss, phase = s.phase, role = s.role,
            visible = UI.IsShown() and UI.Current() == tab, unchanged = unchanged() }
    end
    view:Act({ raid = lair })
    view:Act({ boss = "onyxia" })
    view:Act({ role = "melee" })
    view:Act({ phase = 2 })
    assert(unchanged())
    env.SlashCmdList.GUILDY("shots raids")
    drain()
    assert(#shots == #expected, "guide captures count")
    for i, e in ipairs(expected) do
        local shot = shots[i]
        assert(shot.visible and shot.raid == e.raid and shot.boss == e.boss and shot.role == "all" and
            (not e.phase or shot.phase == e.phase) and shot.unchanged, "guide captures page " .. i)
    end
    assert(not UI.raidShots and unchanged() and view.state.boss == "onyxia" and
        view.state.role == "melee" and view.state.phase == 2, "shot cleanup")
    shots = {}
    UI.TakeRaidShots()
    env.SlashCmdList.GUILDY("shots stop")
    drain()
    assert(#shots == 0 and not UI.raidShots and unchanged(), "shot cancellation")
    assert(not ns.Anon.on, "shot anonymity restored")
    UI.TakeRaidShots()
    view.state.phase = 999
    drain()
    assert(#shots == 0 and not UI.raidShots and unchanged(), "wrong shot page")
    local preview = view.Preview
    view.Preview = function(self, state)
        if state and state.role == "all" then error("failed render") end
        return preview(self, state)
    end
    assert(not UI.TakeRaidShots() and not UI.raidShots, "failed shot render")
    drain()
    assert(#shots == 0 and not UI.raidShots and view.state.phase == 2, "failed shot render cleanup")
    view.Preview = preview
    UI.SelectTab("mytikas")
    settings.startTab, settings.leftTab = "last", "mytikas"
    UI.TakeRaidShots()
    assert(UI.raidShots, "guide capture from another tab")
    local access = env.IsInGuild
    env.IsInGuild = function() return false end
    drain()
    assert(#shots == 0 and not UI.raidShots and unchanged() and settings.leftTab == "mytikas", "shot access lost")
    env.IsInGuild = access
end

local function registration(ns)
    local tabs = ns.UI.GuildTabs()
    local registered = false
    for i, t in ipairs(tabs) do
        if t.key == "readiness" then registered = tabs[i + 1] and tabs[i + 1].key == tab end
    end
    assert(registered, "guide priority after readiness")
end

local function painter(view)
    local checked = 0
    for i, c in ipairs(view.commands) do
        local widget = view.widgets[i]
        local anchor = widget and widget.anchor
        assert(anchor and anchor[1] == "TOPLEFT" and anchor[4] == c.x and anchor[5] == -c.y and
            widget:GetWidth() == c.w and widget:GetHeight() == c.h, "painter coordinates " .. i)
        if c.kind == "text" then assert(widget:GetText() == c.text, "painted text " .. i) end
        checked = checked + 1
    end
    assert(checked > 10, "painter coordinates missing")
end

-- Clipping composites the entire subtree at the canvas's frame level.
-- A high level on a child alone cannot lift it above a sibling of the canvas.
local function mapLayers(view, raid)
    local card, art, marker
    for i, c in ipairs(view.commands) do
        if c.layer == 1 and c.kind == "rect" and c.x == 0 then card = view.widgets[i] end
        if c.asset == raid then art = view.widgets[i] end
        if c.canvas and c.kind == "head" then marker = view.widgets[i] end
    end
    assert(card and art and art:GetParent():GetFrameLevel() == card:GetParent():GetFrameLevel() + 1,
        "raid map above card " .. raid)
    local canvas = art:GetParent()
    while canvas and not canvas.clipsChildren do canvas = canvas:GetParent() end
    assert(canvas and canvas:GetFrameLevel() > card:GetParent():GetFrameLevel(),
        "clipped map behind card " .. raid)
    assert(marker and marker:IsVisible() and marker:GetParent():GetParent() == canvas
        and marker:GetParent():GetFrameLevel() > art:GetParent():GetFrameLevel(), "map marker above art " .. raid)
    return art
end

local function mapArt(env, ns, Widget, view)
    -- Some clients bind the texture without returning a success flag.
    local setter = Widget.SetTexture
    function Widget:SetTexture(path) self.texture = path end
    local art
    for _, raid in ipairs({ hyjal, lair, barrow }) do
        local path = ns.RaidGuide.AssetPath(raid, true):gsub("\\", "/"):gsub("^Interface/AddOns/", "")
        assert(path == "Mytikas/Media/raidmaps/" .. raid .. ".tga" and io.open(path, "rb"):close(),
            "uncompressed map path")
        view:Act({ raid = raid })
        art = mapLayers(view, raid)
        assert(art:IsVisible() and art:GetTexture() == ns.RaidGuide.AssetPath(raid) and not view.message:IsShown(),
            "raid map binding without a return value " .. raid)
    end
    Widget.SetTexture = setter

    local fallback
    for _, widget in ipairs(art:GetParent().children) do
        if widget:GetTexture() == ns.RaidGuide.AssetPath(barrow, true) then fallback = widget end
    end
    assert(fallback and fallback ~= art and fallback:IsVisible(), "uncompressed map missing")
    assert(fallback.drawLayer == "BACKGROUND" and art.drawLayer == "ARTWORK", "map fallback layer")
    function art:SetTexture() return false end
    view:Act({ raid = lair })
    assert(fallback:IsVisible() and fallback:GetTexture() == ns.RaidGuide.AssetPath(lair, true)
        and not art:IsShown() and not view.message:IsShown(), "uncompressed map on failed binding")
    art.SetTexture = nil
    view:Act({ boss = "onyxia" })
    assert(not fallback:IsShown(), "stale map behind room")
    view:Act({ raid = barrow })
    function fallback:SetTexture() return false end

    -- Reuse the same widget for another raid. Failed setters must hide the
    -- previous raid and leave the new one eligible for a retry.
    local function unavailable(reason)
        view:Act({ raid = hyjal })
        assert(not art:IsShown() and view.message:IsShown() and view.message:GetText() == ns.L.RG_NO_ART,
            "raid map rejected " .. reason)
    end
    function art:SetTexture() end
    unavailable("stale path")
    function art:SetTexture(path) self.texture = path return false end
    unavailable("false")
    function art:SetTexture() error("unavailable") end
    unavailable("setter error")
    local secret, lookup = env.issecretvalue, env.GetFileIDFromPath
    env.issecretvalue = function(value) return value == true end
    function art:SetTexture() return true end
    unavailable("secret result")
    local path = ns.RaidGuide.AssetPath(hyjal)
    env.issecretvalue = function(value) return value == path end
    function art:SetTexture() end
    unavailable("secret path")
    env.issecretvalue = secret
    function art:GetTexture() error("unreadable") end
    unavailable("getter error")
    art.GetTexture = nil
    env.GetFileIDFromPath = function(requested) if requested == path then return 42 end end
    art.texture = 41
    unavailable("stale file ID")
    function art:SetTexture() self.texture = 42 end
    view:Refresh()
    assert(art:IsVisible() and not view.message:IsShown(), "raid map binding by file ID")
    art.SetTexture, fallback.SetTexture, env.GetFileIDFromPath = nil, nil, lookup
end

local function browsing(env, ns, Widget, clean, expected)
    local UI, settings = ns.UI, ns.Settings()
    local shell, recruit = env.SlashCmdList.MYTIKAS, env.SlashCmdList.MYTIKASOM
    local access, open = env.IsInGuild, UI.OpenGuildTab
    local attempted = false
    env.IsInGuild = function() return false end
    UI.OpenGuildTab = function(...) attempted = true return open(...) end
    shell("raid")
    recruit("raid")
    assert(not attempted and not UI.IsShown(), "unauthorized guide command")
    env.IsInGuild, UI.OpenGuildTab = access, open
    local quiet = traffic(env, ns)
    local saved = { raid = lair, boss = "onyxia", role = "ranged" }
    settings.raidGuide = saved
    local calls = instance(env, 3052)
    shell("raid")
    assert(UI.IsShown() and UI.Current() == tab, "shell raid command")
    clean()
    local view = UI.TabView(tab)
    assert(view.state.raid == barrow and not view.state.boss and settings.raidGuide == saved)
    assert(calls() == 1, "opening instance count")
    quiet()
    shell("guide")
    assert(UI.Current() == "mytikas" and env.MytikasDB.lastTab == "guide", "start here command")
    local prior, reactivated = UI.TabView("mytikas"), false
    local show = prior.OnShow
    prior.OnShow = function(...) reactivated = true return show(...) end
    UI.Hide()
    instance(env, 0, "none")
    recruit("  RaID ")
    assert(UI.Current() == tab and UI.IsShown(), "recruit raid command")
    assert(not reactivated, "prior tab activated")
    prior.OnShow = show
    assert(view.state.raid == lair and view.state.boss == "onyxia" and view.state.role == "ranged", "outside raid restoration")
    clean()
    local draws, draw = 0, ns.RaidGuide.Draw
    ns.RaidGuide.Draw = function(...) draws = draws + 1 return draw(...) end
    for _, event in ipairs({ "ROSTER", "PROFESSIONS", "CHAT", "GUILD" }) do view:Refresh(event) end
    assert(draws == 0, "unrelated redraw")
    local oldCombat, oldDead = env.InCombatLockdown, env.UnitIsDeadOrGhost
    env.InCombatLockdown = function() return true end
    env.UnitIsDeadOrGhost = function() return true end
    view:Refresh()
    assert(view.state and view.state.boss == "onyxia" and view.commands and #view.commands > 10 and draws > 0,
        "combat and death")
    env.InCombatLockdown, env.UnitIsDeadOrGhost = oldCombat, oldDead
    ns.RaidGuide.Draw = draw
    local reads = instance(env, 2981)
    for _, language in ipairs(ns.Locale.Languages()) do
        ns.Locale.Apply(language)
        view:Refresh()
        assert(hasText(view.commands, ns.L.RG_HEALER), "language switch " .. language)
        painter(view)
    end
    ns.Locale.Apply("enUS")
    UI.frame:SetSize(1600, 900)
    UI.frame:GetScript("OnSizeChanged")(UI.frame, 1600, 900)
    painter(view)
    view:Act({ map = true })
    local texture = Widget.SetTexture
    function Widget:SetTexture(path)
        if type(path) == "string" and path:find("onyxia", 1, true) then return false end
        return texture(self, path)
    end
    view:Act({ boss = "onyxia" })
    assert(view.message:IsShown() and view.message:GetText() == ns.L.RG_NO_ART and
        hasText(view.commands, ns.L.RG_HEALER), "missing guide art")
    Widget.SetTexture = texture
    view:Act({ role = "tank" })
    assert(view.state.role == "tank" and settings.raidGuide.role == "tank" and not view.message:IsShown())
    view:Act({ map = true })
    assert(not view.state.boss and not settings.raidGuide.boss and settings.raidGuide.raid == lair)
    view:Act({ boss = "onyxia" })
    view:Act({ raid = barrow })
    assert(not settings.raidGuide.boss and settings.raidGuide.raid == barrow)
    mapArt(env, ns, Widget, view)
    assert(reads() == 0, "opening instance count during browsing")
    view:Act({ raid = lair })
    view:Act({ boss = "onyxia" })
    env.IsInGuild = function() return false end
    view:Act({ phase = 2 })
    view:Act({ role = "healer" })
    assert(view.state.phase == 1 and settings.raidGuide.role == "tank" and view.state.role == "tank", "revoked guide selection")
    env.IsInGuild = access
    local select = ns.RaidGuide.Select
    ns.RaidGuide.Select = function(...)
        env.IsInGuild = function() return false end
        return select(...)
    end
    view:Act({ role = "healer" })
    assert(settings.raidGuide.role == "tank", "selection permission before save")
    ns.RaidGuide.Select = select
    env.IsInGuild = access
    quiet()
    clean()
    UI.Hide()
    env.CommunitiesFrame = env.CreateFrame("Frame", nil, env.UIParent)
    local requests = 0
    ns.Roster.Request = function() requests = requests + 1 end
    shell("raid")
    assert(UI.Current() == tab and UI.IsShown() and UI.frame:GetParent() == env.CommunitiesFrame and requests == 0,
        "host already visible")
    clean()
    captures(env, ns, view, expected)
    quiet()
    clean()
end

-- Every seed visits all three raids, including a round trip through a boss.
-- Vary the host size, language, raid order and texture behavior independently.
local function transitions(ns, Widget)
    local seed = tonumber(os.getenv("MYTIKAS_MAP_SEED")) or 1
    local UI, raids, languages = ns.UI, ns.RaidGuideData.raids, ns.Locale.Languages()
    local view = UI.OpenGuildTab(tab)
    local setter = Widget.SetTexture
    local mode, target
    function Widget:SetTexture(path)
        if target and path == target then
            if mode == 1 then self.texture = nil return true end -- accepted but blank
            if mode == 2 then return false end
        end
        return setter(self, path)
    end
    for i = 1, #raids do
        local raid = raids[(seed + i) % #raids + 1]
        local section = raid.sections[seed % #raid.sections + 1]
        local boss = section.bosses[seed % #section.bosses + 1]
        local w, h = 1130 + (seed * 73 + i) % 791, 560 + (seed * 37 + i) % 521
        ns.Locale.Apply(languages[(seed + i) % #languages + 1])
        UI.frame:SetSize(w, h)
        UI.frame:GetScript("OnSizeChanged")(UI.frame, w, h)
        assert(view:Act({raid = raid.id}) and view:Act({boss = boss}), "map navigation")
        target = ns.RaidGuide.AssetPath(raid.id)
        mode = (math.floor(seed / 3) + i) % 3
        assert(view:Act({map = true}) and not view.state.boss, "return to map")
        local art = mapLayers(view, raid.id)
        assert(art and art:IsVisible() == (mode ~= 2) and not view.message:IsShown(), "map visibility")
        local backup
        for _, widget in ipairs(art:GetParent().children) do
            if widget:GetTexture() == ns.RaidGuide.AssetPath(raid.id, true) then backup = widget end
        end
        assert(backup and backup:IsVisible() and backup:GetWidth() == art:GetWidth()
            and backup:GetHeight() == art:GetHeight() and backup.anchor[4] == art.anchor[4]
            and backup.anchor[5] == art.anchor[5], "map fallback placement")
        mode = 0
    end
    Widget.SetTexture = setter
end

for _, interface in ipairs({ 11509, 16001, 20506 }) do
    local env, ns, Widget, clean = fixture(interface)
    local game = ns.GameRaidGuide
    registration(ns)
    locales(ns)
    if interface == 16001 then
        local expected = pages(ns)
        selection(ns.RaidGuide)
        drawing(ns)
        instances(env, game)
        heads(env, game)
        waypoints(env, game)
        browsing(env, ns, Widget, clean, expected)
        transitions(ns, Widget)
    else
        local UI = ns.UI
        UI.OpenGuildTab(tab)
        local view = UI.TabView(tab)
        for _, language in ipairs(ns.Locale.Languages()) do
            ns.Locale.Apply(language)
            view:Refresh()
            assert(not game.Supported() and view.message:IsShown() and view.message:GetText() == ns.L.RG_UNSUPPORTED
                and not (view.commands and view.commands[1]), "unsupported explanation " .. interface .. " " .. language)
        end
        assert(not ns.Settings().raidGuide)
    end
    clean()
    print("Raid Guide passed for " .. interface)
end
