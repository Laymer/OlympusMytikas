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

-- Raid readiness with a made-up guild: every member scored from nothing (cold), everything already known (warm: the
-- whole list looked up, filtered and sorted), and one member's new gear in a scored guild. Offline CPU time and
-- allocations of Lua code only: no frames, no item loading, no client.
print("\nRaid readiness | N | cold ms | ms/member | cold kB | warm ms | one update ms | cache hits warm | largest step ms")
local RN = {}
for _, name in ipairs({"Names","Stats","Gear","StatWeights","Upgrades","Talents","RaidProfiles","RaidReadiness"}) do
    assert(loadfile("Mytikas/Guild/Core/"..name..".lua"))("Mytikas", RN)
end
local timers, guildData = {}, {gear={}, talents={}}
GetBuildInfo = function() return "1.60.1", "0", "", 16001 end
GetTime = os.clock
C_Timer = {After=function(_, fn) timers[#timers+1]=fn end}
RN.Perf = {Call=function(_, _, fn, ...) return fn(...) end}
RN.Try = function(fn, ...) if fn then return fn(...) end end
RN.SafeCall = function(fn, ...) fn(...) return true end
RN.IsSecret, RN.AnySecret = function() return false end, function() return false end
RN.On, RN.Fire, RN.Now = function() end, function() end, function() return 1000000 end
local handlers = {}
RN.On = function(name, fn) handlers[name] = fn end
RN.Anon, RN.Stress = {on=false}, {on=false}
RN.HasGuildAccess, RN.GuildData = function() return true end, function() return guildData end
local byName, infos = {}, {}
RN.Roster = {Me=function() end, Find=function(name) return byName[name] end}
local DATA, fixtures = RN.RaidProfiles, dofile("tests/raid-readiness-data.lua").items
for _, item in pairs(fixtures) do infos[item[1]] = {equipLoc=item[2]} end
RN.GameGear = {WarmDone=function() return true end, IsGone=function() return false end,
    CachedItemInfo=function(id) return infos[id] end, ItemInfo=function(id) return infos[id] end,
    ItemStats=function(item)
        return fixtures[item.s and (item.id..":"..item.s) or item.id][3]
    end}
assert(loadfile("Mytikas/Guild/Game/RaidReadiness.lua"))("Mytikas", RN)
local Game, people = RN.GameReadiness, {}
Game.panel = {IsVisible=function() return true end}
local function median(list) table.sort(list) return list[math.ceil(#list/2)] end
for _, size in ipairs({50, 100, 500, 1000}) do
    for i=#people+1,size do
        local name = DATA.order[i % #DATA.order + 1]
        local p, items, trees = DATA.profiles[name], {}, {5, 5, 5}
        trees[p.tree] = 41
        for slot, entry in pairs(p[i % 2 == 0 and "pre" or "raid"][1]) do
            local item = DATA.items[entry[1]]
            items[slot] = {id=item.id, s=item.suffix, e=entry[2] or 0, original=entry[2]}
        end
        people[i] = {key="player"..i, name="Player"..i, classFile=p.class, level=60}
        byName[people[i].name] = people[i]
        guildData.gear[people[i].key] = {ts=999000, src="seen", items=items}
        guildData.talents[people[i].key] = {ts=1, trees=trees}
    end
    local cold, kb, warm, one, step, hits = {}, {}, {}, {}, {}, 0
    for round=1,15 do
        Game.guild = nil -- forgets every result
        Game.Check()
        collectgarbage() collectgarbage("stop")
        local memory, start, worst = collectgarbage("count"), os.clock(), 0
        Game.Start(people)
        while #timers > 0 do
            local due = timers
            timers = {}
            for _, fn in ipairs(due) do
                local from = os.clock()
                fn()
                worst = math.max(worst, os.clock()-from)
            end
        end
        cold[round], kb[round], step[round] = (os.clock()-start)*1000, collectgarbage("count")-memory, worst*1000
        collectgarbage("restart")
        for _, m in ipairs(people) do
            local entry = assert(Game.Peek(m))
            assert(#entry.r.unknown == 0 and entry.status == "score", m.classFile)
        end
        local before, misses = Game.hits, Game.misses
        start = os.clock()
        for _=1,10 do
            local list = {}
            for _, m in ipairs(people) do list[#list+1] = Game.Get(m) end
            table.sort(list, function(a, b) if a.r.low ~= b.r.low then return a.r.low > b.r.low end return a.key < b.key end)
        end
        warm[round] = (os.clock()-start)*100
        hits = (Game.hits-before)/((Game.hits-before)+(Game.misses-misses))
        start = os.clock()
        for i=1,50 do
            local head = guildData.gear[people[i].key].items[1]
            head.e = head.e == 0 and (head.original or 0) or 0
            handlers.GEAR(people[i].key)
            Game.Get(people[i])
        end
        assert(Game.misses - misses == 50 and hits == 1)
        one[round] = (os.clock()-start)*20
        timers = {}
    end
    print(("readiness | %d | %.2f | %.4f | %.0f | %.2f | %.3f | %.0f%% | %.2f"):format(size, median(cold), median(cold)/size,
        median(kb), median(warm), median(one), 100*hits, median(step)))
end
