-- Load real TOC chunks with isolated synthetic saves, including the migration flags.
local function client()
    return assert(loadfile("tests/addon-load.lua"))("fixture")
end

local function board(migrated, outsider)
    local env, om, fire = client()
    local guid, now = "Player-1-0A0B0C0D", env.GetServerTime()
    local bounty = { guid=guid, name="Example", funded=10000, want=10000, fundedAt=now, fundedBy="Other" }
    local settled = { guid="Player-1-11112222", name="Closed", paid=true, funded=30000,
        victims=false, claims="bad" }
    local old = { guid="Player-1-22223333", name="Older", victims={"First",false,[4]="Last"},
        claims={{name="Scout",at=now},false,[4]={name="Witness",at=now}} }
    local entries = { [guid]=bounty, [settled.guid]=settled, [old.guid]=old }
    local saved = env.KillOnSightDB
    saved.scopes = { [om.Scope()]={entries=entries} }
    saved.v120Migrated, saved.v146Migrated = migrated, migrated
    env.IsInGuild = function() return not outsider end
    fire("ADDON_LOADED", "Mytikas")
    fire("PLAYER_LOGIN")
    if outsider then
        assert(not bounty.claims and not settled.victims and not saved.v120Migrated,
            "a character outside the guild migrated another character's board")
        outsider = false
        fire("PLAYER_GUILD_UPDATE", "player")
    end
    assert(om.KosStore().entries == entries)
    assert(type(bounty.claims) == "table" and type(bounty.victims) == "table",
        "legacy lists missing after login")
    assert(type(settled.claims) == "table" and type(settled.victims) == "table" and settled.funded == 30000,
        "settled rows retain historical amounts")
    assert(om.RowFor(old, true):find("~First,Last~Scout@"..now..",Witness@"..now.."~1~", 1, true),
        "valid list members must survive malformed neighbors in order")
    local clean = {guid=guid,name="Example",victims={"Witness"},claims={{name="Hunter",at=now}},
        cutPct=30,refundDays=30}
    local wire = "E~"..guid.."~0~0~0~0~0~~Example~~~Witness~Hunter@"..now..
        "~1~30~~0~~0~~0~30~0~0~0~0~0~0~0~~0~~0~0~0~0~0"
    assert(om.RowFor(clean,true) == wire, "valid KoS wire changed")
    assert(om.RowFor({guid=guid,name="Empty"},false), "missing lists break row construction")
    local parts = {}
    env.C_ChatInfo.SendAddonMessage = function(prefix, part, channel)
        assert(prefix == "KOS" and channel == "GUILD")
        parts[#parts+1] = part:gsub("^C%d+:%d+:%d+:", "")
        return true
    end
    assert(om.SendDigest(true))
    for i=1,10 do om.Pump() end
    assert(table.concat(parts):find(om.RowFor(bounty,true,true),1,true), "legacy digest missing from dispatch")
    fire("PARTY_KILL", "Player-1-99999999", guid)
    assert(not bounty.paid and #bounty.claims == 0, "another player's kill counted")
    -- A stale row can also arrive after login.
    bounty.claims = nil
    fire("PARTY_KILL", env.UnitGUID("player"), guid)
    assert(bounty.paid and #bounty.claims == 1 and bounty.claims[1].name == "Tester",
        "the player's claim was silently lost")
    fire("PARTY_KILL", env.UnitGUID("player"), guid)
    local store = om.KosStore()
    assert(#store.board.ledger == 1 and store.bank.pool == 7000 and store.bank.cut == 3000,
        "the monthly ledger must receive exactly one credit")
    assert(not om.ApplyBoardCredit(store.board.ledger[1]) and #store.board.ledger == 1, "duplicate bounty reward")
    env.IsInGuild = function() return false end
    assert(not om.Entry(guid) and #om.KosList() == 0 and not next(om.db().scopes),
        "revoked access exposes the board")
end

local function pages()
    local env, om, fire, widget = client()
    function widget:SetEnabled(v) self.enabled = v end
    local errors = {}
    env.geterrorhandler = function() return function(e) errors[#errors+1] = tostring(e) end end
    fire("ADDON_LOADED", "Mytikas")
    fire("PLAYER_LOGIN")
    local rec = assert(om.BigBook.Add({name="Example",level=3}))
    rec.level, rec.by, rec.date = 0, nil, nil
    om.UI.OpenGuildTab("blacklist")
    local view = assert(om.UI.TabView("blacklist"), table.concat(errors, "\n"))
    local function expect(level, text, label, active)
        rec.level = level
        view:Refresh()
        local row = assert(view.List.rows[1])
        assert(row.Cells.level:GetText() == text.." - "..label, "wrong list label")
        row:GetScript("OnMouseUp")(row,"LeftButton")
        local card = view.Detail
        assert(card:IsShown() and card.Level:GetText() == text.."/5  -  "..label, "wrong detail label")
        assert(card.Up.enabled == (active and level < 5) and card.Down.enabled == (active and level > 1),
            "invalid level actions")
        assert(card.Meta:GetText() == "", "missing author should be omitted")
        if not active then
            card.Up:GetScript("OnClick")(card.Up)
            assert(om.BigBook.Find(rec.name) == rec and rec.level == level, "unknown level was changed")
        end
        view:CloseDetail()
    end
    expect(0,"0","Unknown",false)
    expect(-1,"-1","Unknown",false)
    expect(6,"6","Unknown",false)
    expect(nil,"?","Unknown",false)
    expect("nil","?","Unknown",false)
    for i=1,5 do expect(i,tostring(i),om.BigBook.Levels[i].name,true) end
    local confirm
    om.UI.Confirm = function(_, action) confirm = action.run end
    view:ShowDetail(rec)
    view.Detail.Delete:GetScript("OnClick")(view.Detail.Delete)
    local newer = assert(om.BigBook.Add({name=rec.name,level=2,reason="Newer"}))
    assert(confirm)()
    assert(om.BigBook.Find(rec.name) == newer, "late confirmation deleted a replacement report")
    assert(#errors == 0, table.concat(errors,"\n"))
end

board(false,false)
board(true,false)
board(false,true)
pages()
print("PASS: legacy board migration, claim, wire, permissions and report cards")

-- Verify live authority on both sides of the queue, including a refused send.
local function permissions()
    local env, om, fire = client()
    local member, manager, remoteManager, now = true, true, true, 1000
    env.IsInGuild = function() return member end
    env.GetGuildInfo = function() return "Olympus Mytikas", manager and "Valar" or "Member", manager and 1 or 3 end
    env.GetNumGuildMembers = function() return 1 end
    env.GetGuildRosterInfo = function() return "Officer", remoteManager and "Valar" or "Member", remoteManager and 1 or 3 end
    env.GetTime = function() return now end
    fire("ADDON_LOADED", "Mytikas")
    fire("PLAYER_LOGIN")
    local store = om.KosStore()
    local id = "Player-1-11001100"
    local function seed()
        store.entries[id] = {guid=id,name="Example",victims={},claims={},stamp=1}
    end
    seed()
    assert(om.CanManage("Officer"))
    remoteManager = false
    fire("GUILD_ROSTER_UPDATE")
    assert(not om.ApplyRemoval("R~"..id.."~999", "Officer") and store.entries[id],
        "cached management rank survived a roster change")
    local parts, refuse = {}, true
    env.C_ChatInfo.SendAddonMessage = function(prefix, part, channel)
        assert(prefix == "KOS" and channel == "GUILD")
        if refuse then refuse = false return 3 end
        parts[#parts+1] = part
        return true
    end
    assert(om.Remove(id, true))
    om.Pump()
    assert(not refuse, "expected a retry")
    manager, now = false, now + 60
    om.QueueParts("Q")
    for i=1,10 do om.Pump() end
    assert(#parts == 1 and parts[1] == "Q", "former manager dispatched privileged traffic")
    manager = true
    for i=1,12 do
        store.audit[i] = {action="R",who="Officer",target="Sample"..i,at=now+i,detail=string.rep("x",50)}
    end
    assert(om.SendDigest(true))
    om.Pump()
    assert(#parts == 2 and parts[2]:match("^C%d+:1:"), "expected a fragmented management digest")
    manager = false
    for i=1,20 do om.Pump() end
    assert(#parts == 2, "more management fragments sent after demotion")
    seed()
    assert(not om.Remove(id,true) and store.entries[id], "former manager removed an entry")
    om.QueueParts("Q")
    om.Handler("share")
    om.Handler("share")
    om.Pump()
    assert(#parts == 2, "disabled board traffic resumed on re-enable")
    om.QueueParts("Q")
    member = false
    fire("PLAYER_GUILD_UPDATE", "player")
    member = true
    om.Pump()
    assert(#parts == 2, "board traffic survived guild withdrawal")
end
permissions()
print("PASS: live KoS manager and sharing checks on dispatch and replay")

local function settlements()
    local env, om, fire = client()
    local manager, sent = true, {}
    env.GetGuildInfo = function() return "Olympus Mytikas", manager and "Valar" or "Member", manager and 1 or 3 end
    env.C_ChatInfo.SendAddonMessage = function(prefix,text)
        if prefix == "KOS" then sent[#sent+1] = text end
        return true
    end
    fire("ADDON_LOADED", "Mytikas")
    fire("PLAYER_LOGIN")
    local store, guid = om.KosStore(), "Player-1-11221122"
    local function row(stamp)
        return {guid=guid,name="Example",funded=10000,want=10000,fundedAt=env.GetServerTime(),fundedBy="Payer",
            victims={},claims={},stamp=stamp}
    end
    local function incoming(e)
        fire("CHAT_MSG_ADDON","KOS",om.RowFor(e,true),"GUILD","Other")
        assert(not om.reported,"an entry update failed inside the event handler")
    end
    store.entries[guid] = row()
    local remote = row(2)
    remote.paidUp = true
    incoming(remote)
    assert(om.Entry(guid).stamp == 2 and #om.Ious() == 1, "an ordinary relay cleared a debt without a timestamp")
    remote.stamp, remote.refundDue = 3, true
    incoming(remote)
    assert(#om.Ious() == 1, "a member forced an early refund")
    remote.refundDue, remote.refunded, remote.funded = nil, true, 0
    incoming(remote)
    assert(#om.Ious() == 1, "a member erased a live deposit")
    assert(om.PaidUp("Payer"))
    assert(om.SendDigest(true))
    manager = false
    for i=1,10 do om.Pump() end
    assert(#sent == 0, "queued debt clearance sent after demotion")
    manager = true
    store.entries[guid] = row(4)
    assert(om.Refund(guid))
    assert(om.SendDigest(true))
    manager = false
    for i=1,10 do om.Pump() end
    assert(#sent == 0, "queued manual refund sent after demotion")
    manager = true
    assert(om.SendDigest(true))
    for i=1,10 do om.Pump() end
    assert(#sent > 0, "authorized snapshot was suppressed")
    sent = {}
    om.QueueParts("Q")
    env.UnitFactionGroup = function() return "Horde" end
    fire("PLAYER_GUILD_UPDATE","player")
    om.Pump()
    assert(#sent == 0, "old board sent after scope changed")
end
settlements()
print("PASS: missing revisions, debt rights, refund dispatch and scope changes")

local function permanent()
    local env, om, fire = client()
    local member = false
    env.IsInGuild = function() return member end
    env.GetGuildInfo = function() return "Olympus Mytikas","Valar",1 end
    local id = "n:example"
    local alt = {guid=id,name="Example",kos=true}
    env.KillOnSightDB.scopes = { ["Other|Alliance"] = { entries = { [id]=alt } } }
    fire("ADDON_LOADED", "Mytikas")
    fire("PLAYER_LOGIN")
    assert(#om.KosList() == 0)
    member = true
    fire("PLAYER_GUILD_UPDATE","player")
    assert(om.KosEntryByName("Example") and om.KosNameMap().example, "late login skipped permanent rows")
    assert(om.Remove(id, true))
    assert(#om.KosList() == 0 and not om.KosNameMap().example, "an alternate copy bypassed a deletion")
    assert(om.AddName("Example",0,"",true))
    assert(#om.KosList() == 1 and om.KosNameMap().example, "explicit new entry did not restore the mark")
end
permanent()
print("PASS: delayed membership, alternate copies and permanent marks")

-- Two fragments from the same authorized sender cannot span a guild change.
do
    local env, om, fire = client()
    local member = true
    env.IsInGuild = function() return member end
    env.GetNumGuildMembers = function() return 1 end
    env.GetGuildRosterInfo = function() return "Officer Example", "Valar", 1 end
    fire("ADDON_LOADED", "Mytikas")
    fire("PLAYER_LOGIN")
    local store = om.KosStore()
    local id = "Player-1-11001100"
    store.entries[id] = {guid=id,name="Example",victims={},claims={},stamp=1}
    local function fragment(part)
        fire("CHAT_MSG_ADDON","KOS",part,"GUILD","Officer Example")
    end
    fragment("C3:1:2:R~"..id)
    member = false
    fire("PLAYER_GUILD_UPDATE","player")
    member = true
    fire("PLAYER_GUILD_UPDATE","player")
    fragment("C3:2:2:~999")
    assert(store.entries[id], "a removal was assembled across guild sessions")
    fragment("C4:1:2:R~"..id)
    fragment("C4:2:2:~999")
    assert(not store.entries[id], "authorized removal dropped after rejoining")
end
print("PASS: incomplete KoS messages expire at guild boundaries")
