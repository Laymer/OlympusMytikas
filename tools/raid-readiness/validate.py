"""Check the calibrated model against data it was not fitted to.

    python3 -I validate.py SIM_REPO SIM_CLI [HOLDOUT.json] [--kits N]

HOLDOUT.json is not in the repository, because the lists belong to their authors:
{"PROFILE": {"author pre": [17 item IDs in slot order, 0 for none], "author raid": [...]}}
The key ends with the tier the author gives the list. Writes validation.json (results, no item lists).

Thresholds were set before the first run and are not to be changed after seeing results:
  1. an independent pre-raid list scores 50 to 87.5; lists sharing more than half their items with a
     calibration kit do not count;
  2. raid lists score above pre-raid lists of the same author;
  3. the score orders kits by simulated output better than item level does;
  4. Protection Warrior: the threat and survival parts follow the simulator's threat and damage taken;
  5. changing one weight by 25% moves the label of at most 10% of kits (sampled, reference and mixed ones).
Reported without a threshold: published lists without the enchants added here, the share of moved labels
among mixed kits only, and what another assumption about dungeon finds would change.
"""
import json
import random
import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import generate as gen  # noqa: E402
import readiness as model  # noqa: E402
from simulate import Simulator  # noqa: E402


def concordance(xs, ys):
    """Share of pairs that xs orders like ys; a tie counts half."""
    good = pairs = 0
    for i in range(len(xs)):
        for k in range(i):
            if ys[i] != ys[k]:
                pairs += 1
                d = (xs[i] - xs[k]) * (ys[i] - ys[k])
                good += 1 if d > 0 else 0.5 if d == 0 else 0
    return good / pairs


def item_level(items, kit):
    found = [items.level(items.items[w["id"]]) for w in kit if w.get("id") in items.items]
    return sum(found) / max(1, len(found))


def with_enchants(p, items, ids):
    """A published list names items only: it gets the profile's best enchants, like the reference kits have."""
    kit, unknown = [], []
    for slot, item in zip(model.SLOTS, ids):
        entry = {}
        if item and item in items.items:
            entry = {"id": item}
            if enchants := gen.options(p, items, slot, item):
                entry["enchant"] = enchants[0]
        elif item:
            unknown.append(item)
        kit.append(entry)
    return kit, unknown


def holdouts(profiles, items, path):
    rows, order = [], []
    for name, lists in json.loads(Path(path).read_text()).items():
        p, scores = profiles[name], {}
        for title, ids in lists.items():
            kit, unknown = with_enchants(p, items, ids)
            error = "unknown" if unknown else items.invalid(p["cls"], kit)
            if error:
                rows.append({"profile": name, "list": title, "excluded": error, "independent": False, "pass": None})
                continue
            worn = {w["id"] for w in kit if w.get("id")}
            share = max(len(worn & {w.get("id") for w in k}) / len(worn) for t in p["kits"].values() for k in t)
            x = gen.total(p, items, kit)
            s = model.score(p, x)
            bare = model.score(p, gen.total(p, items, [{"id": w["id"]} if w.get("id") else {} for w in kit]))
            author, tier = title.rsplit(" ", 1)
            scores[(author, tier)] = s
            rows.append({"profile": name, "list": title, "score": round(s, 1), "withoutEnchants": round(bare, 1),
                         "gear": round(model.place(p["anchors"], model.index(p, x)), 1),
                         "limit": round(model.limit(p, x), 1), "overlap": round(share, 2), "unknownItems": len(unknown),
                         "independent": share <= 0.5 and tier == "pre",
                         "pass": 50 <= s <= 87.5 if share <= 0.5 and tier == "pre" else None})
        for (author, tier), s in scores.items():
            if tier == "raid" and (author, "pre") in scores:
                order.append({"profile": name, "author": author, "pass": s > scores[(author, "pre")]})
    return rows, order


def mixed_kits(p, items, pool, count, seed):
    """Kits between the tiers: each slot from a random tier's kit. None of them was used for the anchors."""
    rng = random.Random(f"{seed}:{p['id']}")
    out = []
    for attempt in range(count * 100):
        n = len(out)
        if n == count:
            break
        parts = [gen.sample(p, items, pool, "fresh", rng, 2), gen.sample(p, items, pool, "dungeon", rng, 4),
                 rng.choice(p["kits"]["pre"]), rng.choice(p["kits"]["raid"])]
        weights = [[3, 1, 0, 0], [1, 3, 1, 0], [0, 2, 3, 1], [0, 0, 2, 3]][n % 4]
        kit = [rng.choices(parts, weights)[0][i] for i in range(17)]
        hands = rng.choices(parts, weights)[0]
        kit[14:16] = hands[14:16]
        if not items.invalid(p["cls"], kit):
            out.append(kit)
    if len(out) != count:
        raise ValueError(f"{p['id']}: insufficient legal kits")
    return out


def simulated(sim, profiles, items, pool, count):
    rows = []
    for name, p in profiles.items():
        if "sim" not in p:
            continue
        st = sim.settings(p["sim"])
        kits = mixed_kits(p, items, pool, count, "validate")
        xs = [gen.total(p, items, k) for k in kits]
        runs = [sim.run(st, k, None, 2000) for k in kits]
        levels = [item_level(items, k) for k in kits]
        key = "tps" if p.get("tank") else "dps"
        index = [model.index(p, x, p["threat"]) if p.get("tank") else model.index(p, x) for x in xs]
        displayed = [math.floor(model.score(p, x) + 0.05) for x in xs]
        target = [r[key] for r in runs]
        final = concordance(displayed, target)
        component = concordance(index, target)
        baseline = concordance(levels, target)
        row = {"profile": name, "against": key, "kits": len(kits), "iterations": 2000,
               "model": round(final, 4), "component": round(component, 4), "itemLevel": round(baseline, 4),
               "pass": final > baseline and component > baseline}
        if p.get("tank"):
            swings = [model.survival(p["tank"], x) for x in xs]
            spikes = [-r["tmi"] for r in runs]
            damage = [-r["dtps"] for r in runs]
            survival, level = concordance(swings, spikes), concordance(levels, spikes)
            row["survival"] = round(survival, 4)
            row["survivalItemLevel"] = round(level, 4)
            row["finalSurvival"] = round(concordance(displayed, spikes), 4)
            row["mitigation"] = round(concordance([s / model.health(p["cls"], x) for s, x in zip(swings, xs)], damage), 4)
            row["mitigationItemLevel"] = round(concordance(levels, damage), 4)
            row["pass"] = row["pass"] and survival > level
        rows.append(row)
        print(json.dumps(row), flush=True)
    return rows


def sensitivity(profiles, items, pool):
    """Labels that move when one weight is 25% off with the shipped anchors fixed."""
    rows = []
    for name, p in profiles.items():
        rng = random.Random(f"sensitivity:{name}")
        tiers = {t: [gen.total(p, items, gen.sample(p, items, pool, t, rng, gen.CHOICES[t])) for _ in range(60)]
                 for t in ("fresh", "dungeon")}
        ref = {t: [gen.total(p, items, k) for k in p["kits"][t]] for t in ("pre", "raid")}
        test = [x for t in tiers.values() for x in t[:25]] + ref["pre"] + ref["raid"]
        middle = len(test)  # from here on kits between the tiers, the ones that sit near a cut
        test += [gen.total(p, items, k) for k in mixed_kits(p, items, pool, 24, "sensitivity")]

        def labels(w):
            q = {**p, "weights": w}
            return [model.label(model.score(q, x)) for x in test]
        base, worst, between, moved, runs = labels(p["weights"]), 0, 0, 0, 0
        worst_key = None
        for key, v in p["weights"].items():
            for factor in (0.75, 1.25):
                flips = [a != b for a, b in zip(base, labels({**p["weights"], key: v * factor}))]
                share = sum(flips) / len(test)
                between = max(between, sum(flips[middle:]) / len(flips[middle:]))
                runs, moved = runs + 1, moved + share
                if share > worst:
                    worst, worst_key = share, f"{key} x{factor}"
        # information only, no threshold: other assumptions about how many drops a player has seen
        choices = []
        for shift in (-1, 1):
            q = {**p, "anchors": [round(gen.median_of(p, items, pool, t, gen.CHOICES[t] + shift)[0], 1)
                                  for t in ("fresh", "dungeon")] + p["anchors"][2:]}
            choices.append(sum(a != model.label(model.score(q, x)) for a, x in zip(base, test)) / len(test))
        rows.append({"profile": name, "kits": len(test), "mean": round(moved / runs, 3), "worst": round(worst, 3),
                     "worstBetweenTiers": round(between, 3),
                     "weight": worst_key, "fewerDrops": round(choices[0], 3), "moreDrops": round(choices[1], 3),
                     "pass": worst <= 0.10})
    return rows


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    count = int(sys.argv[sys.argv.index("--kits") + 1]) if "--kits" in sys.argv else 24
    args = [a for a in args if not a.isdigit()]
    sim, items = Simulator(*args[:2]), model.Items(Path(args[0]) / "assets/database/db.json")
    pool, (profiles, measured) = gen.Pool(items), gen.load(sim)
    report = json.loads((HERE / "calibration.json").read_text())
    for name, p in profiles.items():
        gen.prepare(p, items, measured)
        result = gen.calibrate(p, items, pool, report["optimiserBias"])
        if result != report["profiles"][name] or report["revision"] != gen.REVISION or report["commit"] != gen.COMMIT:
            raise ValueError(f"{name}: regenerate calibration first")
    out = {"revision": gen.REVISION, "date": gen.DATE, "commit": gen.COMMIT}
    if len(args) > 2:
        out["holdouts"], out["order"] = holdouts(profiles, items, args[2])
        for row in out["holdouts"] + out["order"]:
            print(json.dumps(row))
    out["sensitivity"] = sensitivity(profiles, items, pool)
    for row in out["sensitivity"]:
        print(json.dumps(row))
    if count:
        out["simulated"] = simulated(sim, profiles, items, pool, count)
    out["failed"] = sorted({row["profile"] for section in ("simulated", "sensitivity", "order", "holdouts")
                            for row in out.get(section, []) if row["pass"] is False})
    (HERE / "validation.json").write_text(json.dumps(out, indent=1) + "\n")


if __name__ == "__main__":
    main()
