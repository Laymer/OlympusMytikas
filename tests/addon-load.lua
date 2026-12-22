-- Run from the repository root with lua5.1 tests/addon-load.lua.
-- Loads every file the TOC lists into a stubbed WoW client, fires the login
-- events, and opens each tab of the 2.0 window. The checks:
--   * the TOC names the addon "Mytikas" and nothing says V2 any more
--   * every file loads and every login event handler runs without an error
--   * the Start here, Recruit and Kill on Sight pages build without error
--   * the slash commands and keybind globals exist, and /v2 is gone
--   * the minimap button drag saves its spot under the 1.x keys
local _, interface = ...
local ADDON = "Mytikas"
local dir = ADDON .. "/"

local function readAll(path)
    local f = assert(io.open(path, "rb"))
    local s = f:read("*a")
    f:close()
    return s
end

-- ---------------------------------------------------------------- the TOC
local toc = readAll(dir .. ADDON .. ".toc")
local version = assert(toc:match("## Version:%s*([^\r\n]+)"), "TOC has no version")
assert(toc:match("## IconTexture:%s*Interface\\AddOns\\Mytikas\\Media\\"),
    "IconTexture must point into Interface\\AddOns\\Mytikas")
local files = {}
for line in toc:gmatch("[^\r\n]+") do
    if not line:match("^%s*#") and line:match("%S") then
        files[#files + 1] = (line:gsub("\\", "/"):gsub("%s+$", ""))
    end
end
assert(#files > 0, "TOC lists no files")

-- Every texture or font path the code names must exist in the addon folder.
for _, file in ipairs(files) do
    if not file:match("^libs/") then
        local code = readAll(dir .. file)
        assert(not code:find("MytikasV2", 1, true), file .. " still names MytikasV2")
        for path in code:gmatch("Interface\\\\AddOns\\\\([%w_%-%.\\]+)") do
            local rel = path:gsub("\\\\", "/")
            assert(rel:sub(1, #ADDON + 1) == ADDON .. "/", file .. " points outside the addon: " .. path)
            rel = rel:sub(#ADDON + 2)
            if rel:sub(-1) ~= "/" then
                local found = false
                for _, ext in ipairs({ ".tga", ".ttf", ".blp", "" }) do
                    local h = io.open(dir .. rel .. ext, "rb")
                    if h then h:close(); found = true; break end
                end
                assert(found, file .. " names a missing file: " .. path)
            end
        end
    end
end

-- ---------------------------------------------------------------- the client
local chat, sends, timers, frames, missing = {}, {}, {}, {}, {}

local Widget = {}
local function noop() end
Widget.__index = function(_, key)
    if Widget[key] ~= nil then return Widget[key] end
    -- Missing child frames and state must be nil, not callable placeholders.
    if key:match("^Set") or key:match("^Enable") or key:match("^Register")
        or key:match("^Clear") or key:match("^Get") then return noop end
end

local function NewWidget(kind, name, parent)
    local w = setmetatable({ kind = kind, name = name, parent = parent, scripts = {},
        events = {}, children = {}, shown = true, width = 100, height = 20 }, Widget)
    if parent and type(parent) == "table" and parent.children then
        parent.children[#parent.children + 1] = w
    end
    frames[#frames + 1] = w
    return w
end

function Widget:CreateTexture() return NewWidget("Texture", nil, self) end
function Widget:CreateFontString() return NewWidget("FontString", nil, self) end
function Widget:RegisterEvent(e) self.events[e] = true end
function Widget:UnregisterEvent(e) self.events[e] = nil end
function Widget:UnregisterAllEvents() self.events = {} end
function Widget:IsEventRegistered(e) return self.events[e] == true end
function Widget:SetScript(name, fn) self.scripts[name] = fn end
function Widget:GetScript(name) return self.scripts[name] end
function Widget:HookScript(name, fn)
    local old = self.scripts[name]
    self.scripts[name] = function(...) if old then old(...) end return fn(...) end
end
function Widget:Show() self.shown = true end
function Widget:Hide() self.shown = false end
function Widget:SetShown(v) self.shown = v and true or false end
function Widget:IsShown() return self.shown end
function Widget:IsVisible() return self.shown end
function Widget:SetText(t) self.text = t end
function Widget:GetText() return self.text end
function Widget:SetFormattedText(fmt, ...) self.text = string.format(fmt, ...) end
function Widget:SetFont(path, size, flags) self.font = { path, size, flags }; return true end
function Widget:GetFont()
    if self.font then return self.font[1], self.font[2], self.font[3] end
    return "Fonts\\FRIZQT__.TTF", 12, ""
end
function Widget:SetParent(p) self.parent = p end
function Widget:GetParent() return self.parent end
function Widget:GetName() return self.name end
function Widget:GetChildren() return unpack(self.children) end
function Widget:GetRegions() return end
function Widget:SetWidth(v) self.width = v end
function Widget:SetHeight(v) self.height = v end
function Widget:SetSize(w, h) self.width, self.height = w, h end
function Widget:GetWidth() return self.width end
function Widget:GetHeight() return self.height end
function Widget:GetSize() return self.width, self.height end
function Widget:GetStringWidth() return 10 end
function Widget:GetStringHeight() return 10 end
function Widget:GetNumLines() return 1 end
function Widget:GetCenter() return 0, 0 end
function Widget:GetLeft() return 0 end
function Widget:GetRight() return 100 end
function Widget:GetTop() return 100 end
function Widget:GetBottom() return 0 end
function Widget:GetEffectiveScale() return 1 end
function Widget:GetScale() return 1 end
function Widget:SetFrameLevel(v) self.level = v end
function Widget:GetFrameLevel() return self.level or 1 end
function Widget:GetFrameStrata() return "MEDIUM" end
function Widget:GetObjectType() return self.kind end
function Widget:IsObjectType(t) return self.kind == t end
function Widget:GetTexture() return self.texture end
function Widget:SetTexture(t) self.texture = t; return true end
function Widget:GetNumPoints() return 1 end
function Widget:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
function Widget:IsMouseOver() return false end
function Widget:HasFocus() return false end
function Widget:GetNumber() return tonumber(self.text) or 0 end
function Widget:GetAlpha() return 1 end
function Widget:IsEnabled() return true end
function Widget:GetChecked() return self.checked end
function Widget:SetChecked(v) self.checked = v end
function Widget:GetValue() return self.value or 0 end
function Widget:SetValue(v) self.value = v end
function Widget:GetMinMaxValues() return 0, 1 end
function Widget:GetVerticalScroll() return 0 end
function Widget:GetVerticalScrollRange() return 0 end
function Widget:NumLines() return 0 end
function Widget:GetOwner() return nil end

local UIParent = NewWidget("Frame", "UIParent")
local Minimap = NewWidget("Minimap", "Minimap", UIParent)
local cursor = { 30, 40 }

local function band(a, b)
    local r, bitv = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + bitv end
        a, b, bitv = math.floor(a / 2), math.floor(b / 2), bitv * 2
    end
    return r
end
local function bor(a, b)
    local r, bitv = 0, 1
    while a > 0 or b > 0 do
        if a % 2 == 1 or b % 2 == 1 then r = r + bitv end
        a, b, bitv = math.floor(a / 2), math.floor(b / 2), bitv * 2
    end
    return r
end

local function metadata(name, key)
    assert(name == ADDON, "metadata asked for addon " .. tostring(name))
    if key == "Version" then return version end
end

local saved = {
    MytikasDB = { kosEnabled = true, lastTab = "recruit" },
    MytikasRecruitDB = {},
    KillOnSightDB = {},
}

local api = {
    -- saved variables
    MytikasDB = saved.MytikasDB,
    MytikasRecruitDB = saved.MytikasRecruitDB,
    KillOnSightDB = saved.KillOnSightDB,
    -- frames
    CreateFrame = function(kind, name, parent, template)
        local w = NewWidget(kind, name, parent)
        if template == "ButtonFrameTemplate" then
            w.Inset = NewWidget("Frame", nil, w)
            w.CloseButton = NewWidget("Button", nil, w)
        end
        if name then rawset(_G, "__frame_" .. name, w) end
        return w
    end,
    UIParent = UIParent, Minimap = Minimap, WorldFrame = NewWidget("Frame", "WorldFrame"),
    WorldMapFrame = NewWidget("Frame", "WorldMapFrame"),
    GameTooltip = NewWidget("GameTooltip", "GameTooltip"),
    ItemRefTooltip = NewWidget("GameTooltip", "ItemRefTooltip"),
    DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) chat[#chat + 1] = tostring(text) end },
    UISpecialFrames = {}, StaticPopupDialogs = {}, SlashCmdList = {},
    NUM_CHAT_WINDOWS = 1, RAID_CLASS_COLORS = {}, CLASS_ICON_TCOORDS = {},
    LOCALIZED_CLASS_NAMES_MALE = {}, FACTION_HORDE = "Horde", FACTION_ALLIANCE = "Alliance",
    GameFontNormal = {}, GameFontNormalSmall = {}, GameFontHighlight = {}, GameFontHighlightSmall = {},
    ChatFontNormal = {}, STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF",
    WOW_PROJECT_ID = 2, WOW_PROJECT_CLASSIC = 2, WOW_PROJECT_MAINLINE = 1,
    -- player and guild
    UnitName = function(u) if u == "player" then return "Tester", nil end end,
    UnitGUID = function(u) if u == "player" then return "Player-1-00000001" end end,
    UnitClass = function() return "Warrior", "WARRIOR", 1 end,
    UnitLevel = function() return 60 end,
    UnitRace = function() return "Human", "Human" end,
    UnitFactionGroup = function() return "Alliance", "Alliance" end,
    UnitIsPlayer = function() return true end,
    UnitIsDeadOrGhost = function() return false end,
    UnitExists = function(u) return u == "player" end,
    UnitIsUnit = function(a, b) return a == b end,
    GetRealmName = function() return "Fixture" end,
    GetNormalizedRealmName = function() return "Fixture" end,
    IsInGuild = function() return true end,
    GetGuildInfo = function() return "Olympus Mytikas", "Member", 3 end,
    GetNumGuildMembers = function() return 0, 0, 0 end,
    GuildRoster = noop, C_GuildInfo = { GuildRoster = noop },
    IsInGroup = function() return false end, IsInRaid = function() return false end,
    GetNumGroupMembers = function() return 0 end,
    IsInInstance = function() return false, "none" end,
    GetZoneText = function() return "Elwynn Forest" end,
    GetRealZoneText = function() return "Elwynn Forest" end,
    GetSubZoneText = function() return "" end,
    GetMoney = function() return 0 end,
    IsLoggedIn = function() return true end,
    GetLocale = function() return "enUS" end,
    GetBuildInfo = function() return "1.15.0", "0", "", interface or 11509 end,
    -- time
    GetTime = function() return 1000 end,
    GetServerTime = function() return 1800000000 end,
    time = os.time, date = os.date,
    C_DateAndTime = { GetCurrentCalendarTime = function() return { year = 2026, month = 12, monthDay = 9, hour = 12, minute = 0 } end },
    C_Timer = {
        After = function(_, fn) timers[#timers + 1] = fn end,
        NewTicker = function(_, fn) timers[#timers + 1] = fn; return { Cancel = noop } end,
        NewTimer = function(_, fn) timers[#timers + 1] = fn; return { Cancel = noop } end,
    },
    -- input
    GetCursorPosition = function() return cursor[1], cursor[2] end,
    IsShiftKeyDown = function() return false end, IsControlKeyDown = function() return false end,
    IsAltKeyDown = function() return false end, IsModifiedClick = function() return false end,
    GetModifierState = function() return false end,
    -- chat and addon messages
    SendChatMessage = function(...) sends[#sends + 1] = { ... } end,
    ChatFrame_AddMessageEventFilter = noop, ChatFrame_RemoveMessageEventFilter = noop,
    ChatFrame_OpenChat = noop, RaidNotice_AddMessage = noop, RaidWarningFrame = NewWidget("Frame"),
    PlaySound = noop, PlaySoundFile = noop, hooksecurefunc = noop,
    GetChannelName = function(n) return n, "Channel" .. tostring(n) end,
    C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return true end,
        IsAddonMessagePrefixRegistered = function() return true end,
        SendAddonMessage = function() return true end,
    },
    C_AddOns = { GetAddOnMetadata = metadata, IsAddOnLoaded = function(n) return n == ADDON end },
    GetAddOnMetadata = metadata,
    IsAddOnLoaded = function(n) return n == ADDON end,
    StaticPopup_Show = noop, StaticPopup_Hide = noop,
    -- maps and plates: the library wrappers fail closed when these return nothing
    C_Map = { GetBestMapForUnit = noop, GetMapInfo = noop, GetPlayerMapPosition = noop,
        GetMapChildrenInfo = noop, GetWorldPosFromMapPos = noop },
    C_NamePlate = { GetNamePlateForUnit = noop, GetNamePlates = function() return {} end },
    C_TooltipInfo = { GetUnit = noop },
    C_DeathRecap = { HasRecapEvents = function() return false end, GetRecapEvents = noop },
    C_InputInterfaceStyle = { GetCurrentStyle = function() return 0 end },
    CreateVector2D = function(x, y) return { x = x, y = y } end,
    -- WoW's Lua helpers
    strtrim = function(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end,
    strsplit = function(sep, s, limit)
        local out, start = {}, 1
        while true do
            if limit and #out == limit - 1 then out[#out + 1] = s:sub(start); break end
            local i, j = s:find(sep, start, true)
            if not i then out[#out + 1] = s:sub(start); break end
            out[#out + 1] = s:sub(start, i - 1)
            start = j + 1
        end
        return unpack(out)
    end,
    strjoin = function(sep, ...) return table.concat({ ... }, sep) end,
    strlen = string.len, strsub = string.sub, strfind = string.find, strmatch = string.match,
    strlower = string.lower, strupper = string.upper, strrep = string.rep, format = string.format,
    gsub = string.gsub, gmatch = string.gmatch,
    tinsert = table.insert, tremove = table.remove, sort = table.sort,
    wipe = function(t) for k in pairs(t) do t[k] = nil end return t end,
    floor = math.floor, ceil = math.ceil, abs = math.abs, max = math.max, min = math.min,
    random = math.random, mod = math.fmod,
    bit = { band = band, bor = bor },
    issecretvalue = function() return false end,
    securecall = function(fn, ...) return fn(...) end,
}
api.GameTooltip.NumLines = function() return 0 end

local env = setmetatable(api, { __index = function(_, key)
    local v = _G[key]
    if v == nil and type(key) == "string" then missing[key] = true end
    return v
end })
env._G = env
local originalPrint, originalAdd = env.print, env.DEFAULT_CHAT_FRAME.AddMessage

-- The map libraries have their own test (forever-map.lua). Here they are stand-ins.
local libs = {}
env.LibStub = setmetatable({
    NewLibrary = function(_, name) libs[name] = libs[name] or {}; return libs[name] end,
    GetLibrary = function(_, name) return libs[name] end,
}, { __call = function(self, name) return libs[name] end })

local function report(where, err)
    local names = {}
    for k in pairs(missing) do names[#names + 1] = k end
    table.sort(names)
    error(where .. ": " .. tostring(err) .. "\nundefined globals read: " .. table.concat(names, ", "), 0)
end

local ns = {}
for _, file in ipairs(files) do
    if not file:match("^libs/") then
        local chunk = assert(loadfile(dir .. file))
        setfenv(chunk, env)
        local ok, err = pcall(chunk, ADDON, ns)
        if not ok then report("loading " .. file, err) end
    end
end

local function fire(event, ...)
    for _, f in ipairs(frames) do
        if f.events[event] and f.scripts.OnEvent then
            local ok, err = pcall(f.scripts.OnEvent, f, event, ...)
            if not ok then report(event, err) end
        end
    end
end
-- Other suites can seed their own SavedVariables before the first event.
if ... == "fixture" then
    return env, ns, fire, Widget
end
-- A renamed/fresh install has no settings yet; unrelated addon events can
-- arrive before our own ADDON_LOADED. The enable check must not create or
-- replace settings before WoW restores them.
env.MytikasDB = nil
assert(env.Mytikas.Enabled(), "missing settings default KoS to enabled")
assert(env.MytikasDB == nil, "enable reads must not initialise saved variables")
fire("ADDON_LOADED", "AnotherAddon")
assert(env.MytikasDB == nil, "unrelated addon loads must not initialise settings")
fire("ADDON_LOADED", ADDON)
assert(type(env.MytikasDB) == "table", "own addon load initialises settings")
env.Mytikas.SetEnabled(false)
assert(not env.Mytikas.Enabled(), "explicit off is respected")
env.Mytikas.SetEnabled(true)
assert(env.Mytikas.Enabled(), "explicit on is respected")
env.MytikasDB = saved.MytikasDB
fire("ADDON_LOADED", ADDON)
assert(env.MytikasDB == saved.MytikasDB, "existing settings are preserved")
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD", true, false)

-- ---------------------------------------------------------------- checks
local OM = env.Mytikas
assert(type(OM) == "table", "the namespace is published as _G.Mytikas")
assert(OM == ns, "the namespace is the addon's own table")
assert(env.Mytikas2 == nil, "no Mytikas2 global remains")
assert(env.MytikasVersion and env.MytikasVersion.mine == version,
    "the version is read from the TOC: " .. tostring(env.MytikasVersion and env.MytikasVersion.mine))

local slashes = {}
for k, v in pairs(env) do
    if type(k) == "string" and k:match("^SLASH_") then slashes[v] = k:match("^SLASH_(.-)%d+$") end
end
for _, cmd in ipairs({ "/mytikas", "/omg", "/om", "/mytikas", "/kos" }) do
    local key = slashes[cmd]
    assert(key and type(env.SlashCmdList[key]) == "function", cmd .. " is registered")
end
assert(slashes["/v2"] == nil and slashes["/mytikas2"] == nil, "/v2 and /mytikas2 are gone")
assert(type(env.MytikasRecruit_Post) == "function" and type(env.MytikasRecruit_UI) == "function",
    "the 1.x keybind globals exist")

-- Open each tab and make sure its page built without the on-screen error card.
local function pageFailed()
    for _, f in ipairs(frames) do
        if type(f.text) == "string" and f.text:find("failed to build", 1, true) then return f.text end
    end
    for _, line in ipairs(chat) do
        if line:find("page error", 1, true) then return line end
    end
end
for _, tab in ipairs({ "guide", "recruit", "kos" }) do
    local ok, err = pcall(OM.Show, tab)
    if not ok then report("opening " .. tab, err) end
    local failed = pageFailed()
    assert(not failed, tab .. " page: " .. tostring(failed))
    assert(OM.UI.Current() == "mytikas" and OM.UI.IsShown(), tab .. " opens in the guild window")
    local close = OM.UI.frame.Close
    assert(close.OlyCloseMark:GetText() == "X" and close.scripts.OnClick, "visible close control")
    assert(saved.MytikasDB.lastTab == tab, tab .. " is remembered as the last tab")
end
local ok, err = pcall(env.SlashCmdList[slashes["/mytikas"]], "")
if not ok then report("/mytikas", err) end

-- The minimap button: a drag stores angle and radius under the 1.x keys.
local button = rawget(_G, "__frame_MytikasMinimap")
assert(button, "the minimap button is created at login")
assert(button.scripts.OnDragStart and button.scripts.OnDragStop, "the minimap button can be dragged")
button.scripts.OnDragStart(button)
cursor[1], cursor[2] = 0, 120
button.scripts.OnUpdate(button)
button.scripts.OnDragStop(button)
local db = saved.MytikasDB
assert(math.abs((db.minimapAngle or 0) - 90) < 0.001, "drag saves minimapAngle: " .. tostring(db.minimapAngle))
assert(math.abs((db.minimapRadius or 0) - 120) < 0.001, "drag saves minimapRadius: " .. tostring(db.minimapRadius))
for k in pairs(db) do
    assert(not tostring(k):match("^v2"), "no v2-prefixed saved key: " .. tostring(k))
end

-- The KoS pill switches the engine itself, not just the tab.
assert(OM.Enabled() == true, "KoS starts enabled")
OM.SetKosEnabled(false)
assert(OM.Enabled() == false and db.kosEnabled == false, "the OFF pill stops the KoS engine")
OM.SetKosEnabled(true)
assert(OM.Enabled() == true, "the ON pill starts it again")

-- /kos minimap hides and shows the one shell button.
local kos = env.SlashCmdList[slashes["/kos"]]
ok, err = pcall(kos, "minimap")
if not ok then report("/kos minimap", err) end
assert(db.minimap == false and not button.shown, "/kos minimap hides the button")
ok, err = pcall(kos, "minimap")
if not ok then report("/kos minimap", err) end
assert(db.minimap == true and button.shown, "/kos minimap shows it again")

-- Nothing posts by itself: logging in and opening pages sent no chat.
assert(#sends == 0, "no message was sent without a click")

-- Same account and saved data, different active characters.
local function identity(joined, name, rank, index)
    env.IsInGuild = function() return joined end
    env.GetGuildInfo = function() return name, rank, index end
    fire("PLAYER_GUILD_UPDATE", "player")
end
local home = "Olympus Mytikas"
identity(true, home, "Valar", 1)
OM.Show("officers")
assert(OM.HasLeadershipAccess() and db.lastTab == "officers")
identity(true, home, "Member", 4)
assert(not OM.HasLeadershipAccess() and not OM.CanManage() and db.lastTab == "guide")
OM.Show("officers")
assert(db.lastTab == "guide" and OM.Enabled())
identity(true, home, "Eru Iluvatar", 0)
assert(OM.HasLeadershipAccess() and OM.CanManage())
local store = OM.KosStore()
store.entries.example = {name="Example", kos=true}
local book = OM.BigBook.DB()
book.records.example = {name="Example", level=1}
for _, alt in ipairs({{false, nil, nil, 0}, {false, home, "Valar", 1},
                       {true, "Other", "Guild Master", 0}, {true, "Mytikas", "Valar", 1},
                       {true, nil, nil, 0}}) do
    identity(alt[1], alt[2], alt[3], alt[4])
    assert(not OM.HasGuildAccess() and not OM.HasLeadershipAccess() and not OM.CanManage())
    assert(not OM.Enabled() and not OM.UI.IsShown() and not button.shown)
    for _, key in ipairs({"guide", "officers", "kos", "book", "bank", "stats"}) do
        OM.Show(key)
        assert(not OM.UI.IsShown())
    end
    kos("list")
    OM.BigBook.Command("list")
    OM.UI.OpenGuildTab("blacklist")
    assert(not OM.UI.IsShown() and not OM.BigBook.Find("Example"))
    assert(#OM.BigBook.Sorted()==0 and #OM.KosList()==0 and not OM.KosStore().entries.example)
end
identity(true, home, nil, 0)
assert(not OM.HasLeadershipAccess())
identity(true, home, "Member", 0)
assert(not OM.HasLeadershipAccess())
identity(true, home, "Guild Master", 5)
assert(not OM.HasLeadershipAccess())
env.GetGuildInfo = function() error("unavailable") end
assert(not OM.HasGuildAccess() and not OM.HasLeadershipAccess())
identity(true, home, "Member", 3)
assert(OM.Enabled() and OM.KosStore().entries.example and OM.BigBook.Find("Example"))
-- Local party warnings, including late names and separately stored surnames.
do
    local party, size, sounds = {}, 2, 0
    env.UnitFullName = function(unit)
        if unit == "player" then return "Tester", "Smith" end
        if party[unit] then return unpack(party[unit]) end
    end
    env.GetNumGroupMembers = function() return size end
    env.SOUNDKIT = {RAID_WARNING=1}
    
    local clock=1
    env.GetTime=function() return clock end
    env.PlaySoundFile=function(path,channel)
        assert(path=="Interface\\AddOns\\Mytikas\\Media\\party-warning.ogg" and channel=="Master")
        sounds=sounds+1
        return true
    end
    env.PlaySound=function() sounds=sounds+100 end
    book.records.robin = {name="Robin", surname="Lake", level=4, reason="Took the loot"}
    local function warnings()
        local count = 0
        for _,line in ipairs(chat) do
            if line:find("Party warning:",1,true) then
                assert(line:find("Robin Lake",1,true) and line:find("4/5 - Avoid",1,true)
                    and line:find("Took the loot",1,true),line)
                count = count + 1
            end
        end
        return count
    end
    party.party1={"Robin","Hill"}
    fire("GROUP_ROSTER_UPDATE")
    assert(warnings()==0)
    party.party1={"Robin","Lake"}
    fire("GROUP_ROSTER_UPDATE")
    assert(warnings()==1 and sounds==1)
    party.party1=nil
    fire("GROUP_ROSTER_UPDATE")
    party.party1={"Robin","Lake"}
    for i=1,25 do fire("GROUP_ROSTER_UPDATE") end
    assert(warnings()==1)
    size=0
    fire("GROUP_ROSTER_UPDATE")
    size=2
    OM.Settings().blacklistAlert=false
    fire("GROUP_ROSTER_UPDATE")
    assert(warnings()==1)
    OM.Settings().blacklistAlert=true
    fire("GROUP_ROSTER_UPDATE")
    assert(warnings()==2 and sounds==1)
    clock=5
    size=0
    fire("GROUP_ROSTER_UPDATE")
    -- Join an existing party with a listed member in the second slot.
    size=3
    party.party1={"Robin","Hill"}
    party.party2={"Robin","Lake"}
    fire("GROUP_ROSTER_UPDATE")
    assert(warnings()==3 and sounds==2)
    -- They leave and later accept an invite to our existing party.
    size=2
    party.party2=nil
    fire("GROUP_ROSTER_UPDATE")
    clock=10
    assert(warnings()==3 and sounds==2)
    size=3
    party.party2={"Robin","Lake"}
    fire("GROUP_ROSTER_UPDATE")
    clock=15
    fire("GROUP_ROSTER_UPDATE")
    assert(warnings()==4 and sounds==3)
    identity(false, nil, nil, 0)
    fire("GROUP_ROSTER_UPDATE")
    assert(warnings()==4 and sounds==3 and #sends==0)
end
print("addon-load: OK (" .. #files .. " TOC files, version " .. version .. ")")

-- replay.sh runs the new fixture against both revisions. Confirm the
-- known legacy hooks on the historical builds, and forbid them going forward.
if version == "2.3.10" or version == "2.3.9" then
    assert(env.DEFAULT_CHAT_FRAME.AddMessage ~= originalAdd and env.print ~= originalPrint)
else
    identity(true, home, "Member", 3)
    local frame=env.DEFAULT_CHAT_FRAME
    -- Model the Classic OnUpdate sequence. Simulate refusal of protected
    -- iteration when the frame method was replaced by this addon.
    local function flush(line,frames)
        local pending={player=true}
        local start=#chat
        local failures=0
        for i=1,frames do
            if next(pending) then
                frame:AddMessage(line,1,1,0,1)
                if frame.AddMessage~=originalAdd then
                    failures=failures+1
                else
                    for key in next,pending do pending[key]=nil end
                end
            end
        end
        return #chat-start, failures
    end
    local left,e1=flush("Example Player has left the battle.",437)
    local joined,e2=flush("4 players have joined the battle.",194)
    print("Mock BG frames: leave notices",left,"join notices",joined,"blocked cleanups",e1+e2)
    assert(frame.AddMessage==originalAdd, "chat override: DEFAULT_CHAT_FRAME.AddMessage")
    assert(left==1 and joined==1 and e1+e2==0)
    assert(env.print==originalPrint, "chat override: print")
    local hidden=env.MytikasChat.hidden
    local n,h=#chat,#hidden
    for i=1,10000 do
        local line=i%2==0 and "4 players have joined the battle." or "Example Player has left the battle."
        frame:AddMessage(line,1,1,0,1)
        assert(chat[n+i]==line)
    end
    assert(#chat==n+10000 and #hidden==h)
    frame:AddMessage("[Arena] unrelated output")
    assert(chat[#chat]=="[Arena] unrelated output")
    n=#chat
    OM.Say("buffer test")
    OM.Print("guild feedback")
    assert(#chat==n and hidden[#hidden]:find("guild feedback",1,true))
    env.SlashCmdList[slashes["/omg"]]("hidden")
    assert(#chat>n and chat[#chat]:find("guild feedback",1,true))
    assert(frame.AddMessage==originalAdd and env.print==originalPrint)
    print("PASS: original chat functions, 10000 system lines, held output and replay")
end

if version ~= "2.3.11" and version ~= "2.3.10" and version ~= "2.3.9" then
do
    function Widget:Disable() self.disabled=true end
    identity(true, home, "Valar", 1)
    OM.Show("kos")
    local shell=assert(rawget(_G,"__frame_MytikasFrame"))
    for key,title in pairs({guide="Start here",recruit="Recruit",kos="Kill on Sight",officers="Leadership"}) do
        local b=shell.tabButtons[key]
        assert(b.Label:GetText()==title)
        b.Label:SetText("")
        OM.Show("kos")
        assert(b.Label:GetText()==title)
    end
    local store=OM.KosStore()
    local now=env.GetServerTime()
    local guid="Player-1-0A0A0A0A"
    local e={guid=guid,name="Example",class="MAGE",src="shared",kills=1,at=now,killAt=now,
        by="Witness",victims={"Witness"},claims={},reason="killed Witness",spot={at=now,kind="nearby",map=1,x=100,y=234}}
    store.entries[guid]=e
    store.deaths={}
    for i=1,100 do store.deaths[i]={at=now-90000-i,kguid="Player-1-11223344",kname="Older",vname="Witness",kclass="MAGE"} end
    assert(#OM.SortedDeaths(false)==100 and OM.SortedDeaths(false)[1].fromBoard)
    assert(not OM.SortedDeaths(false,true)[1].fromBoard)
    OM.ui.refreshFeed()
    assert(OM.ui.deaths[1].death.fromBoard and OM.ui.deaths[1].killer:GetText()=="Example")
    e.reason="added by Witness"
    assert(not OM.SortedDeaths(false)[1].fromBoard)
    e.reason="killed Witness"
    e.victims[2]="Other"
    assert(not OM.SortedDeaths(false)[1].fromBoard)
    e.victims[2]=nil
    local report="D~"..now.."~"..guid.."~MAGE~Example~Witness~Player-1-12341234"
    for i=1,3 do fire("CHAT_MSG_ADDON","KOS",report,"GUILD","Guildmate") end
    assert(store.deaths[1].at==now and store.deaths[2].at<now and #store.deaths==100)
    assert(not OM.SortedDeaths(false)[1].fromBoard)
    local click=OM.ui.actionBtns[6]:GetScript("OnClick")
    local registered=false
    env.C_ChatInfo.IsAddonMessagePrefixRegistered=function() return registered end
    env.C_ChatInfo.RegisterAddonMessagePrefix=function(p) registered=p=="KOS";return registered end
    OM.ui.feedOffset,OM.ui.mineOnly=10,true
    table.insert(OM.queue,1,"old")
    click()
    assert(registered and OM.queue[1]=="Q" and OM.queue[2]=="old")
    assert(OM.ui.feedOffset==0 and not OM.ui.mineOnly)
    click()
    assert(OM.queue[2]=="old")
    print("PASS: Sync re-registers, prioritizes one request and resets feed filters")
    print("PASS: navigation captions, full feed, missing report recovery, exclusions, real report precedence")
end

end

-- Raid Readiness: the tab builds and draws with the client's own calls behind it, on the client it is made for
-- and on others, and sends, inspects and posts nothing.
local before = { ["2.3.9"] = true, ["2.3.10"] = true, ["2.3.11"] = true, ["2.3.12"] = true }
assert(before[version] or ns.RaidReadiness, "Raid Readiness is part of every version after 2.3.12")
if ns.RaidReadiness then
    local DATA, UI = ns.RaidProfiles, OM.UI
    local errors, sent = {}, 0
    env.geterrorhandler = function() return function(e) errors[#errors + 1] = tostring(e) end end
    local function count() sent = sent + 1; return true end
    env.C_ChatInfo.SendAddonMessage, env.SendAddonMessage, env.NotifyInspect = count, count, count
    env.C_ChatInfo.SendAddonMessageLogged = count
    local posted = #sends
    identity(true, home, "Member", 3)

    -- the client's item calls, answered from the reference items
    local asked, cached, raw = {}, true, {}
    local LOC = { "HEAD", "NECK", "SHOULDER", "CLOAK", "CHEST", "WRIST", "HAND", "WAIST", "LEGS", "FEET", "FINGER", "TRINKET", "WEAPON", "RANGED" }
    for key, item in pairs(DATA.items) do
        local stats = { RESISTANCE0_NAME = (item.s.armor or 0) + (item.s.barmor or 0), ITEM_MOD_STAMINA_SHORT = item.s.sta or 0,
            ITEM_MOD_STRENGTH_SHORT = item.s.str or 0, ITEM_MOD_HIT_RATING_SHORT = item.s.hit or 0,
            ITEM_MOD_ATTACK_POWER_SHORT = item.s.ap or 0, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = item.dps or 0 }
        raw[item.id] = { stats = stats, loc = "INVTYPE_" .. (item.shield and "SHIELD" or item.two and "2HWEAPON" or LOC[item.kind]) }
    end
    local function id(link) return tonumber(tostring(link):match("item:(%d+)") or link) end
    local function info(link)
        local item = raw[id(link)]
        asked[id(link)] = (asked[id(link)] or 0) + 1
        if not item or not cached then return nil end
        return "Item " .. id(link), "item:" .. id(link), 3, 60, 60, "", "", 1, item.loc, 1, 1, 4, 1, 1
    end
    env.C_Item = { GetItemInfo = info, GetItemStats = function(link) return raw[id(link)] and raw[id(link)].stats end,
        IsItemDataCachedByID = function(i) return cached and raw[i] ~= nil end, RequestLoadItemDataByID = noop,
        GetItemInfoInstant = noop }
    env.GetItemInfo, env.GetItemStats = info, env.C_Item.GetItemStats

    local guild = assert(ns.GuildData())
    local roster, byName = {}, {}
    guild.gear, guild.talents = guild.gear or {}, guild.talents or {}
    local function member(name, class, profile, trees, level)
        local m = { name = name, key = ns.Names.Key(name), classFile = class, className = class, level = level or 60, online = false, rank = "Member", rankIndex = 3 }
        roster[#roster + 1], byName[m.key] = m, m
        local items = {}
        for slot, entry in pairs(profile and DATA.profiles[profile].pre[1] or {}) do
            items[slot] = { id = DATA.items[entry[1]].id, e = entry[2] or 0 }
        end
        if profile then guild.gear[m.key] = { ts = env.GetServerTime() - 3600, src = "seen", items = items } end
        guild.talents[m.key] = trees and { ts = 1, src = "seen", trees = trees } or nil
        return m
    end
    local me = member("Tester", "WARRIOR", "WARRIOR_PROT", { 5, 3, 43 })
    member("Aldra", "MAGE", "MAGE_FIRE", { 10, 41, 0 })
    member("Borin", "DRUID", "DRUID_BEAR", { 0, 40, 11 })
    member("Cedra", "PRIEST")
    member("Doran", "ROGUE", "ROGUE_COMBAT", nil, 40)
    -- roles picked by hand are forgotten with members who left, after two complete reads of the roster
    local rows = { "Tester", "Aldra" }
    env.GetNumGuildMembers = function() return #rows, #rows, #rows end
    env.GetGuildRosterInfo = function(i) return rows[i], "Member", 3, 60, "Mage", "", "", "", true, "", "MAGE" end
    env.GetGuildRosterLastOnline = function() return 0, 0, 0, 1 end
    guild.raidRoles = { [ns.Names.Key("Aldra")] = "MAGE_FIRE", [ns.Names.Key("Zeno")] = "MAGE_FROST" }
    ns.Roster.Scan()
    ns.Roster.Scan()
    assert(guild.raidRoles[ns.Names.Key("Zeno")], "other clients leave roles untouched")
    local originalBuild = env.GetBuildInfo
    env.GetBuildInfo = function() return "1.60.1", "0", "", 16001 end
    ns.Roster.Scan()
    env.GetBuildInfo = originalBuild
    assert(guild.raidRoles[ns.Names.Key("Aldra")] and not guild.raidRoles[ns.Names.Key("Zeno")], "roles of members who left go")
    guild.raidRoles = nil
    env.GetNumGuildMembers = function() return 0, 0, 0 end
    timers = {}

    ns.Roster.Members, ns.Roster.Me = function() return roster end, function() return me end
    ns.Roster.Find = function(name) return byName[ns.Names.Key(name)] end

    local function drain(rounds)
        for _ = 1, rounds do
            local due = timers
            timers = {}
            for _, fn in ipairs(due) do
                local ran, e = pcall(fn)
                if not ran then errors[#errors + 1] = tostring(e) end
            end
        end
    end
    timers = {} -- what login left waiting has its own tests
    ns.GameGear.WarmDone = function() return true end -- the warm-up after login is over
    sent = 0
    local function clean(where) assert(#errors == 0, where .. ": " .. tostring(errors[1])) end

    UI.OpenGuildTab("readiness")
    clean("opening on another client")
    local view = UI.TabView("readiness")
    assert(view and view.Refresh, "the tab was built")
    assert(#view.List.items == 0 and view.Empty.shown ~= false, "Classic Era: says it is not available")

    env.GetBuildInfo = function() return "1.60.1", "0", "", 16001 end
    for _, language in ipairs(ns.Locale.Languages()) do
        ns.Locale.Apply(language)
        view:Refresh()
        clean("drawing in " .. language)
        local missingText = {}
        for key in pairs(ns.LocaleTables.enUS) do
            if key:find("^RR_") and not ns.LocaleTables[language][key] then missingText[#missingText + 1] = key end
        end
        assert(#missingText == 0 and ns.LocaleTables[language].TAB_READINESS, language .. " lacks " .. table.concat(missingText, ", "))
    end
    ns.Locale.Apply("enUS")
    view:Refresh()
    assert(view.member == me, "the own character is shown first")
    assert(#view.List.items == 5, "all members are listed, scored or not")
    local redrawn, refresh = 0, view.Refresh
    view.Refresh = function(...) redrawn = redrawn + 1 return refresh(...) end
    drain(6)
    view.Refresh = refresh
    clean("scoring the guild")
    assert(redrawn > 0, "the open tab shows new scores by itself")
    for _, m in ipairs(roster) do assert(ns.GameReadiness.Peek(m), m.name .. " was looked at") end
    for _, m in ipairs(roster) do
        view.key = m.key
        view:Refresh()
        clean("showing " .. m.name)
        assert(view.member == m, m.name .. " is shown")
    end
    for _, sort in ipairs({ "score", "name", "age" }) do
        view.sort = sort
        view:Refresh()
        clean("sorting by " .. sort)
    end
    assert(view.List.items[1].m.name == "Aldra" or view.sort ~= "name")
    view.role = "tank"
    view:Refresh()
    for _, item in ipairs(view.List.items) do assert(DATA.profiles[item.entry.r.profile].role == "tank") end
    assert(#view.List.items >= 1, "a filter by role")
    view.role, view.query = nil, "aldr"
    view:Refresh()
    assert(#view.List.items == 1 and view.List.items[1].m.name == "Aldra", "a search by name")
    -- a slot that is not known shows as a range, also when both ends have the same label
    view.query, view.key = "", byName[ns.Names.Key("Aldra")].key
    guild.gear[view.key].items[2] = nil
    ns.Fire("GEAR", view.key)
    view:Refresh()
    local r = ns.GameReadiness.Peek(view.member).r
    assert(#r.unknown == 1 and r.low < r.high and view.Score:GetText():find("^%d+%-%d+$"), "an unknown slot shows a range")
    view.key = me.key
    assert(ns.GameReadiness.SetRole(me, "WARRIOR_FURY"))
    drain(3)
    assert(ns.GameReadiness.Get(me).r.profile == "WARRIOR_FURY" and guild.raidRoles[me.key] == "WARRIOR_FURY")
    clean("changing the role")

    -- items not at hand: guild-wide scoring asks for none of them
    ns.GameReadiness.guild = nil
    cached, asked = false, {}
    local far = member("Edda", "WARLOCK", nil, { 40, 11, 0 })
    guild.gear[far.key] = { ts = env.GetServerTime(), src = "relay", items = { [1] = { id = 99999901 }, [16] = { id = 99999902 } } }
    ns.GameReadiness.Start(roster)
    drain(4)
    assert(not asked[99999901] and not asked[99999902], "no item is asked from the server for the guild list")
    clean("items that are not there")

    view:Refresh()
    clean("drawing while items load")
    local game = ns.GameReadiness
    local oldCombat = env.InCombatLockdown
    local was = game.misses
    local panel = game.panel
    panel:Hide()
    ns.Fire("READINESS")
    ns.Fire("ROSTER")
    drain(3)
    assert(game.misses == was, "no hidden redraw or batch")
    panel:Show()
    cached = true
    view.key = me.key
    view:Refresh()
    local roleTip = view.Role:GetScript("OnEnter")
    assert(roleTip, "role tooltip ready on first hover")
    local row = view.List.rows[1]
    assert(row and row.Age:GetWidth() >= 52, "age has room")
    local clicked, whispered = nil, nil
    local oldMenu, oldWhisper, oldShift = UI.MemberMenu, UI.Whisper, env.IsShiftKeyDown
    UI.MemberMenu = function(m) clicked = m end
    UI.Whisper = function(name) whispered = name end
    env.IsShiftKeyDown = function() return true end
    row:GetScript("OnMouseUp")(row, "RightButton")
    row:GetScript("OnMouseUp")(row, "LeftButton")
    assert(clicked == row.item.m and whispered == clicked.name and not row.member, "menu and whisper")
    UI.MemberMenu, UI.Whisper, env.IsShiftKeyDown = oldMenu, oldWhisper, oldShift
    view.sort = "name"
    view:Refresh("ROSTER")
    assert(view.List.items[1].m.name == "Aldra", "same-version roster redraw")
    env.InCombatLockdown = function() return true end
    was = game.misses
    view:Refresh("ROSTER")
    assert(not view.member and #view.List.items == 0 and game.misses == was, "combat clears stale roster")
    env.InCombatLockdown = oldCombat
    drain(3)
    assert(view.member == me, "resumes when combat ends")
    view.Search:SetText("Aldra")
    view.query = "Aldra"
    ns.Anon.Enable(true)
    ns.Fire("GUILD")
    assert(view.Search:GetText() == "" and view.query == "" and not view.member and not row.item
        and row.Name:GetText() == "" and #view.List.items == 0, "anonymous view retains no search or roster")
    ns.Anon.Enable(false)
    ns.Fire("GUILD")
    assert(view.Search:IsShown(), "search returns after anonymity")
    clean("privacy and combat")
    assert(sent == 0 and #sends == posted, "Raid Readiness sent, inspected or posted " .. sent .. " times")
    print("PASS: Raid Readiness builds in " .. #ns.Locale.Languages() .. " languages, filters, keeps roles, sends nothing")
end
