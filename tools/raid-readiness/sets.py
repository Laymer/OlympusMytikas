"""Write sets.json: the plain stat bonuses of item sets, from the pinned simulator source.

    python3 -I sets.py SIM_REPO

Bonuses against one creature type, procs and cooldown changes are left out. The addon lists a set
with such a bonus as "not scored".
"""
import json
import re
import sys
from pathlib import Path

# Sets written by hand in the simulator: id -> pieces -> stats, read from the comments beside each bonus.
SPELL = {"sd": 23, "heal": 23}
MANA = {"mp5": 8}
HAND = {
    471: {2: {"sta": 5}, 3: {"crit": 14}}, 486: {2: {"sta": 5}, 3: {"crit": 14}},
    1: {3: {"ap": 20, "rap": 20}, 5: {"crit": 14}},
    161: {2: {"rArcane": 5}}, 163: {2: {"rShadow": 10}, 5: {"hit": 10}},
    2133: {2: {"rShadow": 5}, 3: {"int": 10}},
    2134: {2: {"rArcane": 5}, 3: {"spi": 10}},
    2136: {2: {"rFire": 10}, 3: {"sta": 15}},
    492: {3: {"def": 15, "armor": 150}},
    520: {3: {"spen": 5}}, 1972: {6: {"heal": 22, "sd": 8}},
    321: {2: {"def": 7}, 3: {"hit": 10}, 5: {"str": 20}, 6: {"crit": 14}},
    1968: {2: {"rShadow": 10}, 3: {"str": 20}, 4: {"hp5": 20}, 5: {"hit": 20}, 6: {"holy": 29}},
    181: {3: {"sd": 18}, 6: MANA}, 182: {3: {"sd": 18}, 6: MANA}, 183: {3: {"sd": 18}, 6: MANA},
    185: {3: {"sd": 18, "ap": 30, "rap": 30}, 6: MANA}, 186: {3: {"ap": 30, "rap": 30}, 6: MANA},
    187: {3: {"sd": 18}, 6: MANA}, 188: {3: {"sd": 18}, 6: MANA},
    1671: {3: MANA, 6: SPELL}, 1675: {3: MANA, 6: SPELL}, 1681: {3: MANA, 6: SPELL}, 1673: {3: MANA, 6: SPELL},
    1679: {3: MANA, 6: SPELL}, 1667: {3: MANA, 6: {"ap": 40, "rap": 40, **SPELL}}, 1669: {3: MANA, 6: {"ap": 40, "rap": 40}},
    189: {3: {"str": 15}}, 1778: {6: {"str": 20}}, 184: {3: {"ap": 30, "rap": 30}}, 1676: {6: {"ap": 40, "rap": 40}},
    121: {3: {"ap": 10, "rap": 10}, 5: {"hit": 20}}, 2135: {2: {"armor": 100}, 3: {"def": 5}},
    124: {2: {"def": 3}, 5: {"exp": 20}}, 123: {2: {"ap": 10, "rap": 10}, 5: {"crit": 21}},
    122: {2: {"hit": 5}, 5: SPELL}, 2131: {2: {"str": 22}},
    2102: {2: {"haste": 10}}, 2103: {2: {"def": 7}, 4: {"exp": 12}}, 2109: {2: {"spi": 10}, 4: {"heal": 26, "sd": 9}},
    2110: {2: {"haste": 10}}, 2111: {2: {"hit": 10}}, 2101: {2: {"haste": 10}},
    2104: {2: {"spi": 10}, 4: {"heal": 26, "sd": 9}}, 2105: {2: {"hit": 10}}, 2114: {2: {"hit": 10}},
    2115: {2: {"haste": 10}}, 2113: {2: {"def": 7}, 4: {"exp": 12}}, 2098: {2: {"hit": 10}}, 2106: {2: {"haste": 10}},
    2107: {2: {"spi": 10}, 4: {"heal": 26, "sd": 9}}, 2108: {2: {"def": 7}, 4: {"exp": 12}}, 2100: {2: {"hit": 10}},
}

def resistances(value):
    return {k: value for k in ("rArcane", "rFire", "rFrost", "rNature", "rShadow")}


# Class-specific set registrations in sim/<class>/item_sets.go and items.go.
for key in (2101, 2102, 2106, 2110, 2115):
    HAND[key][4] = {"ap": 24, "rap": 24}  # 1335843
for key in (2098, 2100, 2105, 2111, 2114):
    HAND[key][4] = {"sd": 14, "heal": 14}  # 1335846
HAND[241] = {2: resistances(10)}
for keys, early, late in (
    ((344, 345, 346, 549, 2080, 2081, 541, 547), SPELL, {"sta": 20}),
    ((389, 390, 391, 392, 2078, 2079), {"sta": 20}, SPELL),
    ((539, 551, 2072, 2075), {"sd": 15, "heal": 44}, {"sta": 20}),
    ((2073, 2074, 2076, 2077), {"sta": 20}, {"sd": 15, "heal": 44}),
):
    for key in keys:
        HAND[key] = {2: early, 6: late}
for key in (182, 183, 184, 185, 186, 187, 188, 189, 1667, 1669, 1671, 1673, 1675, 1676, 1679, 1681, 1778):
    HAND[key][2] = resistances(8)
for key in (121, 122, 123, 124):
    HAND[key][4] = resistances(5)


RULES = (
    (r"^\+(\d+) All Resistances\.$", resistances),
    (r"^\+(\d+) Attack Power\.$", lambda v: {"ap": v, "rap": v}),
    (r"^\+(\d+) (Strength|Agility|Stamina|Intellect|Spirit)\.$", None),
    (r"^Increases Spirit by (\d+)\.$", lambda v: {"spi": v}),
    (r"^\+(\d+) Armor\.$", lambda v: {"armor": v}),
    (r"^Improves your chance to hit by ([\d.]+)%\.$", lambda v: {"hit": 10 * v}),
    (r"^Improves your chance to get a critical strike(?: with (?:melee attacks|spells))? by ([\d.]+)%\.$",
     lambda v: {"crit": 14 * v}),
    (r"^Restores (\d+) mana per 5 sec\.$", lambda v: {"mp5": v}),
    (r"^Increases damage and healing done by magical spells and effects by up to (\d+)\.$",
     lambda v: {"sd": v, "heal": v}),
)


def parse(text):
    found = re.match(r"^Increases healing done by up to (\d+) and damage done by up to (\d+) for all", text)
    if found:
        return {"heal": int(found[1]), "sd": int(found[2])}
    for pattern, make in RULES:
        found = re.match(pattern, text)
        if found:
            value = float(found[1])
            value = int(value) if value == int(value) else value
            stats = make(value) if make else {found[2][:3].lower(): value}
            return {k: int(v) if v == int(v) else v for k, v in stats.items()}


def main():
    repo = Path(sys.argv[1])
    source = (repo / "sim/common/forever/item_sets_auto_gen.go").read_text()
    out = {str(k): {str(n): s for n, s in v.items()} for k, v in HAND.items()}
    for m in re.finditer(r'New(?:Parsed|ParsedProfession)ItemSet\((\d+), "([^"]+)"(.*?)\n\t?\}\)', source, re.S):
        for text, pieces in re.findall(r"// ([^\n]+)\n\s*// https[^\n]+\n\s*(\d): \{", m[3]):
            stats = parse(text)
            if stats:
                out.setdefault(m[1], {}).setdefault(pieces, {}).update(stats)
    path = Path(__file__).with_name("sets.json")
    path.write_text(json.dumps(out, indent=0, sort_keys=True) + "\n")
    print(len(out), "sets with plain stat bonuses")


if __name__ == "__main__":
    main()
