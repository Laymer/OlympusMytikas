"""The readiness model in Python. Mytikas/Guild/Core/RaidReadiness.lua is the same model in Lua.

The two are written separately on purpose: the generator stores scores from this file in the
Lua test suite, so a mistake in either one shows up as a difference.
"""
import json
from pathlib import Path

HERE = Path(__file__).parent
STATS = ("str agi sta int heal sd arcane fire frost holy nature shadow spen spi ap rap fap hit crit haste arp exp "
         "def blockr blockv dodge parry armor barmor health mana mp5 rArcane rFire rFrost rNature rShadow phys "
         "armorx hp5").split()
SCHOOLS = ("arcane", "fire", "frost", "holy", "nature", "shadow")
SLOTS = ("head neck shoulder back chest wrist hands waist legs feet "
         "ring1 ring2 trinket1 trinket2 main off ranged").split()
SLOT_TYPE = dict(zip(SLOTS, (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 11, 12, 12, 13, 13, 14)))
CUTS = (37.5, 62.5, 87.5)
MARKS = (25.0, 50.0, 75.0, 100.0)

# Proficiencies. armor: heaviest type. weapons: db weaponType; ranged: db rangedWeaponType.
CLASSES = {
    "WARRIOR": dict(id=1, armor=4, weapons={1, 2, 3, 4, 6, 8, 9}, ranged={1, 2, 3, 4}, shield=True, dual=True),
    "PALADIN": dict(id=2, armor=4, weapons={1, 4, 6, 9}, ranged={7}, shield=True, dual=False),
    "HUNTER": dict(id=3, armor=3, weapons={1, 2, 3, 6, 8, 9}, ranged={1, 2, 3}, shield=False, dual=True),
    "ROGUE": dict(id=4, armor=2, weapons={1, 2, 3, 4, 9}, ranged={1, 2, 3, 4}, shield=False, dual=True),
    "PRIEST": dict(id=5, armor=1, weapons={2, 4, 8}, ranged={5}, shield=False, dual=False),
    "SHAMAN": dict(id=7, armor=3, weapons={1, 2, 3, 4, 8}, ranged={8}, shield=True, dual=False),
    "MAGE": dict(id=8, armor=1, weapons={2, 8, 9}, ranged={5}, shield=False, dual=False),
    "WARLOCK": dict(id=9, armor=1, weapons={2, 8, 9}, ranged={5}, shield=False, dual=False),
    "DRUID": dict(id=11, armor=2, weapons={2, 3, 4, 6, 8}, ranged={6}, shield=False, dual=False),
}

# Level 60 base values without gear: health before Stamina, Stamina, Agility and Strength of a typical race.
BASE = {
    "WARRIOR": (1689, 110, 80, 120), "PALADIN": (1381, 100, 65, 105), "HUNTER": (1467, 90, 125, 55),
    "ROGUE": (1523, 75, 130, 80), "PRIEST": (1397, 50, 40, 35), "SHAMAN": (1280, 95, 55, 85),
    "MAGE": (1370, 45, 35, 30), "WARLOCK": (1414, 65, 50, 45), "DRUID": (1483, 70, 60, 65),
}
SWING = 5200.0          # one boss swing before mitigation: the simulator's level 63 Raid Target
BOSS = 63
# Active block bonus and the share of swings it covers, damage taken in stance, block value multiplier, parry talent.
TANKS = {
    "WARRIOR": dict(block=75.0, uptime=0.9, stance=0.9, value=1.0, parry=9.0, dodge=0.0, talentBlock=5.0, anticipation=20),
    "PALADIN": dict(block=30.0, uptime=0.9, stance=1.0, value=1.3, parry=5.0, dodge=0.7, talentBlock=0.0, anticipation=20),
    "DRUID": dict(block=0.0, uptime=0.0, stance=1.0, value=0.0, parry=0.0, dodge=0.9, talentBlock=0.0,
                  armor=4.6, health=1240.0, anticipation=0),
}


def survival(kind, x, anticipation=None):
    """Reference swings a tank survives: health over the mean damage of one boss swing."""
    base, sta, agi, strength = BASE[kind]
    t = TANKS[kind]
    anticipation = t["anticipation"] if anticipation is None else anticipation
    health = base + t.get("health", 0) + 20 + 15 * (sta + x["sta"] - 20) + x["health"]
    agility = agi + x["agi"]
    armor = (x["armor"] + x["barmor"]) * t.get("armor", 1) + x["armorx"] + 2 * agility
    taken = 1 - min(0.75, armor / (armor + 400 + 85 * BOSS))
    skill = (x["def"] + anticipation - 5 * (BOSS - 60)) * 0.04
    miss = max(0.0, 5 + skill)
    dodge = max(0.0, t["dodge"] + agility * 0.05 + x["dodge"] / 12 + skill)
    parry = max(0.0, t["parry"] + x["parry"] / 15 + skill) if t["parry"] else 0.0
    total = 0.0
    for extra, share in ((t["block"], t["uptime"]), (0.0, 1 - t["uptime"])):
        left = 100.0 - min(100.0, miss + dodge + parry)
        block = min(left, max(0.0, 5 + t["talentBlock"] + x["blockr"] / 5 + skill + extra)) if t["value"] and x["shield"] else 0.0
        left -= block
        crit = min(left, max(0.0, 5 - skill))
        left -= crit
        crush = min(left, 15.0)
        left -= crush
        hit = SWING * taken * t["stance"]
        value = (x["blockv"] + 0.05 * (strength + x["str"])) * t["value"]
        mean = block * max(0.0, hit - value) + crit * 2 * hit + crush * 1.5 * hit + left * hit
        total += share * mean / 100
    return health / max(total, 1.0)


def health(cls, x):
    base, sta, _, _ = BASE[cls]
    return base + 20 + 15 * (sta + x["sta"] - 20) + x["health"]


def linear(weights, x):
    """Weighted stats without hit, expertise and weapons, in a fixed order."""
    return sum(weights.get(k, 0.0) * x[k] for k in STATS if k not in ("hit", "exp"))


def index(p, x, weights=None, cap=None):
    w = weights or p["weights"]
    limit = max(0, p["hitCap"] - p["hitTalent"]) if cap is None else cap
    j = linear(w, x)
    j += w.get("hit", 0) * min(x["hit"], limit) + w.get("hitOver", 0) * max(0, x["hit"] - limit)
    room = p.get("expCap", 65)
    j += w.get("exp", 0) * min(x["exp"], room) + w.get("expOver", 0) * max(0, x["exp"] - room)
    j += w.get("mhDps", 0) * x["mhDps"] + w.get("ohDps", 0) * x["ohDps"] + w.get("rDps", 0) * x["rDps"]
    return j + x["bonus"]


def place(anchors, j):
    """Points on the line through (0, 0), (A1, 25), (A2, 50), (A3, 75), (A4, 100)."""
    low, floor = 0.0, 0.0
    for a, mark in zip(anchors, MARKS):
        if j <= a:
            return floor + (mark - floor) * max(0.0, j - low) / (a - low)
        low, floor = a, mark
    return 100.0


def limit(p, x, anticipation=None):
    if p.get("tank"):
        return min(100.0, 75.0 * survival(p["tank"], x, anticipation) / p["survival"])
    empty = {k: 0 for k in x}
    low, high = health(p["cls"], empty), p["survival"]
    return min(100.0, 50.0 + 50.0 * max(0.0, health(p["cls"], x) - low) / (high - low))


def score(p, x, anticipation=None):
    return min(place(p["anchors"], index(p, x)), limit(p, x, anticipation))


def label(value):
    return sum(value >= cut for cut in CUTS) + 1


class Items:
    """Item facts from the pinned db.json, read the way the client reports them."""

    def __init__(self, path):
        data = json.loads(Path(path).read_text())
        self.items = {i["id"]: i for i in data["items"]}
        self.caster = {s["id"] for s in data["randomSuffixes"] if s.get("reducedCasterDps")}
        self.suffixes = {s["id"]: s["unitStats"]["stats"] for s in data["randomSuffixes"]}
        self.enchants = {}
        for e in data["enchants"]:
            for kind in [e["type"]] + e.get("extraTypes", []):
                self.enchants.setdefault((e["effectId"], kind), e)
        self.sets = {int(k): {int(n): s for n, s in v.items()}
                     for k, v in json.loads((HERE / "sets.json").read_text()).items()}
        self.zones = {z["id"]: z["name"] for z in data["zones"]}

    def level(self, item):
        return item["scalingOptions"]["0"].get("ilvl", 0)

    def dps(self, item, suffix=0):
        scale = item["scalingOptions"]["0"]
        if suffix in self.caster:
            scale = scale.get("reducedCasterWeaponDamage", scale)
        return scale.get("unroundedDps", 0)

    def stats(self, item, suffix=0):
        scale = item["scalingOptions"]["0"]
        out = {STATS[int(k)]: v for k, v in scale.get("stats", {}).items()}
        for k, share in enumerate(self.suffixes.get(suffix, ())):
            if share:
                out[STATS[k]] = out.get(STATS[k], 0) + int(share * scale.get("randPropPoints", 0) / 10000 + 0.5)
        return out

    def enchant(self, effect, slot):
        return self.enchants.get((effect, SLOT_TYPE[slot]))

    def enchant_stats(self, effect, slot):
        e = self.enchant(effect, slot)
        return {STATS[k]: v for k, v in enumerate(e["unitStats"]["stats"]) if v} if e else {}

    def effect(self, item):
        return bool(item.get("itemEffects") or item.get("procRate") or item.get("effectStats"))

    def two_hand(self, item):
        return item.get("handType") == 4

    def usable(self, cls, item):
        c = CLASSES[cls]
        if item.get("reqLvl", 0) > 60 or (item.get("classAllowlist") and c["id"] not in item["classAllowlist"]):
            return False
        kind = item.get("type")
        if kind == 13:
            weapon = item.get("weaponType")
            if weapon == 7:
                return c["shield"]
            if weapon == 5:
                return cls != "HUNTER"
            if self.two_hand(item) and (cls == "ROGUE" or weapon not in (1, 4, 6, 8, 9)
                                        or cls in ("PRIEST", "MAGE", "WARLOCK") and weapon != 8):
                return False
            return weapon in c["weapons"]
        if kind == 14:
            return item.get("rangedWeaponType") in c["ranged"]
        return kind in (2, 4, 11, 12) or item.get("armorType", 0) <= c["armor"]

    def compatible(self, cls, slot, item, effect):
        e = self.enchant(effect, slot)
        if not e or e.get("classAllowlist") and CLASSES[cls]["id"] not in e["classAllowlist"]:
            return False
        shape, weapon = e.get("enchantType", 0), item.get("weaponType")
        if (shape == 2) != (weapon == 7) or (shape == 5) != (weapon == 5):
            return False
        if shape == 1 and not self.two_hand(item) or shape == 4 and weapon != 8:
            return False
        return slot != "ranged" or item.get("rangedWeaponType") in (1, 2, 3)

    def invalid(self, cls, kit):
        if len(kit) != len(SLOTS):
            return "length"
        counts, seen, faction = {}, set(), None
        for slot, worn in zip(SLOTS, kit):
            if not worn.get("id"):
                if worn.get("enchant") or worn.get("randomSuffix"):
                    return slot
                continue
            item = self.items.get(worn["id"])
            if not item or item.get("type") != SLOT_TYPE[slot] or not self.usable(cls, item):
                return slot
            if slot == "main" and (item.get("handType") == 3 or item.get("weaponType") in (5, 7)):
                return slot
            if slot == "off":
                if self.two_hand(self.items.get(kit[14].get("id"), {})):
                    return slot
                if item.get("handType") not in (2, 3) or (item.get("weaponType") not in (5, 7) and not CLASSES[cls]["dual"]):
                    return slot
            if worn.get("enchant") and not self.compatible(cls, slot, item, worn["enchant"]):
                return slot + " enchant"
            suffix = worn.get("randomSuffix")
            if suffix or item.get("randomSuffixOptions"):
                if suffix not in item.get("randomSuffixOptions", ()) or suffix not in self.suffixes:
                    return slot + " suffix"
            if item.get("unique") and item["id"] in seen:
                return slot + " unique"
            seen.add(item["id"])
            group = item.get("limitCategory")
            if group:
                counts[group] = counts.get(group, 0) + 1
                if counts[group] > item["limitQuantity"]:
                    return slot + " category"
            if item.get("factionRestriction"):
                if faction and faction != item["factionRestriction"]:
                    return slot + " faction"
                faction = item["factionRestriction"]
        return None

    def total(self, kit, tables=None):
        """Sum a kit: a list of 17 {id, enchant, randomSuffix} in SLOTS order. tables: generated effect values."""
        x = {k: 0 for k in STATS}
        x.update(mhDps=0.0, ohDps=0.0, rDps=0.0, shield=False, bonus=0.0)
        sets = {}
        for slot, worn in zip(SLOTS, kit):
            item = self.items.get(worn.get("id") or 0)
            if not item:
                continue
            for k, v in self.stats(item, worn.get("randomSuffix", 0)).items():
                x[k] += v
            for k, v in self.enchant_stats(worn.get("enchant", 0), slot).items():
                x[k] += v
            dps = self.dps(item, worn.get("randomSuffix", 0))
            if slot in ("main", "off", "ranged"):
                x[{"main": "mhDps", "off": "ohDps", "ranged": "rDps"}[slot]] += dps
            if item.get("weaponType") == 7 and item["type"] == 13:
                x["shield"] = True
            if item.get("setId"):
                sets.setdefault(item["setId"], set()).add(item["id"])
            if tables:
                x["bonus"] += tables["effects"].get(str(item["id"]), 0)
                x["bonus"] += tables["enchants"].get(f"{worn.get('enchant', 0)}:{SLOT_TYPE[slot]}", 0)
        for set_id, worn in sets.items():
            for need, stats in self.sets.get(set_id, {}).items():
                if len(worn) >= need:
                    for k, v in stats.items():
                        x[k] += v
        return x
