-- Remote management must resolve a single full roster identity, even when the
-- recipient is the guild leader. Forever can send surnames with a hyphen.
local env, om, fire = assert(loadfile("tests/addon-load.lua"))("fixture")
local roster = {
    {"Sam Alpha","Valar",1}, {"Sam Beta","Member",3}, {"Tester Another","Member",3},
    {"Officer","Valar",1}, {"First-Last","Guild Master",0}, {"Wrong","Valar",12},
    {"Unreadable","Valar"}, {"Blank","",0},
}
env.GetGuildInfo = function() return "Olympus Mytikas","Valar",1 end
env.GetNumGuildMembers = function() return #roster end
env.GetGuildRosterInfo = function(i) return unpack(roster[i]) end
fire("ADDON_LOADED","Mytikas")
fire("PLAYER_LOGIN")
local store = om.KosStore()
local id = "Player-1-11001100"
local removal = "R~"..id.."~999"
local audit = "L~1000~Sam Alpha~R~Example~removed"
local function receive(sender, allowed)
    store.entries[id] = {guid=id,name="Example",victims={},claims={},stamp=1}
    store.removed[id], store.audit = nil, {}
    fire("CHAT_MSG_ADDON","KOS",removal..";"..audit,"GUILD",sender)
    assert((store.entries[id] == nil) == allowed, "wrong removal authority for "..tostring(sender))
    assert((#store.audit == 1) == allowed, "wrong audit authority for "..tostring(sender))
end
assert(om.CanManage() and not om.CanManage(nil), "local and absent sender permissions differ")
receive(nil,false)
for _, sender in ipairs({"","  ","Sam","Sam Beta","Sam-Beta","Tester Another","Tester-Another",
        "Officer-Elsewhere","Sam Alpha-Elsewhere","Wrong","Unreadable","Blank"}) do
    receive(sender,false)
end
for _, sender in ipairs({"Sam Alpha","SAM-Alpha","Sam Alpha-Fixture","Sam-Alpha-Fixture",
        "Officer-Fixture","First Last"}) do
    receive(sender,true)
end
-- A realm suffix may also be a surname. Neither roster order nor a cached
-- positive answer may resolve a collision on behalf of the sender.
roster[#roster+1] = {"Officer Fixture","Member",3}
roster[#roster+1] = {"Sam-Alpha","Member",3}
fire("GUILD_ROSTER_UPDATE")
receive("Officer-Fixture",false)
receive("Sam Alpha",false)
roster[1], roster[#roster] = roster[#roster], roster[1]
fire("GUILD_ROSTER_UPDATE")
receive("Sam Alpha",false)
local prize = {who="Winner",month="2026-01",prize=7000,count=1}
store.board.history = {prize}
local rec = {kind="P",who=prize.who,month=prize.month,at=env.GetServerTime(),by="Tester"}
assert(not om.ApplyBoardPaid(rec,nil) and not prize.paid, "absent sender used local authority")
assert(not om.ApplyBoardPaid(rec,"Tester Another") and not prize.paid, "shared first name paid a prize")
assert(om.BoardPaid("Winner") and prize.paid, "local authority should not need a roster echo")
print("PASS: KoS management requires an unambiguous full roster identity")
