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


def one(src, fault):
    name, suite, file, before, after, expected = fault
    with tempfile.TemporaryDirectory() as tmp:
        for part in ("Mytikas", "tests"):
            shutil.copytree(src / part, Path(tmp) / part)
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
    if len(names) != len(F) or len(names) < 61:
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
