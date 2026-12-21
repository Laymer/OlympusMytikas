-- Run from a clean checkout with lua5.1 scripts/bench.lua
local ns, members, event = {}, {}, {}
for _, name in ipairs({"Stats","Gear","EventRoles","Grid","Census"}) do
    assert(loadfile("Mytikas/Guild/Core/"..name..".lua"))("Mytikas", ns)
end
function CreateFrame() return {RegisterEvent=function() end, SetScript=function() end} end
function GetNumGuildMembers() return #members end
function GetGuildRosterInfo(i) return members[i].n, "Valar", 1 end
local file = assert(io.open("Mytikas/RankDragons.lua"))
local source = file:read("*a")
file:close()
local function rank(code)
    Mytikas, MytikasDB = {}, {}
    assert(loadstring(code))()
    return Mytikas.RankDragons.RefreshRoster
end
local original = rank(source)
local experiment = source
local function replace(pattern, replacement)
    local count
    experiment, count = experiment:gsub(pattern, replacement)
    assert(count == 1, pattern)
end
replace("local map, names = {}, {}", "local map, names, n = {}, {}, 0")
replace("map%[key%] = { rank", "if not map[key] then n=n+1 end map[key] = { rank")
replace("local n = 0%s+for _ in pairs%(map%) do n = n %+ 1 end", "")
local trial = rank(experiment)
local guild = {eventRoles={["MC@500"]=event}}
local rec = {items={[17]={id=42}}}
local function lookup() return "INVTYPE_SHIELD" end
local function gear()
    for i=1,#members do ns.Gear.Unenchanted(rec, lookup) end
end
local function sample(fn, times)
    collectgarbage()
    local before = collectgarbage("count")
    local start = os.clock()
    for i=1,times do fn() end
    local elapsed = (os.clock()-start)*1000
    collectgarbage()
    return elapsed, (collectgarbage("count")-before)*1024
end
local function report(label, a, b, times)
    local data = {{},{}}
    for i=1,30 do
        for j=0,1 do
            local k = (i+j)%2+1
            local ms, bytes = sample(k==1 and a or b, times)
            data[k][i] = ms
            data[k].bytes = (data[k].bytes or 0)+bytes
        end
    end
    for k,d in ipairs(data) do
        table.sort(d)
        print(("%s | %d | %d | %d | %.3f | %.3f | %.3f | %.0f"):format(
            label,#members,times,k,(d[15]+d[16])/2,d[29],d[23]-d[8],d.bytes/30))
    end
end
for _,size in ipairs({40, 500, 1000}) do
    for i=#members+1,size do
        local n = "Player"..i.." Lake"
        members[i]={n=n, online=true, level=60, y=i,h=1}
        event[n]={n=n,by=n,ts=i,r="dps"}
    end
    assert(original()==size and trial()==size)
    local times = math.ceil(2000/size)
    report("rank",original,trial,times)
    for name,fn in pairs({
        roster=function() ns.Census.Compute(members,30) end,
        layout=function() ns.Grid.Rows(members) end,
        sync=function() ns.EventRoles.Wire(guild) end,
        gear=gear
    }) do report(name,fn,fn,times) end
end
