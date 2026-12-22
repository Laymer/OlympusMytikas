"""Calibrate the readiness profiles and write Mytikas/Guild/Core/RaidProfiles.lua.

    python3 -I generate.py SIM_REPO SIM_CLI

Inputs: profiles.json (edited by hand), measured.json (measure.py), sets.json (sets.py) and the item
database of the pinned simulator checkout. The command line is used only to read .siml gear files.
Outputs: RaidProfiles.lua, tests/raid-readiness-data.lua and calibration.json. The same inputs always give the same outputs.
"""
import hashlib
import json
import random
import statistics
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import readiness as model  # noqa: E402
from simulate import Simulator  # noqa: E402

COMMIT = "40c1345bec8195c7db6418c3bfef1a6fa12beafc"
DATE = "2026-12-22"
REVISION = 2
OUT = HERE.parents[1] / "Mytikas/Guild/Core/RaidProfiles.lua"
RAIDS = {2159, 16597, 16871}  # Onyxia, Hyjal Summit, The Barrow Deeps
DUNGEON_NAMES = {"Scholomance", "Dire Maul", "Stratholme", "Blackrock Spire", "Blackrock Depths",
                 "The Shaper's Terrace", "Blackmaw Hold"}
# How many usable drops a player has seen per slot when they pick the best. An assumption: validate.py
# reports how many labels depend on it.
CHOICES = {"fresh": 2, "dungeon": 4}
STEP = 1.08       # an anchor must be at least 8% above the one before
ERROR = 0.01      # stop sampling when the standard error of the median is below 1%
INVENTORY = dict(zip(model.SLOTS, (1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18)))
ENCHANT_SLOTS = ("head", "neck", "back", "chest", "wrist", "hands", "legs", "feet", "main", "off", "ranged")


def fail(text):
    sys.exit("generate.py: " + text)


def final_weights(p, measured):
    """Published weights, with hit on both sides of the cap from our own runs in the same unit."""
    w = dict(p["weights"])
    if "sim" not in p:
        return w, {}
    slopes, hit = measured["weights"][p["id"]], measured["hit"][p["id"]]
    tank = p.get("tank")
    ref = "sd" if p["weapons"] == "caster" else "rap" if p["cls"] == "HUNTER" else "ap"
    if p["source"] == "measured":
        if tank:
            threat = {k: 0.6 * v["tps"] / slopes["str"]["tps"] for k, v in slopes.items()}
            safety = {k: 1.15 * v["tmi"] / slopes["sta"]["tmi"] for k, v in slopes.items()}
            w = {k: round(max(0.0, threat[k]) + max(0.0, safety[k]), 3) for k in slopes}
            p["threat"] = {k: round(max(0.0, v), 3) for k, v in threat.items()}
            w["mhDps"] = p["threat"]["mhDps"] = p["mhDps"]
            # Hit from the sweep, turned into threat with the kit's own threat per damage.
            per = 0.6 * slopes["ap"]["tps"] / slopes["str"]["tps"] / slopes["ap"]["dps"]
        else:
            w = {k: round(max(0.0, v["dps"] / slopes[ref]["dps"]), 3) for k, v in slopes.items()}
            per = 1 / slopes[ref]["dps"]
    else:
        per = w.get(ref, 1) / slopes[ref]["dps"]
    w["hit"] = round(hit["below"] * per, 3)
    w["hitOver"] = round(min(w["hit"], max(0.0, hit["above"] * per)), 3)
    if tank:
        p["threat"].update(hit=w["hit"], hitOver=w["hitOver"])
    w = {k: v for k, v in w.items() if v > 0.004}
    unit = {k: round(v["dps"] / slopes[ref]["dps"] * w.get(ref, 1), 3) for k, v in slopes.items()}
    return w, {"unit": per, "own": unit}


class Pool:
    def __init__(self, items):
        self.items = items
        self.dungeons = {z for z, n in items.zones.items() if n in DUNGEON_NAMES}
        self.by = {}
        for item in items.items.values():
            level = items.level(item)
            if item.get("phase") != 1 or not item.get("sources") or item.get("reqLvl", 0) > 60 or not item.get("type"):
                continue
            tiers = set()
            for source in item["sources"]:
                kind = next(iter(source))
                zone = source[kind].get("zoneId")
                if kind == "drop" and zone in RAIDS:
                    tiers.add("raid")
                elif kind == "drop" and zone in self.dungeons and item["quality"] >= 3:
                    tiers.add("dungeon")
                elif kind in ("quest", "drop") and item["quality"] in (2, 3):
                    tiers.add("open")
                elif kind in ("crafted", "soldBy") and item["quality"] >= 3 and not item.get("bindType") == 0:
                    tiers.add("craft")
            for tier in tiers:
                self.by.setdefault((tier, item["type"]), []).append(item)
        for found in self.by.values():
            found.sort(key=lambda i: i["id"])

    def pick(self, tiers, kind, low, high):
        return [i for t in tiers for i in self.by.get((t, kind), ()) if low <= self.items.level(i) <= high]


def hand_ok(p, item, slot):
    """Whether the item suits the slot and the way the spec fights."""
    if item["type"] != 13:
        return True
    hand, weapon, style = item.get("handType"), item.get("weaponType"), p["weapons"]
    if slot == "main":
        if weapon in (5, 7):
            return False
        if style == "2h":
            return hand == 4
        if style in ("dw", "shield"):
            return hand in (1, 2)
        return hand in (1, 2, 4) if style == "caster" else hand in (1, 2, 4)
    if style == "shield":
        return weapon == 7
    if style == "dw":
        return hand in (2, 3) and weapon not in (5, 7)
    if style == "caster":
        return weapon == 5 or (weapon == 7 and p["armor"] >= 3)
    return False


def value(p, items, item, suffix, slot):
    """Points of one item on its own, hit at its value below the cap."""
    w = p["weights"]
    stats = items.stats(item, suffix)
    j = sum(w.get(k, 0) * v for k, v in stats.items())
    dps = items.dps(item, suffix)
    j += dps * w.get({"main": "mhDps", "off": "ohDps", "ranged": "rDps"}.get(slot, ""), 0)
    return j + p["effects"].get(item["id"], 0)


def candidates(p, items, pool, slot, tiers, low, high):
    kind = model.SLOT_TYPE[slot]
    out = []
    for item in pool.pick(tiers, kind, low, high):
        if item.get("factionRestriction") or not items.usable(p["cls"], item) or not hand_ok(p, item, slot):
            continue
        # People wear their own armor class at 60 unless a lighter piece is clearly made for them.
        if kind not in (2, 4, 11, 12, 13, 14) and item.get("armorType", 0) < min(p["armor"], 4) - 1:
            continue
        suffixes = [s for s in item.get("randomSuffixOptions", ()) if s in items.suffixes]
        if item.get("randomSuffixOptions") and not suffixes:
            continue
        suffixes = suffixes or [0]
        best = sorted(((value(p, items, item, s, slot), item["id"], s) for s in suffixes), reverse=True)
        out.append(best)
    return out


def available(item, counts):
    return counts.get(item.get("limitCategory"), 0) < item.get("limitQuantity", 1)


def take(item, counts):
    group = item.get("limitCategory")
    if group:
        counts[group] = counts.get(group, 0) + 1


def options(p, items, slot, item):
    return [e for e in p["bestEnchant"].get(slot, ()) if items.compatible(p["cls"], slot, items.items[item], e)]


def sample(p, items, pool, tier, rng, count):
    """One plausible kit: per slot the best of a few random drops with a random suffix."""
    tiers, low, high = (("open",), 48, 58) if tier == "fresh" else (("dungeon",), 54, 63)
    kit, used, counts = [], set(), {}
    table = p["pools"].setdefault(tier, {})
    for slot in model.SLOTS:
        if slot not in table:
            table[slot] = candidates(p, items, pool, slot, tiers, low, high)
            if len(table[slot]) < 3:
                table[slot] = candidates(p, items, pool, slot, ("open", "dungeon", "craft"), 45, high)
        if slot == "off" and kit and items.items.get(kit[14].get("id"), {}).get("handType") == 4:
            kit.append({})
            continue
        draws = [rng.choice(rng.choice(table[slot])) for _ in range(count)] if table[slot] else []
        draws = [d for d in draws if d[1] not in used and available(items.items[d[1]], counts)]
        if not draws:
            kit.append({})
            continue
        _, item, suffix = max(draws)
        used.add(item)
        take(items.items[item], counts)
        entry = {"id": item, **({"randomSuffix": suffix} if suffix else {})}
        if tier == "dungeon" and slot in ENCHANT_SLOTS and rng.random() < 0.5 and (enchants := options(p, items, slot, item)):
            entry["enchant"] = enchants[-1]
        kit.append(entry)
    return kit


def total(p, items, kit):
    error = items.invalid(p["cls"], kit)
    if error:
        raise ValueError(f"{p['id']} invalid {error}")
    x = items.total(kit)
    for slot, worn in zip(model.SLOTS, kit):
        x["bonus"] += p["effects"].get(worn.get("id"), 0)
        x["bonus"] += p["enchantEffects"].get(f"{worn.get('enchant', 0)}:{model.SLOT_TYPE[slot]}", 0)
    return x


def median_of(p, items, pool, tier, count):
    """Median points of sampled kits, drawn until the standard error of the median is small enough."""
    rng = random.Random(f"{p['id']}:{tier}:{count}")
    values = []
    while True:
        values += [model.index(p, total(p, items, sample(p, items, pool, tier, rng, count))) for _ in range(100)]
        middle = statistics.median(values)
        error = 1.2533 * statistics.stdev(values) / len(values) ** 0.5 / max(middle, 1e-9)
        if error < ERROR and len(values) >= 300 or len(values) >= 5000:
            return middle, error, len(values)


def optimise(p, items, pool, raid):
    """The best item per slot from the pool, for specs without a published kit."""
    tiers = ("open", "dungeon", "craft") + (("raid",) if raid else ())
    kit, used, counts = [], set(), {}
    for slot in model.SLOTS:
        if slot == "off" and kit and items.items.get(kit[14].get("id"), {}).get("handType") == 4:
            kit.append({})
            continue
        found = sorted((c[0] for c in candidates(p, items, pool, slot, tiers, 45, 80)), reverse=True)
        entry = {}
        for _, item, suffix in found:
            if item in used or not available(items.items[item], counts):
                continue
            used.add(item)
            take(items.items[item], counts)
            entry = {"id": item, **({"randomSuffix": suffix} if suffix else {})}
            break
        if entry and (enchants := options(p, items, slot, item)):
            entry["enchant"] = enchants[0]
        kit.append(entry)
    return kit


def enchants_for(p, items):
    """Best two obtainable enchants per slot, by points with hit at its value below the cap."""
    out = {}
    cls = model.CLASSES[p["cls"]]["id"]
    for (effect, kind), e in sorted(items.enchants.items()):
        if e.get("phase") != 1 or not e.get("sources") or e.get("enchantType") == 5:
            continue
        if e.get("classAllowlist") and cls not in e["classAllowlist"]:
            continue
        stats = {model.STATS[k]: v for k, v in enumerate(e["unitStats"]["stats"]) if v}
        worth = sum(p["weights"].get(k, 0) * v for k, v in stats.items())
        worth += p["enchantEffects"].get(f"{effect}:{kind}", 0)
        if worth <= 0:
            continue
        for slot in ENCHANT_SLOTS:
            if model.SLOT_TYPE[slot] != kind:
                continue
            shape = e.get("enchantType", 0)  # 1: two-handers only, 2: shields only
            if kind == 13 and (shape == 2) != (slot == "off" and p["weapons"] == "shield"):
                continue
            if kind == 13 and shape == 1 and p["weapons"] != "2h":
                continue
            if slot == "off" and p["weapons"] in ("2h", "caster", "any"):
                continue
            if slot == "ranged" and p["cls"] != "HUNTER":
                continue
            out.setdefault(slot, []).append((round(worth, 3), effect))
    return {s: [e for _, e in sorted(v, key=lambda t: (-t[0], t[1]))[:3]] for s, v in out.items()}


def prepare(p, items, measured):
    p["weights"], p["check"] = final_weights(p, measured)
    found = measured.get("effects", {}).get(p["id"], {})
    p["effects"] = {int(k): v for k, v in found.get("items", {}).items()}
    p["enchantEffects"] = dict(found.get("enchants", {}))
    p["pools"] = {}
    p["bestEnchant"] = enchants_for(p, items)


def load(sim):
    profiles = json.loads((HERE / "profiles.json").read_text())
    measured = json.loads((HERE / "measured.json").read_text())
    for name, p in profiles.items():
        p["id"] = name
        p["published"] = [t for t in ("pre", "raid") if p[t]]
        p["kits"] = {t: [sim.kit(*r) if isinstance(r, list) else sim.kit(r) for r in p[t]] for t in ("pre", "raid")}
    return profiles, measured


def calibrate(p, items, pool, bias):
    """Fill anchors, survival reference and reference kits."""
    report = {"source": p["source"]}
    for tier, raid in (("pre", False), ("raid", True)):
        best = optimise(p, items, pool, raid)
        j = model.index(p, total(p, items, best))
        published = [model.index(p, total(p, items, k)) for k in p["kits"][tier]]
        report[tier] = {"published": [round(v, 1) for v in published], "optimised": round(j, 1)}
        if published:
            p[tier + "J"] = statistics.median(published)
        else:
            p["kits"][tier] = [best]
            p[tier + "J"] = j * bias[tier]
    fresh, e1, n1 = median_of(p, items, pool, "fresh", CHOICES["fresh"])
    dungeon, e2, n2 = median_of(p, items, pool, "dungeon", CHOICES["dungeon"])
    report["sampled"] = {"fresh": [round(fresh, 1), round(e1, 4), n1], "dungeon": [round(dungeon, 1), round(e2, 4), n2]}
    p["anchors"] = [round(v, 1) for v in (fresh, dungeon, p["preJ"], p["raidJ"])]
    report["anchors"] = p["anchors"]
    xs = {t: [total(p, items, k) for k in p["kits"][t]] for t in ("pre", "raid")}
    if p.get("tank"):
        p["survival"] = round(min(model.survival(p["tank"], x) for x in xs["pre"]), 3)
        report["swings"] = {t: [round(model.survival(p["tank"], x), 2) for x in v] for t, v in xs.items()}
    else:
        p["survival"] = min(model.health(p["cls"], x) for t in xs for x in xs[t])
        report["health"] = {t: [model.health(p["cls"], x) for x in v] for t, v in xs.items()}
    report["survival"] = p["survival"]
    return report


def raid_only(item):
    found = item.get("sources", [])
    return bool(found) and all(s.get("drop", {}).get("zoneId") in RAIDS for s in found)


def check_tiers(p, items):
    """A pre-raid kit has no item that only drops in raids; at least half of a raid kit has."""
    for tier, kits in p["kits"].items():
        for kit in kits:
            worn = [items.items[w["id"]] for w in kit if w.get("id")]
            count = sum(map(raid_only, worn))
            if count and tier == "pre" or tier == "raid" and count * 2 < len(worn):
                fail(f"{p['id']}: {count} of {len(worn)} items of a {tier} kit drop only in raids")


def check(p, items):
    a = p["anchors"]
    for low, high in zip(a, a[1:]):
        if high < STEP * low:
            fail(f"{p['id']}: anchors too close: {a}")
    for tier, least in (("pre", 62.5), ("raid", 62.5)):
        for kit in p["kits"][tier]:
            x = total(p, items, kit)
            s, gear = model.score(p, x), model.place(p["anchors"], model.index(p, x))
            if s < least:
                fail(f"{p['id']}: a {tier} kit scores {s:.1f}")
            if tier in p["published"] and s < gear:
                fail(f"{p['id']}: the survivability limit cuts a published {tier} kit from {gear:.1f} to {s:.1f}")


def main():
    repo, cli = sys.argv[1:3]
    sim, items = Simulator(repo, cli), model.Items(Path(repo) / "assets/database/db.json")
    pool = Pool(items)
    profiles, measured = load(sim)
    for p in profiles.values():
        check_tiers(p, items)
        prepare(p, items, measured)
    # The optimiser ignores caps and set bonuses. Its median distance from published kits corrects the
    # anchors of specs that have none.
    ratio = {"pre": [], "raid": []}
    for p in profiles.values():
        for tier, raid in (("pre", False), ("raid", True)):
            if p["kits"][tier]:
                j = model.index(p, total(p, items, optimise(p, items, pool, raid)))
                ratio[tier].append(statistics.median(model.index(p, total(p, items, k)) for k in p["kits"][tier]) / j)
    bias = {t: statistics.median(v) for t, v in ratio.items()}
    report = {"commit": COMMIT, "date": DATE, "revision": REVISION, "optimiserBias": bias,
              "profiles": {}}
    for name, p in profiles.items():
        report["profiles"][name] = calibrate(p, items, pool, bias)
    if "--report" in sys.argv:
        for name, r in report["profiles"].items():
            print(name, r["anchors"], r["pre"], r["raid"], r.get("swings") or r.get("health"), r["survival"])
        print(report["optimiserBias"])
        return
    for p in profiles.values():
        check(p, items)
    from emit import fixtures, write
    write(OUT, profiles, items, report)
    kits = {}
    for n, (name, p) in enumerate(profiles.items()):
        tier = ("fresh", "dungeon")[n % 2]
        rng = random.Random(f"fixture:{name}")
        kits[name] = [(t, k) for t in ("pre", "raid") for k in p["kits"][t]]
        kits[name].append((tier, sample(p, items, pool, tier, rng, CHOICES[tier])))
    fixtures(HERE.parents[1] / "tests/raid-readiness-data.lua", profiles, items, kits, total)
    (HERE / "calibration.json").write_text(json.dumps(report, indent=1) + "\n")
    print("wrote", OUT, hashlib.sha256(OUT.read_bytes()).hexdigest()[:12])


if __name__ == "__main__":
    main()
