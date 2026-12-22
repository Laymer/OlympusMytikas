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
    assert(table.concat(parts):find(om.RowFor(bounty,true),1,true), "legacy digest missing from dispatch")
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
    assert(#errors == 0, table.concat(errors,"\n"))
end

board(false,false)
board(true,false)
board(false,true)
pages()
print("PASS: legacy board migration, claim, wire, permissions and report cards")
