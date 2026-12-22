"""Offline checks for calibration inputs. No simulator or private gear lists needed."""
import json
import sys
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1] / "tools" / "raid-readiness"
sys.path.insert(0, str(TOOLS))
import readiness as model
import validate


class Calibration(unittest.TestCase):
    def setUp(self):
        self.items = model.Items.__new__(model.Items)
        self.items.items = {
            1: {"id": 1, "type": 13, "handType": 4, "weaponType": 4},
            2: {"id": 2, "type": 13, "handType": 2, "weaponType": 4},
            3: {"id": 3, "type": 13, "handType": 3, "weaponType": 7},
            4: {"id": 4, "type": 12, "unique": True},
            5: {"id": 5, "type": 13, "handType": 4, "weaponType": 9},
            6: {"id": 6, "type": 11, "limitCategory": 34, "limitQuantity": 1},
            7: {"id": 7, "type": 11, "limitCategory": 34, "limitQuantity": 1},
        }
        self.items.enchants = {(8, 13): {"enchantType": 1}, (9, 13): {"enchantType": 2}}

    def test_hands(self):
        kit = [{} for _ in model.SLOTS]
        kit[14] = {"id": 1}
        self.assertTrue(self.items.invalid("PRIEST", kit))
        self.assertFalse(self.items.invalid("SHAMAN", kit))
        kit[15] = {"id": 3, "enchant": 9}
        self.assertTrue(self.items.invalid("SHAMAN", kit))
        kit[14] = {"id": 2}
        self.assertFalse(self.items.invalid("SHAMAN", kit))
        kit[15] = {"id": 2}
        self.assertTrue(self.items.invalid("SHAMAN", kit))
        self.assertFalse(self.items.invalid("WARRIOR", kit))
        kit[14]["enchant"] = 8
        self.assertTrue(self.items.invalid("WARRIOR", kit))
        for cls in ("MAGE", "WARLOCK", "ROGUE"):
            self.assertFalse(self.items.usable(cls, self.items.items[5]))

    def test_restrictions(self):
        kit = [{} for _ in model.SLOTS]
        kit[12] = kit[13] = {"id": 4}
        self.assertTrue(self.items.invalid("WARRIOR", kit))
        kit[13] = {}
        kit[10], kit[11] = {"id": 6}, {"id": 7}
        self.assertTrue(self.items.invalid("WARRIOR", kit))
        kit[11] = {}
        self.assertFalse(self.items.invalid("WARRIOR", kit))

    def test_suffix_damage(self):
        self.items.caster = {13}
        item = {"scalingOptions": {"0": {"unroundedDps": 31, "reducedCasterWeaponDamage": {"unroundedDps": 23}}}}
        self.assertEqual(self.items.dps(item, 13), 23)
        self.assertEqual(self.items.dps(item, 14), 31)

    def test_release_evidence(self):
        data = json.loads((TOOLS / "validation.json").read_text())
        profiles = json.loads((TOOLS / "profiles.json").read_text())
        report = json.loads((TOOLS / "calibration.json").read_text())
        self.assertEqual(data["revision"], report["revision"])
        self.assertEqual(data["commit"], report["commit"])
        self.assertEqual(len(data["sensitivity"]), 28)
        self.assertEqual(sum(r["kits"] for r in data["simulated"]), 552)
        self.assertTrue(any(r["independent"] for r in data["holdouts"]))
        failures = {r["profile"] for group in ("simulated", "sensitivity", "order", "holdouts")
                    for r in data[group] if r["pass"] is False}
        self.assertEqual(failures, {k for k, p in profiles.items() if p.get("failed")})
        self.assertEqual(sorted(failures), data["failed"])
        self.assertEqual(validate.concordance([75, 75], [1, 2]), 0.5)
        for row in data["simulated"]:
            if row["model"] < row["itemLevel"]:
                self.assertFalse(row["pass"])
