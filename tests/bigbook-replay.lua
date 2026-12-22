-- Isolated guild, synthetic pages and a fresh module on each simulated reload.
local event, access, changes, sent, timers, messages
function CreateFrame()
    return {
        RegisterEvent = function() end,
        SetScript = function(_, k, f) assert(k == "OnEvent"); event = f end,
    }
end
function time() return 100 end
function GetTime() return 1.125 end
function UnitName() return "Writer" end
function IsInGuild() return access end
C_Timer = { After = function(_, f) timers[#timers + 1] = f end }
C_ChatInfo = {
    SendAddonMessage = function(prefix, msg, channel)
        sent[#sent + 1] = {prefix, msg, channel}
    end,
}

local function drain()
    local i = 1
    while timers[i] do
        assert(i < 100, "timer loop")
        timers[i]()
        i = i + 1
    end
    timers = {}
    local wire = {}
    for j, packet in ipairs(sent) do
        assert(packet[1] == "BOG1" and packet[3] == "GUILD")
        wire[j] = packet[2]
    end
    sent = {}
    return wire
end

local function login(saved, allowed, beforeLogin)
    BigBookDB, access, changes, sent, timers, messages = saved, allowed ~= false, 0, {}, {}, {}
    local om = {
        HasGuildAccess = function() return access end,
        GameBlacklist = {QueuePartyCheck = function() changes = changes + 1 end},
        Say = function(text) messages[#messages + 1] = text end,
    }
    assert(loadfile("Mytikas/BigBook.lua"))("Mytikas", om)
    if beforeLogin then beforeLogin(om.BigBook) end
    event(nil, "PLAYER_LOGIN")
    return om.BigBook
end

local function report(ts, by, reason)
    return table.concat({"A", ts, by or "Writer", "Sample", "", "2", "MAGE", "", "", reason or "Reason"}, "\t")
end

local function forgive(ts)
    return "F\t" .. ts .. "\tWriter\tsample"
end

-- A newer page survives a stale deletion, even across a fresh login sync.
local book = login()
local t1, t2 = "0000000009.999", "0000000010.100"
local note = "N\t10.2\tWriter\tSample\tEvidence"
assert(book.ApplyRecord({name="Sample", level=2, class="mage", by="Writer",
    reason="Reason", short="Local", ts=t2}))
assert(book.Receive(note) and book.Select("Sample"))
local page, sorted = book.Find("Sample"), book.Sorted()
event(nil, "CHAT_MSG_ADDON", "BOG1", forgive(t1), "GUILD")
assert(book.Find("Sample") == page and book.State.selected == "sample", "stale forgiveness removed newer page")
assert(not BigBookDB.removed.sample, "stale tombstone saved")
assert(not book.Receive(report("10.1")) and not book.Receive(note))
assert(page.short == "Local" and #page.notes == 1 and changes == 2 and sorted == book.Sorted())
assert(#drain() == 0, "received changes echoed to guild")
book = login(BigBookDB)
assert(book.Find("Sample").short == "Local" and book.Find("Sample").notes[1].text == "Evidence")
local wire = drain()
assert(#wire == 2 and wire[1] == report(t2) and wire[2] == note, "unexpected reload snapshot")
for _, msg in ipairs(wire) do assert(not book.Receive(msg)) end
assert(changes == 0 and book.Find("Sample").short == "Local")

-- Reversing delivery gives the same page. Ties go to forgiveness.
book = login()
assert(book.Receive(forgive("9")) and not book.Receive(report("8")))
assert(book.Receive(report("10")) and not BigBookDB.removed.sample)
assert(not book.Receive(report(t1)))
assert(book.Receive(forgive("10.000")) and not book.Find("Sample"))
assert(not book.Receive(forgive("10")) and not book.Receive(forgive("9")))
assert(not book.Receive(report("10")) and changes == 3)
book = login(BigBookDB)
wire = drain()
assert(not book.Find("Sample") and #wire == 1 and wire[1] == "F\t10.000\t\tsample")
assert(book.Receive(report(t2)))
assert(not book.Receive(forgive("")) and not book.Receive(forgive("malformed")))
assert(not book.Receive(report("oops")) and not book.Receive("A\t20\tWriter\tSample"))
event(nil, "CHAT_MSG_ADDON", "BOG1", forgive("20"), "PARTY")
assert(book.Find("Sample").ts == t2)

-- Conflicting reports with the same clock tick converge in either order.
local a, b, c = report("10", "A", "Z"), report("10", "B", "A"), report("10", "B", "B")
for _, order in ipairs({{a,b,c}, {c,b,a}}) do
    book = login()
    for _, msg in ipairs(order) do book.Receive(msg) end
    assert(book.Find("Sample").by == "B" and book.Find("Sample").reason == "B")
end

-- Repair happens silently, only after access is available. Positional rows
-- compete with canonical keys using the same clock and author rules.
local saved = {
    records = {
        {name="Sample-Realm", ts=10, level="9", reason="Line\nbreak", surname={},
            notes={false, {text={}}, [5]={text="Note", ts=10, by="Writer"}}},
        sample={name="Sample", ts="9", level=2},
        legacy={name="Legacy", reason="Missing level"},
        tie={name="Tie", ts=10},
        past={name="Past", ts=9},
        bad=false, bogus={name={}},
    },
    removed = {Sample=9, tie="0000000010.000", past=10, invalid={}, [1]=20},
}
book = login(saved, false)
assert(#drain() == 0 and saved.records[1] and saved.removed.Sample == 9)
assert(not book.ApplyRecord({name="Denied",ts=20}) and not book.Receive(forgive("20")))
assert(not book.Note("Sample", "Denied") and not book.Forgive("Sample") and changes == 0)
access = true
assert(#book.Sorted() == 2 and not saved.records[1] and not saved.removed.sample)
assert(saved.removed.past == "10" and saved.removed.tie and not saved.removed.invalid)
page = book.Find("Sample")
assert(page.level == 5 and page.surname == "" and page.ts == "10" and page.reason == "Line break", "legacy page repair")
assert(#page.notes == 1 and page.notes[1].ts == "10" and book.Find("Legacy").level == 1)
book.Command("list")
assert(#messages == 3 and changes == 0 and #drain() == 0)
book = login(saved)
wire = drain()
assert(#wire == 5 and book.Find("Sample").ts == "10" and not book.Find("Tie") and not book.Find("Past"))
assert(book.Receive(forgive("11")) and not book.Find("Sample"))
book = login(saved)
assert(not book.Find("Sample"))
access = false
assert(#drain() == 1, "queued records sent after access loss")
assert(#login("broken").Sorted() == 0)

-- The first slash command can precede PLAYER_LOGIN.
book = login({records={false, {name="Legacy"}}}, true, function(early)
    early.Command("list")
    assert(#early.Sorted() == 1 and early.Find("Legacy").level == 1)
end)
assert(#drain() == 1)

-- Rapid clicks may share a clock tick. Explicitly stale edits must never
-- delete or broadcast, including through the bulk clear command.
book = login()
assert(book.Add({name="Sample", level=4, reason="Initial"}))
assert(book.SetLevel("Sample", 2) and book.Find("Sample").level == 2)
assert(book.Forgive("Sample") and book.Add({name="Sample", level=1}))
assert(#drain() == 4)
assert(book.Receive(report("0000000100.999")) and not book.Forgive("Sample"))
assert(book.Receive(report("101")))
assert(not book.Forgive("Sample") and not book.SetLevel("Sample", 3))
book.Command("clear yes")
assert(book.Find("Sample").ts == "101" and #drain() == 0)

-- Repeated local actions crossing the millisecond boundary still advance.
function GetTime() return 1.999 end
book = login()
assert(book.Add({name="Sample", level=2}))
assert(book.SetLevel("Sample", 3))
assert(book.SetLevel("Sample", 1))
assert(book.Forgive("Sample") and #drain() == 4)

print("bigbook-replay: OK (ordering, reload, legacy repair, permissions and BOG1)")
