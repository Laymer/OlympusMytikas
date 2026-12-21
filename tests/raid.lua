local ns, guild = {}, {}
for _, name in ipairs({"Names", "EventRoles", "Stats", "Gear"}) do
    assert(loadfile("Mytikas/Guild/Core/" .. name .. ".lua"))("Mytikas", ns)
end
local roles, key = ns.EventRoles, "MC@500"
local now, effects = 100, {}
local function apply(role, ts, by, editor)
    local entry = {k=key, n="Robin Lake", r=role, ts=ts, by=by or "Robin Lake"}
    return roles.Apply(guild, entry, now, function(actor, member, event)
        assert(member == entry.n and event == key)
        effects[#effects+1] = actor
        return editor
    end, 500)
end
assert(apply("dps", 90))
assert(not apply("melee", 91))
assert(not apply("tank", 92, "Guest"))
assert(apply("tank", 93, "Leader", true))
assert(not apply("heal", 92))
assert(not apply("heal", now + roles.FUTURE + 1))
assert(roles.Get(guild, key, "ROBIN LAKE") == "tank")
assert(not roles.Get(guild, "Onyxia@500", "Robin Lake"))
assert(apply("auto", 94))
assert(not roles.Get(guild, key, "Robin Lake"))
assert(table.concat(effects, ",") == "Guest,Leader")

local cache, timers = {}, {}
local rec = {items={[17]={id=42}}}
local function redraw()
    local set, count = ns.Gear.Unenchanted(rec, function(id) return cache[id] end)
    assert(count == (set[17] and 1 or 0))
    return count
end
timers[101] = function() cache[42] = "INVTYPE_SHIELD" end
assert(redraw() == 0)
now = now + 1
timers[now]()
assert(redraw() == 1)
rec.items[17].e = 5
assert(redraw() == 0)
print("raid: OK")
