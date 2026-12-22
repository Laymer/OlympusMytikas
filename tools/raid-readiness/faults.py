"""One fault per changed behaviour, each in its own copy: the named suite must fail."""
import shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
SRC = Path(sys.argv[1])
CORE, GAME, TAB = "Mytikas/Guild/Core/RaidReadiness.lua", "Mytikas/Guild/Game/RaidReadiness.lua", "Mytikas/Guild/UI/TabReadiness.lua"
F = [
 ("hit counts past the cap", "raid-readiness", CORE, "math.min(x.hit, room) +", "x.hit +"),
 ("survivability limit ignored", "raid-readiness", CORE, "low = math.min(gear, limit), unknown", "low = gear, unknown"),
 ("unknown slots count as empty", "raid-readiness", CORE, "r.high = math.max(r.high, math.min(", "local _ = math.max(r.high, math.min("),
 ("label from one end of a range", "raid-readiness", CORE, "if r.enough and label == RR.Label(r.high) then", "if r.enough then"),
 ("score from too little gear", "raid-readiness", CORE, "r.enough = 1 - missing >= RR.MIN_KNOWN", "r.enough = true"),
 ("set bonus from one piece", "raid-readiness", CORE, "for need = 2, worn do", "for need = 2, worn + 1 do"),
 ("expertise cap ignored", "raid-readiness", CORE, "local EXPERTISE = 65", "local EXPERTISE = 6500"),
 ("shield not needed to block", "raid-readiness", CORE, "if t.value > 0 and x.shield then", "if t.value > 0 then"),
 ("display rounds up", "raid-readiness", CORE, "return math.floor(score + 0.05)", "return math.ceil(score)"),
 ("confidence ignores age", "raid-readiness", CORE, "if ctx.age and ctx.age > RR.OLD then", "if false then"),
 ("enchant counted twice", "raid-readiness", GAME, "ns.Upgrades.WornStats(Bare(item), reader, info)", "ns.Upgrades.WornStats(item, reader, info)"),
 ("guild list loads items", "raid-readiness", GAME, "if ask then info, gone = GameGear.ItemInfo(id, allowed) else", "if true then info, gone = GameGear.ItemInfo(id, allowed) else"),
 ("works in combat", "raid-readiness", GAME, 'if ns.Try(rawget(_G, "InCombatLockdown")) == true then return Later(Game.COMBAT) end', ""),
 ("role without permission", "raid-readiness", GAME, "if not Game.CanSetRole(m) then return false end", ""),
 ("numbers on other clients", "raid-readiness", GAME, "return type(interface) == \"number\" and interface >= 16000 and interface < 17000", "return true"),
 ("stale result after new gear", "raid-readiness", GAME, 'ns.On("GEAR", Forget)', ""),
 ("guild change keeps results", "raid-readiness", GAME, "cache, dirty, run = {}, {}, nil", "run = nil"),
 ("work in one go", "raid-readiness", GAME, "Game.BATCH, Game.STEP = 10, 0.1", "Game.BATCH, Game.STEP = 100000, 0.1"),
 ("range hidden in the tab", "addon-load", TAB, 'local text = low == high and tostring(low) or', 'local text = true and tostring(low) or'),
 ("tab sends a message", "addon-load", TAB, "    self:RenderDetail()\n    local entries = Game.Start(ns.Roster.Members(), self.member)", "    self:RenderDetail()\n    C_ChatInfo.SendAddonMessage('X', 'x', 'GUILD')\n    local entries = Game.Start(ns.Roster.Members(), self.member)"),
 ("tab fails to build", "addon-load", TAB, "local page = W.Page(panel)", "local page = W.NoSuch(panel)"),
 ("tab does not follow new scores", "addon-load", "Mytikas/Guild/UI/Main.lua", '"MYNOTE", "READINESS" }', '"MYNOTE" }'),
 ("roles of leavers kept", "addon-load", "Mytikas/Guild/Game/Roster.lua", "ns.Gear.Prune(guild.raidRoles, keep)", "local _ = keep"),
 ("a language lacks a string", "addon-load", "Mytikas/Guild/Locales/frFR.lua", "  RR_NEXT = ", "  RR_NEXTX = "),
 ("module missing from the TOC", "addon-load", "Mytikas/Mytikas.toc", "Guild\\Core\\RaidReadiness.lua\r\n", ""),
 ("bear bonus unscaled", "raid-readiness", CORE, "(x.armor + x.barmor) * (t.armor or 1)", "x.armor * (t.armor or 1) + x.barmor"),
 ("no minimum", "raid-readiness", CORE, "if #unknown > 0 and not r.covered then", "if false then"),
 ("unsupported gap", "raid-readiness", CORE, "if #r.unknown == 0 and (p.w.hit", "if (p.w.hit"),
 ("random base trusted", "raid-readiness", CORE, "if not suffix then return nil end", ""),
 ("weapon dps ignored", "raid-readiness", CORE, "and known.dps <= 0", "and false"),
 ("class allowed", "raid-readiness", CORE, "return not allowed[id] or allowed[id][class] == true","return true"),
 ("unlimited category", "raid-readiness", CORE, "return count <= (DATA.quantity[piece.id] or 1)", "return true"),
 ("2H enchant allowed", "raid-readiness", CORE, "shape == 1 and not piece.two", "false"),
 ("enchant transfer", "raid-readiness", CORE, "RefPiece(offer.key, 0)", "RefPiece(offer.key, worn and worn.e or 0)"),
 ("hunter assumption", "raid-readiness", CORE, 'p.class == "HUNTER" or p.hitTalent', "p.hitTalent"),
 ("in-place change", "raid-readiness", GAME, "and Unchanged(entry.snapshot, entry.items)", ""),
 ("talent redistribution", "raid-readiness", GAME, 'ns.On("READINESS_SELF"', 'ns.On("UNUSED"'),
 ("unsupported edit", "raid-readiness", GAME, "if not Game.Supported() or ns.Anon.on", "if ns.Anon.on"),
 ("cold in combat", "raid-readiness", GAME, "if not Game.Active() or not Current(m)", "if not Current(m)"),
 ("stale membership", "raid-readiness", GAME, "ns.Roster.Find(m.name) == m", "true"),
 ("permission withdrawal", "raid-readiness", GAME, "ns.HasGuildAccess() and not ns.Anon.on", "not ns.Anon.on"),
 ("screenshot query", "addon-load", TAB, 'if (self.Search:GetText() or "") ~= "" then self.Search:SetText("") end', ""),
 ("narrow age", "addon-load", TAB, "LIST_W - AGE_X - 34", "20"),
 ("no shift whisper", "addon-load", TAB, "if IsShiftKeyDown() then", "if false then"),
 ("role tooltip", "addon-load", TAB, "W.Tooltip(view.Role, L.RR_ROLE, L.RR_ROLE_TIP)", ""),
]
def one(f):
    name, suite, file, a, b = f
    with tempfile.TemporaryDirectory() as d:
        for part in ("Mytikas", "tests"): shutil.copytree(SRC / part, Path(d) / part)
        t = Path(d) / file
        s = t.read_text()
        a = a.replace("\r\n", "\n")
        if s.count(a) != 1: return name, f"FAULT NOT PLACED ({s.count(a)})"
        t.write_bytes(s.replace(a, b).encode())
        r = subprocess.run(["lua5.1", f"tests/{suite}.lua"], cwd=d, capture_output=True, text=True)
        return name, "caught: " + (r.stderr.strip().splitlines() or ["?"])[0][-110:] if r.returncode else "MISSED"
with ThreadPoolExecutor(6) as pool: out = list(pool.map(one, F))
for n, r in out: print(f"{n:34} {r}")
bad = sum(not r.startswith("caught") for _, r in out)
print(len(out) - bad, "of", len(out), "faults caught"); sys.exit(bool(bad))
