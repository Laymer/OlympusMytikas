"""One fault per changed behaviour, each in its own copy: the named suite must fail."""
import re
import shutil
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
from suites import RUNNER, run_lua

CORE, GAME, TAB = "Mytikas/Guild/Core/RaidReadiness.lua", "Mytikas/Guild/Game/RaidReadiness.lua", "Mytikas/Guild/UI/TabReadiness.lua"
F = [
 ("hit counts past the cap", "raid-readiness", CORE, "math.min(x.hit, room) +", "x.hit +", 'WARRIOR_FURY pre points'),
 ("survivability limit ignored", "raid-readiness", CORE, "low = math.min(gear, limit), unknown", "low = gear, unknown", 'DRUID_BEAR raid score'),
 ("unknown slots count as empty", "raid-readiness", CORE, "r.high = math.max(r.high, math.min(", "local _ = math.max(r.high, math.min(", 'dual wield'),
 ("label from one end of a range", "raid-readiness", CORE, "if r.enough and label == RR.Label(r.high) then", "if r.enough then", 'WARRIOR_ARMS label only when sure'),
 ("score from too little gear", "raid-readiness", CORE, "r.enough = 1 - missing >= RR.MIN_KNOWN", "r.enough = true", 'no known slot'),
 ("set bonus from one piece", "raid-readiness", CORE, "for need = 2, worn do", "for need = 2, worn + 1 do", 'WARRIOR_PROT raid points'),
 ("expertise cap ignored", "raid-readiness", CORE, "local EXPERTISE = 65", "local EXPERTISE = 6500", 'WARRIOR_PROT raid points'),
 ("shield not needed to block", "raid-readiness", CORE, "if t.value > 0 and x.shield then", "if t.value > 0 then", 'block rating and block value do nothing without a shield'),
 ("display rounds up", "raid-readiness", CORE, "return math.floor(score + 0.05)", "return math.ceil(score)", 'shown rounded down, labels by the exact score'),
 ("confidence ignores age", "raid-readiness", CORE, "if ctx.age and ctx.age > RR.OLD then", "if false then", 'old unflagged spec'),
 ("enchant counted twice", "raid-readiness", GAME, "ns.Upgrades.WornStats(Bare(item), reader, info)", "ns.Upgrades.WornStats(item, reader, info)", 'stats are read without the enchant'),
 ("guild list loads items", "raid-readiness", GAME, "if ask then info, gone = GameGear.ItemInfo(id, allowed) else", "if true then info, gone = GameGear.ItemInfo(id, allowed) else", 'no item was asked from the server'),
 ("works in combat", "raid-readiness", GAME, 'if ns.Try(rawget(_G, "InCombatLockdown")) == true then return Later(Game.COMBAT) end', "", 'work was done'),
 ("role without permission", "raid-readiness", GAME, "if not Game.CanSetRole(m) then return false end", "", 'not for someone outside the guild'),
 ("numbers on other clients", "raid-readiness", GAME, "return type(interface) == \"number\" and interface >= 16000 and interface < 17000", "return true", 'unsupported client cannot edit roles'),
 ("stale result after new gear", "raid-readiness", GAME, 'ns.On("GEAR", Forget)', "", 'an item the game does not have'),
 ("guild change keeps results", "raid-readiness", GAME, "cache, dirty, run = {}, {}, nil", "run = nil", 'another guild'),
 ("work in one go", "raid-readiness", GAME, "Game.BATCH, Game.STEP = 10, 0.1", "Game.BATCH, Game.STEP = 100000, 0.1", 'a few members per step'),
 ("range hidden in the tab", "addon-load", TAB, 'local text = low == high and tostring(low) or', 'local text = true and tostring(low) or', 'an unknown slot shows a range'),
 ("tab sends a message", "addon-load", TAB, "    self:RenderDetail()\n    local entries = Game.Start(ns.Roster.Members(), self.member)", "    self:RenderDetail()\n    C_ChatInfo.SendAddonMessage('X', 'x', 'GUILD')\n    local entries = Game.Start(ns.Roster.Members(), self.member)", 'Raid Readiness sent, inspected or posted'),
 ("tab fails to build", "addon-load", TAB, "local page = W.Page(panel)", "local page = W.NoSuch(panel)", 'opening on another client'),
 ("tab does not follow new scores", "addon-load", "Mytikas/Guild/UI/Main.lua", '"MYNOTE", "READINESS" }', '"MYNOTE" }', 'the open tab shows new scores by itself'),
 ("roles of leavers kept", "addon-load", "Mytikas/Guild/Game/Roster.lua", "ns.Gear.Prune(guild.raidRoles, keep)", "local _ = keep", 'roles of members who left go'),
 ("a language lacks a string", "addon-load", "Mytikas/Guild/Locales/frFR.lua", "  RR_NEXT = ", "  RR_NEXTX = ", 'frFR lacks RR_NEXT'),
 ("module missing from the TOC", "addon-load", "Mytikas/Mytikas.toc", "Guild\\Core\\RaidReadiness.lua\r\n", "", 'Raid Readiness is part of every version after 2.3.12'),
 ("bear bonus unscaled", "raid-readiness", CORE, "(x.armor + x.barmor) * (t.armor or 1)", "x.armor * (t.armor or 1) + x.barmor", 'DRUID_BEAR pre limit'),
 ("no minimum", "raid-readiness", CORE, "if #unknown > 0 and not r.covered then", "if false then", 'no off-hand reference gives an incomplete minimum'),
 ("unsupported gap", "raid-readiness", CORE, "if #r.unknown == 0 and (p.w.hit", "if (p.w.hit", 'no speculative gaps'),
 ("random base trusted", "raid-readiness", CORE, "if not suffix then return nil end", "", 'base stats alone cannot resolve a Green Lens'),
 ("weapon dps ignored", "raid-readiness", CORE, "and known.dps <= 0", "and false", 'missing weapon DPS'),
 ("class allowed", "raid-readiness", CORE, "return not allowed[id] or allowed[id][class] == true","return true", 'a mage cannot use a mace'),
 ("unlimited category", "raid-readiness", CORE, "return count <= (DATA.quantity[piece.id] or 1)", "return true", 'category disallows three'),
 ("2H enchant allowed", "raid-readiness", CORE, "shape == 1 and not piece.two", "false", 'two-handed enchant cannot move to Ironfoe'),
 ("enchant transfer", "raid-readiness", CORE, "RefPiece(offer.key, 0)", "RefPiece(offer.key, worn and worn.e or 0)", 'WARRIOR_PROT actual improvement'),
 ("hunter assumption", "raid-readiness", CORE, 'p.class == "HUNTER" or p.hitTalent', "p.hitTalent", 'hunter with assumed zero hit'),
 ("in-place change", "raid-readiness", GAME, "and Unchanged(entry.snapshot, entry.items)", "", 'in-place slot deletion'),
 ("talent redistribution", "raid-readiness", GAME, 'ns.On("READINESS_SELF"', 'ns.On("UNUSED"', 'redistributing points in one tree'),
 ("unsupported edit", "raid-readiness", GAME, "if not Game.Supported() or ns.Anon.on", "if ns.Anon.on", 'unsupported client cannot edit roles'),
 ("cold in combat", "raid-readiness", GAME, "if not Game.Active() or not Current(m)", "if not Current(m)", 'scored by talents'),
 ("stale membership", "raid-readiness", GAME, "ns.Roster.Find(m.name) == m", "true", 'not for someone outside the guild'),
 ("permission withdrawal", "raid-readiness", GAME, "ns.HasGuildAccess() and not ns.Anon.on", "not ns.Anon.on", 'withdrawal hides cached scores and detail'),
 ("screenshot query", "addon-load", TAB, 'if (self.Search:GetText() or "") ~= "" then self.Search:SetText("") end', "", 'anonymous view retains no search or roster'),
 ("narrow age", "addon-load", TAB, "LIST_W - AGE_X - 34", "20", 'age has room'),
 ("no shift whisper", "addon-load", TAB, "if IsShiftKeyDown() then", "if false then", 'menu and whisper'),
 ("role tooltip", "addon-load", TAB, "W.Tooltip(view.Role, L.RR_ROLE, L.RR_ROLE_TIP)", "", 'role tooltip ready on first hover'),
]

KOS = "Mytikas/KoS.lua"
BOOK = "Mytikas/BigBook.lua"
SYNC = "Mytikas/Guild/Game/Sync.lua"
CARD = "Mytikas/Guild/UI/TabBlacklist.lua"
GEAR = "Mytikas/Guild/Game/Gear.lua"
FR = "Mytikas/Guild/Locales/frFR.lua"
F += [
    ("queued personal gear", "gear-privacy", SYNC, "if not ns.Settings().share and Personal(message)",
     "if message.next > 1 and not ns.Settings().share and Personal(message)", "queued personal gear reached the sender after opt-out"),
    ("personal fragments", "gear-privacy", SYNC, "if not ns.Settings().share and Personal(message)",
     "if message.next == 1 and not ns.Settings().share and Personal(message)", "personal fragment retried or restarted"),
    ("demotion on retry", "legacy-board", KOS, "if not Board.CanManage() then return end", "",
     "former manager dispatched privileged traffic"),
    ("ambiguous officer", "kos-sender", KOS, "if found.r or Secret(rank, index)",
     "if found.r then break end if Secret(rank, index)", "wrong removal authority for Officer-Fixture"),
    ("legacy lists", "legacy-board", KOS, "e.claims = Board.RepairList(e.claims, true)", "", "legacy lists missing after login"),
    ("duplicate reward", "legacy-board", KOS, "if old.key == key then return false end", "", "duplicate bounty reward"),
    ("page repair", "bigbook-replay", BOOK, "if level > 5 then level = 5 end\n\treturn {",
     "if level > 5 then level = 4 end\n\treturn {", "legacy page repair"),
    ("stale forgiveness", "bigbook-replay", BOOK, "if rec and order < StampOrder(rec.ts) then return false end", "",
     "stale forgiveness removed newer page"),
    ("restricted item stats", "restricted-tables", GEAR, "if ns.IsRestricted(raw) or strict",
     "if ns.IsRestricted(raw) then return {} end if strict", "restricted result must stay unknown and retryable"),
    ("no recovery", "restricted-tables", GEAR, "if ns.IsRestricted(raw) or strict",
     "if ns.IsRestricted(raw) then statsCache[key] = false return nil end if statsCache[key] == false or strict", "item stats failed to recover"),
    ("invalid strike", "legacy-board", CARD, 'UNKNOWN or "Unknown", tonumber(level)', '"Valid", tonumber(level)', "wrong list label"),
    ("missing author", "legacy-board", CARD, 'if rec.by and rec.by ~= "" then',
     'if not rec.by then meta[1] = "Anonymous" elseif rec.by ~= "" then', "missing author should be omitted"),
    ("legacy minimap", "compatibility", KOS, "local on = settings.minimap == false",
     "local on = true", "without Shell the legacy toggle still hides"),
    ("frozen version hint", "locales", "Mytikas/Guild/UI/TabMembers.lua", "local function ColumnOff(key)",
     'ns.L.COL_MYTIKAS_HINT = ns.L.COL_MYTIKAS_HINT\nlocal function ColumnOff(key)', "deDE stale COL_MYTIKAS_HINT"),
    ("missing member date", "locales", FR, "  COL_NOTEDATE = ", "  LOST_DATE = ", "frFR missing COL_NOTEDATE"),
    ("reordered placeholders", "locales", FR, "%d points en %s = %.1f", "%s points en %d = %.1f", "frFR format mismatch RR_WHY_GEAR"),
]

GUIDE = "Mytikas/Guild/Core/RaidGuide.lua"
ADAPTER = "Mytikas/Guild/Game/RaidGuide.lua"
VIEW = "Mytikas/Guild/UI/TabRaidGuide.lua"
MAIN = "Mytikas/Guild/UI/Main.lua"
SHOTS = "Mytikas/Guild/UI/Shots.lua"
SHELL = "Mytikas/Shell.lua"

# Keep each assertion specific, including separate probes for intermediate
# permission loss, cancellation and restoring the pre-capture view.
F += [(message, "raid-guide", file, old, new, message) for file, old, new, message in [
    ("Mytikas/Mytikas.toc", "Guild\\Core\\RaidGuideData.lua\n", "", "guide data absent"),
    (VIEW, '"raidguide", 5.6', '"raidguide", 7.1', "guide priority"),
    (FR, '  RG_ORDER = ', '  RG_LOST = ', "guide locale missing"),
    (FR, '%s · Build %d', '%d · Build %s', "guide placeholder order"),
    (VIEW, 'if not Game.Supported() then\n      Clear()', 'if false then\n      Clear()', "unsupported explanation"),
    (SHELL, 'raid = "raidguide"', 'raid = "mytikas"', "shell raid command"),
    ("Mytikas/Recruit.lua", 'if cmd:lower() == "raid" then return OM.Show("raid") end', '', "recruit raid command"),
    (SHELL, 'elseif cmd == "guide" then\n\t\t\tOM.Show("guide")', 'elseif cmd == "guide" then OM.Show("raid")', "start here command"),
    (SHELL, 'function OM.Show(key)\n\tif not OM.HasGuildAccess() then return end', 'function OM.Show(key)', "unauthorized guide command"),
    (VIEW, 'if not self:Interactive() then return false end', '', "revoked guide selection"),
    (VIEW, 'if not Game.Supported() or not ns.HasGuildAccess() then return false end\n      settings.raidGuide',
     'settings.raidGuide', "selection permission before save"),
    (ADAPTER, '_, kind, _, _, _, _, _, instance', '_, kind, _, _, _, _, instance', "raid instance ID"),
    (ADAPTER, 'kind ~= "raid"', 'false', "invalid instance result"),
    (GUIDE, 'Raid(nil, instanceID) or Raid(saved.raid)', 'Raid(saved.raid) or Raid(nil, instanceID)', "current raid wins"),
    (GUIDE, 'or Raid(saved.raid) or', 'or', "saved raid restored"),
    (GUIDE, 'boss and boss.raid == raid.id and boss.id', 'boss and boss.id', "cross-raid boss"),
    (GUIDE, 'ink[saved.role] and saved.role or "all"', '"all"', "saved role restored"),
    (GUIDE, 'nextState.boss, nextState.phase = boss.id, 1', 'nextState.boss, nextState.phase = boss.id, state.phase', "boss phase reset"),
    (VIEW, 'if self.closed or not panel:IsVisible()', 'if InCombatLockdown() or self.closed or not panel:IsVisible()', "combat and death"),
    (VIEW, 'if event ~= nil then return end', '', "unrelated redraw"),
    (MAIN, 'openingGuide = key == "raidguide"', 'openingGuide = key == "raidguide"\n  if openingGuide then ns.Roster.Request() end', "guide roster request"),
    (MAIN, 'Open(openingGuide)', 'Open()', "host already visible"),
    (MAIN, 'if not openingGuide and not page and current', 'if not page and current', "prior tab activated"),
    (VIEW, 'local commands = Guide.Draw', 'SendAddonMessage("OMVER", "probe", "GUILD")\n    local commands = Guide.Draw', "guide network traffic"),
    (VIEW, 'self.closed, self.state = nil, nil', 'self.closed, self.state = nil, nil\n    Game.CurrentRaid()', "opening instance count"),
    (ADAPTER, 'if portrait and ID(npc.displayID)', 'if false and ID(npc.displayID)', "display portrait"),
    (ADAPTER, 'if model and ID(npc.id)', 'if false and ID(npc.id)', "model fallback"),
    (ADAPTER, 'initials:SetText(fallback)', 'initials:SetText("")', "initials fallback"),
    (ADAPTER, 'if model.GetModelFileID then Loaded() end', 'Loaded()', "letters until load event"),
    (ADAPTER, 'if target.pending ~= Loaded then return end', '', "stale model callback"),
    (GUIDE, ' .. id .. ".tga"', ' .. id .. "-missing.tga"', "guide asset path"),
    (VIEW, 'if missing then Message', 'if false then Message', "missing guide art"),
    (VIEW, 'cmd.x, -cmd.y', 'cmd.x + 1, -cmd.y', "painter coordinates"),
    (ADAPTER, 'if not Game.CanWaypoint(entry) then return false end', '', "waypoint permission"),
    (ADAPTER, 'pos.x ~= x or pos.y ~= y', 'false', "invalid waypoint result"),
    (GUIDE, 'pages[#pages+1] = { raid = raid.id, role = "all", phase = 1 }', '', "page enumeration"),
    (SHOTS, 'local expected = pages[index]', 'local expected = pages[index + 1]', "guide captures"),
    (SHOTS, 'if running and running.finish then return running.finish() end', '', "shot cancellation"),
    (SHOTS, 'return UI.IsShown() and ns.HasGuildAccess() and ns.GameRaidGuide.Supported()',
     'return UI.IsShown() and ns.GameRaidGuide.Supported()', "shot access lost"),
    (SHOTS, 'ns.Anon.Enable(wasAnonymous)', 'ns.Anon.Enable(true)', "shot anonymity restored"),
    (SHOTS, 'state.phase ~= expected.phase', 'false', "wrong shot page"),
    (SHOTS, 'ns.Try(view.Preview, view, ns.RaidGuide.Select(expected, {}))',
     '(ns.Try(view.Preview, view, ns.RaidGuide.Select(expected, {})) or true)', "failed shot render"),
    (SHOTS, 'local previous = view.state', 'local previous = pages[1]', "shot cleanup"),
    (GUIDE, 'placed and "map:" or "unplaced:"', '"map:"', "unknown placement"),
    (GUIDE, 'p.text(7, raid.badges[slug],', 'p.text(7, "0",', "badge ordering"),
    (GUIDE, 'return 0.58', 'return 0', "highlight rows"),
    (GUIDE, 'areas[zone.kind], zoneAlpha(zone.n)', 'areas[zone.kind], 1', "line to map"),
    (GUIDE, 'local alpha = p.emphasis(line.role, line.n)', 'local alpha = p.emphasis(line.role)', "map to line"),
    (GUIDE, 'nextState.hover = action.hover or nil', 'nextState.hover = action.hover or state.hover', "hover restoration"),
    (GUIDE, 'if line.single then part', 'if false then part', "single source marker"),
    (GUIDE, 'line.unknown and L.RG_UNKNOWN or line.text', 'line.unknown and "OK" or line.text', "unknown role"),
    (GUIDE, 'math.min(height-72, width-694)', 'math.min(height-73, width-694)', "room geometry"),
    (VIEW, '4 * cmd.layer + (cmd.canvas and 1 or 0)', '4 * cmd.layer', "raid map above card"),
    (VIEW, 'if cmd.canvas and cmd.layer == 1 then', 'if false then', "clipped map behind card"),
    (VIEW, 'local bound = widget:GetTexture()', 'if result == nil then return false end\n  local bound = widget:GetTexture()', "raid map binding without a return value"),
    (VIEW, '== path:lower()', '~= ""', "raid map rejected stale path"),
    (VIEW, 'if result ~= nil then return result == true end', 'if result == true then return true end', "raid map rejected false"),
    (VIEW, 'if ns.IsSecret(result) then return false end', '', "raid map rejected secret result"),
    (VIEW, 'if ns.IsSecret(bound) then return false end', '', "raid map rejected secret path"),
    (VIEW, 'and expected == bound', 'and expected ~= nil', "raid map rejected stale file ID"),
    (VIEW, 'and bound > 0 then', 'and false then', "raid map binding by file ID"),
    (VIEW, 'if cmd.asset == state.raid and not state.boss then', 'if false then', "uncompressed map missing"),
    (VIEW, 'kind == "fallback" and "BACKGROUND"', 'kind == "fallback" and "OVERLAY"', "map fallback layer"),
    (VIEW, 'and not fallback then missing', 'then missing', "uncompressed map on failed binding"),
    (GUIDE, 'fallback and "raidmaps" or "raids"', '"raids"', "uncompressed map path"),
]]

F += [(message, "kos-pins", KOS, old, new, message) for old, new, message in [
    ("e.spot = spot\n\t\tMapLib.pinDirty = true", "e.spot = spot", "local death did not draw a pin"),
    ("e.spot = fresh\n\t\tMapLib.pinDirty = true", "e.spot = fresh", "bounty sighting did not move the pin"),
    ("merged.spot = theirs.spot\n\t\tMapLib.pinDirty = true", "merged.spot = theirs.spot", "equal stamp merge did not move the pin"),
    ("if remote.spot or (mine and mine.spot) then", "if remote.spot then", "replacement without a sighting left a pin"),
    ("if loose.kos then remote.kos = true end\n\t\t\tif loose.spot then MapLib.pinDirty = true end",
     "if loose.kos then remote.kos = true end", "shared replacement kept the name-only pin"),
    ("if loose then\n\t\tif loose.spot then MapLib.pinDirty = true end", "if loose then", "local replacement kept the name-only pin"),
    ("s.entries[ids[i]] = nil end\n\t\tMapLib.pinDirty = true", "s.entries[ids[i]] = nil end", "board trim left a pin"),
]]

F += [(message, "guild-pins", SHELL, old, new, message) for old, new, message in [
    ('hbd:GetPlayerZonePosition(false)', 'UnitPosition("player")', "guild fallback zone conversion"),
    ('else x, y = pos.x, pos.y end', 'else x, y = pos.y, pos.x end', "guild zone point ignored"),
    ('math.floor(x * 10000 + 0.5)', 'math.floor(x * 1000 + 0.5)', "OneForAll zone point"),
    ('x, y = OM.Try(pos.GetXY, pos)', 'x, y = nil, nil', "guild vector or map boundary lost"),
    ('if OM.IsRestricted(pos) then return end', '', "restricted guild position sent"),
    ('and (not map or map == zone)', '', "invalid position used stale fallback zone"),
    ('local pins = OM.MapPins.Pins()', 'local pins = type(LibStub) == "function" and OM.MapPins.Pins()', "guild minimap registration"),
    ('t.map, t.x, t.y, OM.MapPins.showFlag)', 't.map, t.x, t.y, true)', "guild world map placement"),
    ('t.map, t.x, t.y, OM.MapPins.showFlag)', 't.map, t.x, t.y, 1)', "guild continent visibility"),
    ('or not ValidTrackPosition(mapID, x, y)', '', "invalid guild point replaced a valid pin"),
    ('if not ok or added == false then trackDirty = true end\n\t\t\tend',
     'if not ok then trackDirty = true end\n\t\t\tend', "guild world pin retry"),
    ('if not ok or added == false then trackDirty = true end\n\t\tend',
     'if added == false then trackDirty = true end\n\t\tend', "guild minimap retry"),
    ('gamepad and "mini" or "both"', '"both"', "guild gamepad transition"),
    ('if not OM.HasGuildAccess() or not TrackEnabled() then return end',
     'if not TrackEnabled() then return end', "guild position sent after membership loss"),
    ('local function RefreshTrackPins()\n\tif not OM.HasGuildAccess() then',
     'local function RefreshTrackPins()\n\tif false then', "guild pins survived access loss"),
]]


def one(src, fault):
    name, suite, file, before, after, expected = fault
    with tempfile.TemporaryDirectory() as tmp:
        for part in ("Mytikas", "tests"):
            shutil.copytree(src / part, Path(tmp) / part)
        if suite in ("guild-pins", "kos-pins"):
            (Path(tmp) / "scripts").mkdir()
            shutil.copyfile(src / "scripts/map-fixture.lua", Path(tmp) / "scripts/map-fixture.lua")
        target = Path(tmp) / file
        source = target.read_text()
        before = before.replace("\r\n", "\n")
        if source.count(before) != 1 or before == after:
            return f"{name}: injection failed ({source.count(before)} matches)"
        target.write_bytes(source.replace(before, after).encode())
        if target.suffix == ".lua":
            subprocess.run(["luac5.1", "-p", target], check=True)
        path = f"tests/{suite}.lua"
        result = subprocess.run(["lua5.1", RUNNER, path], cwd=tmp, capture_output=True, text=True, timeout=90)
        failure = re.match(r"^lua5\.1: " + re.escape(path) + r":\d+: QA assertion: (.*)", result.stderr)
        if result.returncode != 1 or not failure or not failure[1].startswith(expected):
            return f"{name}: expected {expected!r}, got {result.stderr or 'no error'}"
        print(f"{name}: caught by {failure[1]}")
        return None


def main(src):
    names = {fault[0] for fault in F}
    if len(names) != len(F) or len(names) < 148:
        sys.exit("Duplicate or missing fault cases")
    for suite in sorted({fault[1] for fault in F}):
        run_lua(suite, src)
    with ThreadPoolExecutor(4) as pool:
        errors = list(filter(None, pool.map(lambda fault: one(src, fault), F)))
    print(len(F) - len(errors), "of", len(F), "faults caught")
    if errors:
        sys.exit("\n".join(errors))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
