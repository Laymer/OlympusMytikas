"""Run the pinned wowsims/forever command line on reference and test kits.

Only maintainers who recalibrate need this. The simulator is never part of the addon.
Every run uses a fixed seed, so repeated runs give the same numbers.
"""
import copy
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path

SEED = 20261222
SLOTS = ("head neck shoulder back chest wrist hands waist legs feet "
         "ring1 ring2 trinket1 trinket2 main off ranged").split()

PHYSICAL = {
    "raidBuffs": {"powerWordFortitude": True, "markOfTheWild": True, "strengthOfEarthTotem": 1,
                  "windfuryTotem": True, "graceOfAirTotem": 1, "leaderOfThePack": True, "battleShout": 1},
    "buffs": {"greaterBlessingOfKings": True, "greaterBlessingOfMight": 1},
    "debuffs": {"giftOfArthas": True, "exposeArmor": True, "faerieFire": True, "sunderArmor": True,
                "curseOfRecklessness": True},
    "partyBuffs": {},
}
CASTER = {
    "raidBuffs": {"prayerOfSpirit": True, "arcaneIntellect": True, "markOfTheWild": True,
                  "powerWordFortitude": True, "moonkinAura": True},
    "buffs": {"greaterBlessingOfKings": True, "greaterBlessingOfWisdom": 1},
    "debuffs": {"curseOfElements": True, "judgementOfWisdom": True},
    "partyBuffs": {"manaSpringTotem": 2, "manaTideTotems": 1, "darkInspiration": 5},
}
HEALING = {"hps": 550, "cadenceSeconds": 0.63, "cadenceVariation": 1.45, "absorbFrac": 0.033,
           "burstWindow": 6, "inspirationUptime": 0.53}
TARGET = {
    "id": 31146, "name": "Raid Target", "level": 63, "spellSchool": "SpellSchoolPhysical",
    "swingSpeed": 3, "minBaseDamage": 4843, "damageSpread": 0.116, "parryHaste": True, "canCrush": True,
}
ENCOUNTER = {"duration": 180, "durationVariation": 5, "executeProportion20": 0.2, "executeProportion35": 0.35,
             "zoneId": 16871}  # The Barrow Deeps


class Simulator:
    def __init__(self, repo, cli, iterations=5000):
        self.repo, self.cli, self.iterations = Path(repo), str(cli), iterations
        names = (self.repo / "ui/features/settings/model/consumables_auto_gen.ts").read_text()
        self.consumables = {n: int(i) for n, i in re.findall(r"export const (\w+) = \{ id: (\d+) \}", names)}
        self.stats = {}
        proto = (self.repo / "proto/common.proto").read_text()
        block = re.search(r"enum Stat \{(.*?)\n\}", proto, re.S)[1]
        for name, index in re.findall(r"Stat(\w+) = (\d+);", block):
            self.stats[name] = int(index)

    def siml(self, path):
        out = subprocess.run([self.cli, "siml", "parse", "-json", str(self.repo / path)],
                             capture_output=True, text=True, cwd=self.repo)
        if out.returncode:
            raise RuntimeError(out.stderr)
        return json.loads(out.stdout)

    def load(self, path):
        return self.siml(path) if path.endswith(".siml") else json.loads((self.repo / path).read_text())

    def kit(self, path, key=None):
        data = self.load(path)
        if key:
            data = data["player"]["equipment"]
        return [dict(item) for item in data["items"]] + [{}] * (17 - len(data["items"]))

    def settings(self, spec):
        """IndividualSimSettings for one entry of profiles.json's "sim" field."""
        if "settings" in spec:
            base = self.load(spec["settings"])
            for path in spec.get("over", []):
                build = self.load(path)
                for key, value in build.items():
                    if key == "player":
                        base["player"].update(value)
                    elif value:
                        base[key] = value
            if "rotation" in spec:
                base["player"]["rotation"] = self.load(spec["rotation"])
            return base
        group = copy.deepcopy(CASTER if spec.get("caster") else PHYSICAL)
        consumables = {}
        for key, value in spec["consumables"].items():
            consumables[key] = [self.consumables[v] for v in value] if isinstance(value, list) \
                else self.consumables[value]
        player = {
            "race": spec["race"], "class": spec["class"], "talentsString": spec["talents"],
            "consumables": consumables, "buffs": group["buffs"],
            "profession1": "Engineering", "profession2": spec.get("profession", "Blacksmithing"),
            "rotation": self.load(spec["rotation"]), spec["message"]: {"options": spec.get("options", {})},
            "distanceFromTarget": spec.get("distance", 25), "reactionTimeMs": 150, "reactionTimeMaxMs": 350,
            "channelClipDelayMs": 100, "channelClipDelayMaxMs": 250,
        }
        player["rotation"].setdefault("type", "TypeAPL")
        for variable in player["rotation"].get("valueVariables", []):
            if variable["name"] in spec.get("variables", {}):
                variable["value"] = {"const": {"val": spec["variables"][variable["name"]]}}
        settings = {"player": player, **{k: group[k] for k in ("raidBuffs", "debuffs", "partyBuffs")}}
        if spec.get("tank"):
            settings["tanks"] = [{"type": "Player"}]
            player.update(healingModel=HEALING, inFrontOfTarget=True, distanceFromTarget=0)
        return settings

    def request(self, settings, items, bonus=None, iterations=None):
        player = copy.deepcopy(settings["player"])
        player["equipment"] = {"items": items}
        player.pop("itemSwap", None)
        player["enableItemSwap"] = False
        if bonus:
            stats = [0.0] * len(self.stats)
            for name, value in bonus.items():
                stats[self.stats[name]] = value
            player["bonusStats"] = {"stats": stats}
        target = dict(TARGET)
        values = [0.0] * len(self.stats)
        values[self.stats["Health"]], values[self.stats["Armor"]] = 1428900, 3731
        values[self.stats["AttackPower"]], values[self.stats["BlockValue"]] = 321.4, 54
        target["stats"] = values
        raid = {"parties": [{"players": [player], "buffs": settings.get("partyBuffs", {})}] + [{}] * 4,
                "buffs": settings.get("raidBuffs", {}), "debuffs": settings.get("debuffs", {}),
                "tanks": settings.get("tanks", []), "numActiveParties": 1}
        return {"raid": raid, "encounter": {**ENCOUNTER, "targets": [target]}, "type": "SimTypeIndividual",
                "simOptions": {"iterations": iterations or self.iterations, "randomSeed": SEED}}

    def run(self, settings, items, bonus=None, iterations=None):
        with tempfile.TemporaryDirectory() as folder:
            source, result = os.path.join(folder, "in.json"), os.path.join(folder, "out.json")
            Path(source).write_text(json.dumps(self.request(settings, items, bonus, iterations)))
            done = subprocess.run([self.cli, "sim", "--infile", source, "--outfile", result],
                                  capture_output=True, text=True)
            if done.returncode:
                raise RuntimeError(done.stderr[-2000:])
            data = json.loads(Path(result).read_text())
        if data.get("error"):
            raise RuntimeError(json.dumps(data["error"])[:2000])
        player = data["raidMetrics"]["parties"][0]["players"][0]
        n = data["iterationsDone"]
        out = {}
        for key, name in (("dps", "dps"), ("threat", "tps"), ("dtps", "dtps"), ("tmi", "tmi")):
            value = player.get(key) or {}
            out[name] = value.get("avg", 0.0)
            out[name + "_se"] = value.get("stdev", 0.0) / n ** 0.5
        # A pet's damage counts for its owner.
        return out
