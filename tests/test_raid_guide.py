"""Offline compiler, drawing and distribution checks for the Raid Guide."""
from copy import deepcopy
from itertools import combinations
import json
import math
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools" / "raid-guide"
sys.path.insert(0, str(TOOLS))
import build

SIZES = [(1130, 560), (1600, 900), (1130, 900), (1920, 560), (4000, 2400)]
SHAPES = {"disc", "ring", "dashed-ring", "circle", "cone60", "cone90", "cone120", "cone180", "lane", "arrow"}
RAIDS = {"barrow-deeps": (3052, 9), "hyjal-summit": (2981, 13), "onyxias-lair": (249, 1)}


def page_names(raid, encounters):
    yield raid["id"]
    for section in raid["sections"]:
        for slug in section["bosses"]:
            for index in range(len(encounters[slug]["phases"])):
                yield f"{slug}-{index + 1}"


class Inputs(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.raids, cls.encounters = build.read_pages()
        build.validate(cls.raids, cls.encounters)
        cls.onyxia = cls.encounters["onyxia"]

    def test_roster(self):
        self.assertTrue(RAIDS.keys() <= self.raids.keys())
        self.assertEqual(sum(e["raid"] in RAIDS for e in self.encounters.values()), 23)
        for slug, (instance, count) in RAIDS.items():
            raid = self.raids[slug]
            self.assertEqual(raid["instanceID"], instance)
            self.assertEqual(len(raid["heads"]), count)
        for page in (self.raids | self.encounters).values():
            self.assertGreaterEqual(page["verified"], "2026-12-23")
            self.assertGreaterEqual(page["build"], 71619)

    def test_membership(self):
        with self.assertRaisesRegex(ValueError, "duplicate slug"):
            build.validate({**self.raids, "onyxia": self.onyxia}, self.encounters)
        with self.assertRaises(ValueError):
            build.validate(self.raids, {k: v for k, v in self.encounters.items() if k != "onyxia"})
        # Use an extra slug to reach the duplicate-ID check after the required
        # 23 encounters have already passed the fixed release roster check.
        duplicate = dict(self.onyxia, id="copy", art="copy")
        with self.assertRaisesRegex(ValueError, "duplicate encounter ID"):
            build.validate(self.raids, {**self.encounters, "copy": duplicate})
        with self.assertRaisesRegex(ValueError, "membership"):
            build.validate(self.raids, {**self.encounters, "copy": dict(duplicate, encounterID=99999)})
        for changes in ({"raid": "barrow-deeps"}, {"raid": "missing"}, {"encounterID": 3491}):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                build.validate(self.raids, {**self.encounters, "onyxia": dict(self.onyxia, **changes)})

    def reject(self, data, **changes):
        for key, value in changes.items():
            with self.subTest(field=key, bad=str(value)[:80]), self.assertRaises(ValueError):
                copy = deepcopy(data)
                node = copy
                parts = key.split(".")
                for part in parts[:-1]:
                    node = node[int(part)] if isinstance(node, list) else node[part]
                node[int(parts[-1]) if isinstance(node, list) else parts[-1]] = value
                build.validate_page(copy)

    def test_unverified_prototypes(self):
        for slug in ("onyxia", "barrow-deeps"):
            with self.subTest(slug=slug), self.assertRaises(ValueError):
                build.validate_page(json.loads((TOOLS / "fixtures" / f"{slug}.json").read_text()))

    def test_sources(self):
        source = next(iter(self.onyxia["sources"]))
        for key, bad in [("url", "bad"), ("updated", "2026-12-45"), ("read", "9999-12-31"),
                         ("kind", ""), ("independentGroup", " ")]:
            data = deepcopy(self.onyxia)
            data["sources"][source][key] = bad
            with self.subTest(field=key), self.assertRaises(ValueError):
                build.validate_page(data)
        data = deepcopy(self.onyxia)
        del data["sources"][source]["independentGroup"]
        with self.assertRaises(ValueError):
            build.validate_page(data)
        self.reject(self.onyxia, evidence={}, **{"phases.0.lines.0.src": ["missing"]})
        data = deepcopy(self.onyxia)
        data["open"] = []
        data["evidence"]["art"] = []
        with self.assertRaisesRegex(ValueError, "gap"):
            build.validate_page(data)
        data = deepcopy(self.raids["barrow-deeps"])
        data["open"] = []
        data["heads"]["chillhowl"] = None
        with self.assertRaisesRegex(ValueError, "gap"):
            build.validate_page(data)

    def test_independent_sources(self):
        data = deepcopy(self.onyxia)
        source = next(iter(data["sources"]))
        original = data["sources"][source]
        other = dict(original, url="https://example.org/reprint")
        data["sources"]["reprint"] = other
        data["phases"][0]["lines"][0] = {"role": "all", "do": "Move.", "src": [source, "reprint"]}
        data["evidence"]["phases.0.spots.0"] = [source, "reprint"]
        data["evidence"]["phases.0.kills"] = [source, "reprint"]
        for independent in (False, True):
            if independent:
                other["independentGroup"] = "independent"
            result = build.runtime(data)
            phase = result["phases"][0]
            line = phase["lines"][0]
            self.assertEqual(line.get("single", False), not independent)
            self.assertEqual(phase.get("killsSingle", False), not independent)
            self.assertEqual(phase.get("positionsSingle", False), not independent)
            self.assertEqual(line["text"], "Move.")
            self.assertFalse({"src", "do"} & line.keys())
            self.assertFalse({"sources", "evidence", "abilities", "open"} & result.keys())

    def test_raid_claims(self):
        raid = deepcopy(self.raids["hyjal-summit"])
        group = [next(iter(raid["sources"]))]
        raid["evidence"].update({"doors.0": group, "heads.bandalar": group,
                                 "sections.0.order": group, "bring.0": group})
        result = build.runtime(raid)
        self.assertTrue(result["doors"][0]["single"])
        self.assertTrue(result["headsFlags"]["bandalar"])
        self.assertTrue(result["sections"][0]["orderSingle"])
        self.assertTrue(result["bringFlags"]["0"])

    def test_phases_and_roles(self):
        phase = self.onyxia["phases"][0]
        self.reject(self.onyxia, phases=[], summary="x" * 91, **{
            "phases.0.kills": "x" * 71, "phases.0.lines.0.role": "dps", "phases.0.spots.0.role": "all",
            "phases.0.boss.npc": 123456789, "phases.0.spots": [], "phases.0.lines": phase["lines"] * 3,
            "phases.0.lines.0.do": "x" * 65, "phases.0.lines.0.when": "x" * 64,
            "phases.0.lines.0.n": [999], "phases.0.zones": [], "phases.0.zones.0.n": 0,
            "phases.0.moves": [{"role": "tank", "from": [0.2, 0.3], "to": [0.6, 0.8], "n": 999}],
        })
        self.reject(self.onyxia, phases=[phase] * 6)
        for text in ("→", "①", "≥", "≤", "✓", "●"):
            self.reject(self.onyxia, summary=text)
        for bold in (False, True):
            self.assertTrue(set("– · × % … ‹ ›") <= build.advances(bold).keys())

    def test_geometry_inputs(self):
        for value in (float("inf"), float("nan"), -1, 1.01, False, "0.5"):
            self.reject(self.onyxia, **{"phases.0.spots.0.at": [value, 0.5], "phases.0.zones.0.r": value})
        boss = self.onyxia["phases"][0]["boss"]
        zone = dict(self.onyxia["phases"][0]["zones"][0], facing=0)
        self.reject(self.onyxia, **{
            "phases.0.spots.0.at": boss["at"], "phases.0.boss.facing": 360,
            "phases.0.zones.0.labelAt": boss["at"], "phases.0.zones.0.r": 0,
            "phases.0.zones.0": dict(zone, shape="cone", arc=61),
        })
        zone.pop("arc", None)
        self.reject(self.onyxia, **{"phases.0.zones.0": dict(zone, shape="lane", w=0)})
        self.reject(self.raids["barrow-deeps"], **{"entrances.0.at": [101, 2], "badges.missing": "1"})

    def test_svg_subset(self):
        square = ('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">'
                  '<rect x="0" y="0" width="1024" height="1024" fill="#17181C"/>{}</svg>')
        for fragment in ('<script/>', '<image href="https://example.org"/>', '<text>Label</text>',
                         '<linearGradient/>', '<filter/>', '<g transform="rotate(5)"/>',
                         '<path d="M1 1 C2 2 3 3 4 4" fill="#FFFFFF"/>',
                         '<circle cx="10.1" cy="8" r="3" fill="#FFFFFF"/>',
                         '<rect x="0" y="0" width="-2" height="7" fill="#FFFFFF"/>'):
            with self.subTest(element=fragment), self.assertRaises(ValueError):
                build.rasterize(square.format(fragment))
        image = build.rasterize(square.format('<path d="M0 0 H10 V1 L0 1 Z" fill="#123456"/>'))
        self.assertEqual(image[18:23], b"\x89\x56\x34\x12\xff")  # top-left, 10 BGRA pixels
        self.assertEqual(image[-4:], b"\x1c\x18\x17\xff")


class Distribution(unittest.TestCase):
    def test_map_distribution(self):
        files = build.outputs(include_maps=True)
        paths = {f"Mytikas/Media/raidmaps/{slug}.tga" for slug in build.read_pages()[0]}
        self.assertEqual(paths, {p for p in files if p.startswith(build.MAPS + "/")})
        self.assertEqual(paths, {p.relative_to(ROOT).as_posix() for p in (ROOT / build.MAPS).iterdir()})
        inventory = (ROOT / "scripts" / "required-assets.txt").read_text().splitlines()
        self.assertCountEqual(paths, [p for p in inventory if p.startswith(build.MAPS + "/")])
        for path in paths:
            self.assertTrue(files[path] == (ROOT / path).read_bytes(), f"stale {path}")
        self.assertLessEqual(sum(len(blob) for path, blob in files.items() if path != build.DATA), 4_000_000)

        # A scoped build with room only for the primary assets must fail
        # when the additional overview would put it over the same budget.
        original = build.outputs("barrow-deeps")
        limit = sum(len(blob) for path, blob in original.items() if path != build.DATA)
        with patch.object(build, "MEDIA_BUDGET", limit), self.assertRaisesRegex(ValueError, "guide media"):
            build.outputs("barrow-deeps", include_maps=True)

    def test_map_pixels(self):
        for raid in RAIDS:
            # Independently unpack the primary SVG rendering, top row first.
            source = build.rasterize((TOOLS / "art" / f"{raid}.svg").read_text(encoding="utf-8"))
            pixels = bytearray()
            pos = 18
            while pos < len(source):
                tag = source[pos]
                count = (tag & 127) + 1
                size = 4 if tag & 128 else 4 * count
                pos += 1
                pixels.extend(source[pos:pos + size] * (count if tag & 128 else 1))
                pos += size
            self.assertEqual(len(pixels), 1024 * 1024 * 4)
            raw = (ROOT / build.MAPS / f"{raid}.tga").read_bytes()
            self.assertEqual(raw[:18], struct.pack("<BBB9xHHBB", 0, 0, 2, 256, 256, 32, 8))
            self.assertEqual(len(raw), 18 + 256 * 256 * 4)
            for y in range(256):
                # Check all channels in every 4x4 box, including the rows
                # below the UV crop. Type 2 files start at the bottom left.
                rows = [pixels[i * 4096:(i+1) * 4096] for i in range(y*4, y*4+4)]
                averaged = bytearray()
                for x in range(0, 4096, 16):
                    box = b"".join(row[x:x+16] for row in rows)
                    averaged.extend((sum(box[i::4]) + 8) // 16 for i in range(4))
                start = 18 + (255 - y) * 1024
                self.assertEqual(raw[start:start+1024], averaged, f"{raid} row {y}")

    def test_generated_bytes(self):
        generated = build.outputs()
        for path, data in generated.items():
            self.assertTrue((ROOT / path).read_bytes() == data, f"stale {path}")
        generated.pop(build.DATA)
        directory = ROOT / build.MEDIA
        paths = {p.relative_to(ROOT).as_posix() for p in directory.rglob("*") if p.is_file()}
        self.assertEqual(paths, generated.keys())
        assets = (ROOT / "scripts" / "required-assets.txt").read_text().splitlines()
        self.assertEqual(paths, {p for p in assets if p.startswith(build.MEDIA + "/")})
        self.assertLessEqual(sum(map(len, generated.values())), 4_000_000)
        raids, encounters = build.read_pages()
        ids = sorted({Path(p).stem for p in paths})
        self.assertEqual(set(ids), SHAPES | raids.keys() | encounters.keys())
        code = """
local ns = {}
for _, name in ipairs({"RaidGuideData", "RaidGuide"}) do
    assert(loadfile("Mytikas/Guild/Core/" .. name .. ".lua"))("Mytikas", ns)
end
for id in io.lines() do print(ns.RaidGuide.AssetPath(id)) end
"""
        lines = subprocess.check_output(["lua5.1", "-e", code], cwd=ROOT, text=True,
                                        input="\n".join(ids) + "\n").splitlines()
        expected = [f"Interface/AddOns/{build.MEDIA}/{slug}" for slug in ids]
        self.assertEqual([path.replace("\\", "/").removesuffix(".tga") for path in lines], expected)

    def test_tga_packets(self):
        # Decode packets independently of the compiler, including the final
        # scanline and any trailing bytes. Shape masks have transparent corners.
        for path in (ROOT / build.MEDIA).glob("*.tga"):
            raw = path.read_bytes()
            shape = path.stem in SHAPES
            side = 1024
            self.assertEqual(raw[:18], struct.pack("<BBB9xHHBB", 0, 0, 10, side, side, 32, 40))
            pos, pixels = 18, 0
            for _ in range(side):
                row = 0
                while row < side:
                    tag = raw[pos]
                    count = (tag & 127) + 1
                    size = 4 if tag & 128 else 4 * count
                    pos += 1
                    self.assertLessEqual(pos + size, len(raw), path)
                    if not shape:
                        self.assertEqual(raw[pos + 3:pos + size:4], b"\xff" * (size // 4))
                    pos += size
                    row += count
                self.assertEqual(row, side, path)
                pixels += row
            self.assertEqual(pixels, side * side)
            self.assertEqual(pos, len(raw), path)
            if shape:
                self.assertEqual((raw[22], raw[-1]), (0, 0))
        data = (ROOT / build.MEDIA / "onyxia.tga").read_bytes()
        for malformed in (data[:-1], data + b"x", data[:17] + b"\x08" + data[18:],
                          data[:18] + b"\x80" + data[19:]):
            with self.assertRaises(ValueError):
                build.validate_tga(malformed)

    def test_input_freshness(self):
        # A change in the research record must invalidate the build even if
        # the stripped runtime fields stay the same. Keep originals untouched.
        original = (ROOT / build.DATA).read_bytes()
        with tempfile.TemporaryDirectory() as tmp, patch.object(build, "HERE", Path(tmp)):
            for folder in ("raids", "encounters", "art"):
                shutil.copytree(TOOLS / folder, Path(tmp) / folder)
            raids, encounters = build.read_pages()
            self.assertTrue(build.generated(raids, encounters) == original)
            for relative in ("encounters/onyxia.json", "art/onyxia.svg"):
                source = Path(tmp) / relative
                before = source.read_bytes()
                source.write_bytes(before + b"\n")
                self.assertFalse(build.generated(*build.read_pages()) == original, relative)
                source.write_bytes(before)
            (Path(tmp) / "raids" / "broken.json").write_text("{")
            self.assertIn("onyxia", build.outputs("onyxia")[build.DATA].decode())
            with self.assertRaises(ValueError):
                build.read_pages()

    def test_contact_sheets(self):
        raids, encounters = build.read_pages()
        folder = ROOT / "docs" / "engineering" / "raid-guide"
        self.assertEqual({p.name for p in folder.glob("*.webp")}, {f"{r}.webp" for r in raids})
        for rid, raid in raids.items():
            blob = (folder / f"{rid}.webp").read_bytes()
            self.assertLessEqual(len(blob), 1_500_000)
            self.assertTrue(b"VP8 " in blob or b"VP8L" in blob)
            self.assertEqual(build.sheet_pages(blob), list(page_names(raid, encounters)))


def center(cmd):
    return cmd["x"] + cmd["w"] / 2, cmd["y"] + cmd["h"] / 2


def overlaps(a, b):
    return (abs(center(a)[0] - center(b)[0]) < (a["w"] + b["w"]) / 2 - 0.01 and
            abs(center(a)[1] - center(b)[1]) < (a["h"] + b["h"]) / 2 - 0.01)


class Geometry(unittest.TestCase):
    """Check actual core commands, independent of SVG and source-coordinate validation."""

    def check_layout(self, commands, w, h):
        labels, targets, markers = [], [], []
        layer = 0
        for c in commands:
            self.assertGreaterEqual(c["layer"], layer)
            layer = c["layer"]
            self.assertTrue(all(math.isfinite(c[k]) for k in ("x", "y", "w", "h", "alpha")), c)
            self.assertTrue(c["w"] > 0 and c["h"] > 0 and 0 <= c["alpha"] <= 1, c)
            interactive = c.get("action") or c.get("id") or c.get("tooltip")
            # Clipped zone textures include transparent rotation margins.
            if interactive or c["kind"] != "texture" or not c.get("canvas"):
                self.assertTrue(c["x"] >= -0.01 and c["y"] >= -0.01 and
                                c["x"] + c["w"] <= w + 0.01 and c["y"] + c["h"] <= h + 0.01, c)
            if interactive:
                targets.append(c)
            if c["kind"] == "head" or c.get("id", "").startswith(("spot:", "zone:")):
                markers.append(c)
            if c["kind"] == "text":
                width = build.width(c["text"], c["size"], c["bold"])
                self.assertLessEqual(width, c["w"] + 0.5, c)
                self.assertLessEqual(c["size"], c["h"], c)
                inset = {"LEFT": 0, "CENTER": 0.5, "RIGHT": 1}[c["align"]]
                labels.append(dict(c, x=c["x"] + inset * (c["w"] - width), w=width,
                                   y=center(c)[1] - c["size"] / 2, h=c["size"]))
        for a, b in combinations(targets, 2):
            self.assertFalse(overlaps(a, b), (a, b))
        for a, b in combinations(markers, 2):
            self.assertGreaterEqual(math.dist(center(a), center(b)), (a["w"] + b["w"]) / 2, (a, b))
        for a, b in combinations(labels, 2):
            self.assertFalse(overlaps(a, b), (a, b))

    def check_room(self, commands, phase, room, w, h):
        side = min(h - 72, w - 694)
        self.assertEqual((room["w"], room["h"], room["x"], room["y"]), (side, side, 0, (h + 72 - side) / 2))
        markers = {c["id"]: c for c in commands if "id" in c}
        for prefix, rows in (("spot", phase["spots"]), ("zone", phase["zones"]),
                             ("boss", [phase["boss"]] + phase.get("others", []))):
            for i, row in enumerate(rows, 1):
                cmd = markers[f"{prefix}:{i}"]
                x, y = row.get("labelAt", row["at"])
                diameter = {"spot": 24 if row.get("tag") in ("MT", "OT") else 22, "zone": 18, "boss": 30}[prefix]
                self.assertEqual((cmd["w"], cmd["h"]), (diameter, diameter))
                self.assertAlmostEqual(center(cmd)[0], x * side)
                self.assertAlmostEqual(center(cmd)[1], room["y"] + y * side)
                self.assertTrue(0 <= cmd["x"] <= side - diameter and
                                room["y"] <= cmd["y"] <= room["y"] + side - diameter, cmd)
        for i, line in enumerate(phase["lines"], 1):
            self.assertEqual(markers[f"line:{i}"]["role"], line["role"])

    def check_map(self, commands, raid, art, w, h):
        unknown = sum(at is None for at in raid["heads"].values())
        block = math.ceil(unknown / 4) * 38 + 22 if unknown else 0
        width = min((h - 30 - block) * 640 / 456, w - 468)
        self.assertAlmostEqual(art["w"], width)
        self.assertAlmostEqual(art["h"], width * 456 / 640)
        self.assertAlmostEqual(art["y"], (h + 30 - block - art["h"]) / 2)
        self.assertEqual(art["uv"], [0, 1, 0, 730 / 1024])
        heads = {c["id"]: c for c in commands if c["kind"] == "head"}
        for slug, at in raid["heads"].items():
            if at is None:
                self.assertIn("unplaced:" + slug, heads)
            else:
                cmd = heads["map:" + slug]
                self.assertAlmostEqual(center(cmd)[0], art["x"] + at[0] * art["w"])
                self.assertAlmostEqual(center(cmd)[1], art["y"] + at[1] * art["h"])

    def test_draw_list(self):
        raids, encounters = build.read_pages()
        for width, height in SIZES:
            w, h = width - 22, height - 74
            pages = json.loads(subprocess.check_output(
                ["lua5.1", "tools/raid-guide/preview.lua", str(w), str(h), "enUS", "", "", "metrics"],
                input=json.dumps([build.advances(False), build.advances(True)], ensure_ascii=False),
                cwd=ROOT, text=True))
            seen = set()
            for page in pages:
                state, commands = page["state"], page["commands"]
                slug = state.get("boss") or state["raid"]
                key = f"{slug}-{state['phase']}" if state.get("boss") else slug
                with self.subTest(width=width, height=height, page=key):
                    self.assertNotIn(key, seen)
                    seen.add(key)
                    self.check_layout(commands, w, h)
                    art, = (c for c in commands if c.get("asset") == slug)
                    if state.get("boss"):
                        phase = encounters[slug]["phases"][state["phase"] - 1]
                        self.check_room(commands, phase, art, w, h)
                    else:
                        self.check_map(commands, raids[slug], art, w, h)
            self.assertEqual(seen, {name for raid in raids.values() for name in page_names(raid, encounters)})


if __name__ == "__main__":
    unittest.main()
