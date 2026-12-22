"""Measure stat weights, hit value, item effects and enchant effects with the pinned simulator.

    python3 -I measure.py SIM_REPO SIM_CLI hit|weights|effects [PROFILE...]

Results are merged into measured.json, which generate.py reads. The addon never runs this.
"""
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import readiness as model  # noqa: E402
from simulate import Simulator  # noqa: E402

MELEE = {"str": ("Strength", 40), "agi": ("Agility", 40), "ap": ("AttackPower", 80), "crit": ("CritRating", 42),
         "haste": ("HasteRating", 40), "exp": ("ExpertiseRating", 20), "arp": ("ArmorPenetration", 100),
         "int": ("Intellect", 40), "sd": ("SpellDamage", 40)}
CASTER = {"sd": ("SpellDamage", 40), "int": ("Intellect", 40), "spi": ("Spirit", 40), "crit": ("CritRating", 42),
          "haste": ("HasteRating", 40), "spen": ("SpellPiercing", 20), "mp5": ("MP5", 20)}
SCHOOL = {k: (k.title() + "Damage", 40) for k in model.SCHOOLS}
DEFENCE = {"sta": ("Stamina", 40), "def": ("DefenseRating", 20), "dodge": ("DodgeRating", 36),
           "parry": ("ParryRating", 45), "blockr": ("BlockRating", 25), "blockv": ("BlockValue", 40),
           "armor": ("Armor", 600), "health": ("Health", 500)}


def kit_of(sim, ref):
    return sim.kit(*ref) if isinstance(ref, list) else sim.kit(ref)


def goal(p, r):
    return r["dps"]


def slope(sim, st, kit, stat, step, iterations, extra=None, key="dps"):
    up = sim.run(st, kit, {**(extra or {}), stat: (extra or {}).get(stat, 0) + step}, iterations)
    down = sim.run(st, kit, {**(extra or {}), stat: (extra or {}).get(stat, 0) - step}, iterations)
    return {k: (up[k] - down[k]) / (2 * step) for k in ("dps", "tps", "tmi", "dtps")}


def reference(p):
    return ("sd", "SpellDamage", 40) if p["weapons"] == "caster" else \
        ("rap", "RangedAttackPower", 80) if p["cls"] == "HUNTER" else ("ap", "AttackPower", 80)


def hits(sim, items, p):
    st, kit = sim.settings(p["sim"]), kit_of(sim, p["pre"][0])
    if items.invalid(p["cls"], kit):
        raise ValueError("invalid hit kit")
    have = items.total(kit)["hit"]
    cap = p["hitCap"] - p["hitTalent"]
    dps = {n: sim.run(st, kit, {"HitRating": cap + n - have}, 20000)["dps"] for n in (-40, -5, 5, 45)}
    return {"below": round((dps[-5] - dps[-40]) / 35, 5), "above": round((dps[45] - dps[5]) / 40, 5)}


def weights(sim, items, p):
    st, kit = sim.settings(p["sim"]), kit_of(sim, p["pre"][0])
    if items.invalid(p["cls"], kit):
        raise ValueError("invalid weight kit")
    wanted = {**CASTER, **SCHOOL} if p["weapons"] == "caster" else dict(MELEE)
    if p["cls"] == "HUNTER":
        wanted["rap"] = ("RangedAttackPower", 80)
    if p.get("tank"):
        wanted.update(DEFENCE)
    # Published weights only need a cross-check; the rest are used by the model.
    iterations = 20000 if p["source"] == "measured" else 5000
    out = {}
    for key, (stat, step) in wanted.items():
        out[key] = {k: round(v, 5) for k, v in slope(sim, st, kit, stat, step, iterations).items()}
    return out


def unit(p, measured):
    """DPS (threat for tanks) that one point of the profile's index stands for."""
    w, slopes = p["weights"], measured["weights"][p["id"]]
    if p.get("tank"):
        return slopes["str"]["tps"] / 0.6 if p["source"] == "measured" else slopes["ap"]["tps"] / w["ap"]
    ref = reference(p)[0]
    return slopes[ref]["dps"] / (w.get(ref) or 1)


def implemented(repo):
    """IDs named in the simulator's code outside comments and tests: only these items can show an effect."""
    ids = set()
    for path in (Path(repo) / "sim").rglob("*.go"):
        if not path.name.endswith("_test.go"):
            code = re.sub(r"(?m)^\s*//.*$", "", path.read_text())
            ids.update(int(n) for n in re.findall(r"\b\d{4,6}\b", code))
    return ids


def suits(p, item, slot):
    """Whether the item's shape fits the slot for this spec; the kit's other weapon stays."""
    from generate import hand_ok
    return hand_ok(p, item, slot)


def effects(sim, items, p, measured, known):
    """Points of on-use, equip and proc effects: what a kit gains beyond the item's plain stats.

    Both sides are simulated. The comparison run has the slot empty (weapons: the kit's own weapon) and gets
    the difference in plain stats as bonus stats. A gain below three standard errors counts as not measured,
    because it may also mean that the simulator does not know the effect.
    """
    names = {"str": "Strength", "agi": "Agility", "sta": "Stamina", "int": "Intellect", "spi": "Spirit",
             "sd": "SpellDamage", "ap": "AttackPower", "rap": "RangedAttackPower", "fap": "FeralAttackPower",
             "hit": "HitRating", "crit": "CritRating", "haste": "HasteRating", "arp": "ArmorPenetration",
             "exp": "ExpertiseRating", "def": "DefenseRating", "blockr": "BlockRating", "blockv": "BlockValue",
             "dodge": "DodgeRating", "parry": "ParryRating", "armor": "Armor", "health": "Health", "mana": "Mana",
             "mp5": "MP5", "spen": "SpellPiercing", **{k: k.title() + "Damage" for k in model.SCHOOLS}}
    st, kit = sim.settings(p["sim"]), kit_of(sim, p["pre"][0])
    per, key = unit(p, measured), "tps" if p.get("tank") else "dps"
    cache, out, tested = {}, {"items": {}, "enchants": {}, "tested": 0}, 0

    def run(worn, bonus):
        name = json.dumps([worn, sorted(bonus.items())])
        if name not in cache:
            cache[name] = sim.run(st, worn, bonus, 4000)
        return cache[name]

    def legal(slot, piece):
        return not items.invalid(p["cls"], [*kit[:slot], piece, *kit[slot + 1:]])

    def gain(slot, before, after, plain):
        a = run([*kit[:slot], after, *kit[slot + 1:]], {})
        b = run([*kit[:slot], before, *kit[slot + 1:]], {names[k]: v for k, v in plain.items() if k in names and v})
        error = (a[key + "_se"] ** 2 + b[key + "_se"] ** 2) ** 0.5
        return a[key] - b[key], error

    for item in sorted(items.items.values(), key=lambda i: i["id"]):
        if not (item.get("type") and item["id"] in known and items.effect(item) and item.get("phase") == 1 and item.get("sources") and item["quality"] >= 2):
            continue
        if items.level(item) < 54 or not items.usable(p["cls"], item):
            continue
        slots = [n for n, s in enumerate(model.SLOTS) if model.SLOT_TYPE[s] == item["type"] and suits(p, item, s)]
        if not slots:
            continue
        slot, stats = slots[0], items.stats(item)
        # Plain stats that mean nothing to the spec mark the item as somebody else's.
        if item["type"] not in (12, 13, 14) and not any(p["guide"].get(k) for k in stats):
            continue
        worn, extra = {}, 0.0
        if item["type"] in (13, 14):
            worn = {"id": kit[slot].get("id")}
            old = items.items.get(worn["id"])
            if not old:
                if item["type"] == 13:
                    continue
                old = {"scalingOptions": {"0": {}}}
            for k, v in items.stats(old).items():
                stats[k] = stats.get(k, 0) - v
            share = p["guide"].get(("mhDps", "ohDps", "rDps")[slot - 14], 0)
            extra = share * (item["scalingOptions"]["0"].get("unroundedDps", 0)
                             - old["scalingOptions"]["0"].get("unroundedDps", 0))
        if not legal(slot, worn) or not legal(slot, {"id": item["id"]}):
            continue
        value, error = gain(slot, worn, {"id": item["id"]}, stats)
        value, error = value / per - extra, error / per
        tested += 1
        if value > 3 * error and value > 1:
            out["items"][str(item["id"])] = round(value * (0.6 if p.get("tank") else 1), 1)
    if p["weapons"] != "caster":
        for (effect, kind), e in sorted(items.enchants.items()):
            slot = {13: 14, 14: 16}.get(kind)
            if not slot or e.get("phase") != 1 or not e.get("sources") or not kit[slot].get("id"):
                continue
            if kind == 14 and p["cls"] != "HUNTER" or e.get("enchantType") == 1 and p["weapons"] != "2h":
                continue
            if e.get("enchantType") == 2:
                slot = 15
                if p["weapons"] != "shield":
                    continue
            if e.get("enchantType") == 5 or not (e.get("weaponDamage") or e.get("procKind") or e.get("enchantEffects")):
                continue
            bare = {"id": kit[slot]["id"]}
            if not legal(slot, bare) or not legal(slot, {**bare, "enchant": effect}):
                continue
            plain = {model.STATS[k]: v for k, v in enumerate(e["unitStats"]["stats"]) if v}
            value, error = gain(slot, bare, {**bare, "enchant": effect}, plain)
            value, error = value / per, error / per
            tested += 1
            if value > 3 * error and value > 1:
                out["enchants"][f"{effect}:{kind}"] = round(value * (0.6 if p.get("tank") else 1), 1)
    out["tested"] = tested
    return out


def main():
    repo, cli, what, *only = sys.argv[1:]
    sim, items = Simulator(repo, cli), model.Items(Path(repo) / "assets/database/db.json")
    profiles = json.loads((HERE / "profiles.json").read_text())
    path = HERE / "measured.json"
    data = json.loads(path.read_text()) if path.exists() else {}
    known = implemented(repo) if what == "effects" else set()
    for name, p in profiles.items():
        if "sim" not in p or (only and name not in only):
            continue
        p["id"] = name
        if what == "effects":
            from generate import final_weights
            p["guide"], _ = final_weights(p, data)
            p["weights"] = p["guide"]
            result = effects(sim, items, p, data, known)
        else:
            result = {"hit": hits, "weights": weights}[what](sim, items, p)
        data.setdefault(what, {})[name] = result
        path.write_text(json.dumps(data, indent=1, sort_keys=True) + "\n")
        print(name, json.dumps(data[what][name])[:200], flush=True)


if __name__ == "__main__":
    main()
