"""Offline compiler for the Raid Guide. The verification path is standard library only."""
import argparse
import datetime
import hashlib
import json
import math
import re
import struct
import sys
import xml.etree.ElementTree as ET
from functools import cache
from pathlib import Path
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
DATA = "Mytikas/Guild/Core/RaidGuideData.lua"
MEDIA = "Mytikas/Media/raids"
MAPS = "Mytikas/Media/raidmaps"
MEDIA_BUDGET = 4_000_000
ROLES = ("all", "tank", "melee", "ranged", "healer")
SLUG = r"[a-z][a-z0-9]*(?:-[a-z0-9]+)*"
# Minimum release roster. Additional raids are discovered from their page files.
ROSTER = {
    "barrow-deeps": (3052, 10, {
        "chillhowl": 3491, "elder-tangleclaw": 3486, "khalith": 3489, "amethrax": 3484,
        "well-of-sorrow": 3483, "ravus-and-darlissa": 3485, "dellynar-songwood": 3487,
        "sonya-darkhallow": 3490, "umbrinoth": 3488,
    }),
    "hyjal-summit": (2981, 20, {
        "bandalar": 3337, "ancient-of-decay": 3344, "time-lost-battalion": 3339,
        "sylvestris-and-stormwraith": 3340, "old-gloomlurker": 3338,
        "gharalis-the-abyssal": 3345, "kathris-the-haunted": 3346, "anara-chillwind": 3341,
        "elder-minderel": 3342, "tracker-stillwind": 3343, "council-of-thorns": 3347,
        "nythus-the-dreambound": 3348, "the-wild-king": 3349,
    }),
    "onyxias-lair": (249, 40, {"onyxia": 1084}),
}


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def unique_pairs(items):
    result = {}
    for key, value in items:
        require(key not in result, f"duplicate key {key}")
        result[key] = value
    return result


def read_pages(page=None):
    raids, encounters = {}, {}
    if page:
        require(re.fullmatch(SLUG, page), "invalid page slug")
    for folder, target in (("raids", raids), ("encounters", encounters)):
        for path in sorted((HERE / folder).glob(f"{page or '*'}.json")):
            data = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique_pairs)
            require(isinstance(data, dict) and data.get("id") == path.stem, f"{path}: wrong slug")
            target[path.stem] = data
    require(raids or encounters, f"no matching page {page}")
    return raids, encounters


def runtime(data):
    """Strip research at the boundary. Never count multiple URLs in one group twice."""
    def single(keys):
        return len({data["sources"][key]["independentGroup"] for key in keys}) == 1

    def clean(item):
        if isinstance(item, list):
            return [clean(value) for value in item]
        if not isinstance(item, dict):
            return False if item is None else item
        result = {("text" if key == "do" else key): clean(value)
                  for key, value in item.items()
                  if key not in {"sources", "src", "evidence", "abilities", "open"}}
        if "src" in item and single(item["src"]):
            result["single"] = True
        return result

    result = clean(data)
    for path, keys in data["evidence"].items():
        if keys and not single(keys):
            continue
        parts = path.split(".")
        # Flag the schematic even when only one placement is uncertain.
        # Marking each disc would obscure short role tags at minimum size.
        if (keys and len(parts) >= 3 and parts[0] == "phases" and
                parts[2] in {"boss", "others", "spots", "moves", "zones"}):
            result["phases"][int(parts[1])]["positionsSingle"] = True
        if parts[0] == "abilities":
            continue  # review-only inventory, omitted from the shipped tree
        if parts[0] in ("heads", "bring") and len(parts) == 2:
            # Scalar entries and coordinate arrays cannot hold their own flags.
            if keys:
                result.setdefault(parts[0] + "Flags", {})[parts[1]] = True
            continue
        node = result
        for part in parts[:-1]:
            node = node[int(part)] if isinstance(node, list) else node.get(part)
            if not isinstance(node, (dict, list)):
                break
        if isinstance(node, dict):
            node[parts[-1] + ("Single" if keys else "Unknown")] = True
        elif isinstance(node, list) and isinstance(node[int(parts[-1])], dict):
            node[int(parts[-1])]["single" if keys else "unknown"] = True
    return result


def lua(value, indent=0):
    if isinstance(value, dict):
        items = []
        for key in sorted(value):
            name = key if re.fullmatch(r"[a-zA-Z]+", key) else f"[{lua(key)}]"
            items.append(f"{name} = {lua(value[key], indent+2)}")
    elif isinstance(value, list):
        items = [lua(v, indent+2) for v in value]
    else:
        return json.dumps(value, ensure_ascii=False, allow_nan=False)
    line = "{ " + ", ".join(items) + " }"
    if len(line) + indent <= 104 and "\n" not in line:
        return line
    pad = "\n" + " " * indent
    return "{" + "".join(pad + "  " + item + "," for item in items) + pad + "}"


def generated(raids, encounters, page=None):
    ordered = [runtime(value) for value in sorted(raids.values(), key=lambda r: (r["sort"], r["id"]))]
    lookup = {name: runtime(value) for name, value in encounters.items()}
    if page in encounters:
        e = encounters[page]
        rid = e["raid"]
        ordered = [dict(id=rid, short=rid.replace("-", " ").title(), size=ROSTER.get(rid, (0, 0))[1],
                        sections=[dict(bosses=[page])])]
    if page in raids:
        for i, slug in enumerate(raids[page]["heads"]):
            # Scoped authoring does not depend on sibling pages passing validation.
            try:
                other = read_pages(slug)[1][slug]
                name, initials = other["name"], other["initials"]
            except (OSError, KeyError, ValueError, TypeError):
                name, initials = slug.replace("-", " ").title(), str(i + 1)
            lookup[slug] = dict(id=slug, name=name, initials=initials, raid=page, npcs=[], phases=[])
    chunks = ["-- Generated by tools/raid-guide/build.py. Edit the JSON and SVG sources.",
              "local _, ns = ...", "ns.RaidGuideData = " + lua(dict(raids=ordered, encounters=lookup))]
    # Hash even whitespace and research-only changes, without shipping the research.
    for slug in sorted(raids | encounters):
        path = HERE / ("raids" if slug in raids else "encounters") / f"{slug}.json"
        svg = HERE / "art" / f"{slug}.svg"
        digest = hashlib.sha256(path.read_bytes() + b"\0" + svg.read_bytes()).hexdigest()
        chunks.append(f"-- {slug} {digest}")
    return ("\r\n".join("\n".join(chunks).splitlines()) + "\r\n").encode()


# Scanline rasterization. Coordinates sample pixel centres. Each row uses palette
# indices internally so solid spans and TGA runs can be processed in bulk.
class Canvas:
    def __init__(self, size):
        self.size = size
        self.rows = [bytearray(size) for _ in range(size)]
        self.palette = [bytes(4)]

    def color(self, rgb, alpha=255):
        bgra = bytes.fromhex(rgb)[::-1] + bytes([alpha])
        if bgra not in self.palette:
            require(len(self.palette) < 256, "too many flat colors")
            self.palette.append(bgra)
        return self.palette.index(bgra)

    def pixels(self, low, high):
        return range(max(0, math.ceil(low - 0.5)), min(self.size, math.ceil(high - 0.5)))

    def span(self, row, left, right, color):
        xs = self.pixels(left, right)
        if xs:
            row[xs.start:xs.stop] = bytes([color]) * len(xs)

    def polygon(self, points, color):
        edges = list(zip(points, points[1:] + points[:1]))
        ys = [y for _, y in points]
        for j in self.pixels(min(ys), max(ys)):
            y = j + 0.5
            hits = sorted(x1 + (y-y1) * (x2-x1) / (y2-y1)
                          for (x1, y1), (x2, y2) in edges if (y1 > y) != (y2 > y))
            for left, right in zip(hits[::2], hits[1::2]):
                self.span(self.rows[j], left, right, color)

    def ellipse(self, cx, cy, rx, ry, color, stroke=0):
        for j in self.pixels(cy - ry, cy + ry):
            y = abs(j + 0.5 - cy)
            outer = rx * math.sqrt(max(0, 1 - (y / ry)**2))
            inner = 0
            if 0 < stroke < min(rx, ry) and y < ry - stroke:
                inner = (rx - stroke) * math.sqrt(1 - (y / (ry - stroke))**2)
            self.span(self.rows[j], cx - outer, cx - inner, color)
            self.span(self.rows[j], cx + inner, cx + outer, color)

    def stroke(self, points, width, color):
        # Round joins and caps avoid cracks where segments meet.
        r = width / 2
        for x, y in points:
            self.ellipse(x, y, r, r, color)
        for (x, y), (a, b) in zip(points, points[1:]):
            length = math.hypot(a-x, b-y)
            if length:
                dx, dy = r * (b-y) / length, r * (x-a) / length
                self.polygon([(x+dx,y+dy), (a+dx,b+dy), (a-dx,b-dy), (x-dx,y-dy)], color)

    def tga(self):
        result = bytearray(struct.pack("<BBB9xHHBB", 0, 0, 10, self.size, self.size, 32, 40))
        for row in self.rows:
            for run in re.finditer(rb"(.)\1{0,127}", row, re.S):
                result.append(127 + len(run[0]))
                result.extend(self.palette[run[0][0]])
        return bytes(result)

    def map_tga(self):
        """Bottom-up, uncompressed BGRA for clients without RLE texture support."""
        side = self.size // 4
        result = bytearray(struct.pack("<BBB9xHHBB", 0, 0, 2, side, side, 32, 8))
        # Downsample the full square so the original map crop and markers
        # still align. The opaque floor plans need no alpha premultiplication.
        for y in range(self.size - 4, -1, -4):
            rows = self.rows[y:y+4]
            for x in range(0, self.size, 4):
                pixels = [self.palette[i] for row in rows for i in row[x:x+4]]
                result.extend((sum(channel) + 8) // 16 for channel in zip(*pixels))
        return bytes(result)


def validate_tga(data):
    require(len(data) >= 18, "truncated TGA")
    width, height = struct.unpack_from("<HH", data, 12)
    require(width == height == 1024 and
            data[:18] == struct.pack("<BBB9xHHBB", 0, 0, 10, width, height, 32, 40),
            "invalid TGA header")
    offset = 18
    for _ in range(height):
        pixels = 0
        while pixels < width:
            require(offset < len(data), "truncated TGA packet")
            header = data[offset]
            count = (header & 127) + 1
            pixels += count
            offset += 1 + (4 if header & 128 else 4 * count)
        require(pixels == width, "TGA packet crosses scanline")
    require(offset == len(data), "incorrect TGA size")


def svg_canvas(svg_string):
    require("<!" not in svg_string.replace("<!--", "") and "<?" not in svg_string,
            "SVG declarations are unsupported")
    try:
        root = ET.fromstring(svg_string)
    except ET.ParseError as exc:
        raise ValueError(f"invalid SVG: {exc}") from exc
    canvas = Canvas(1024)
    prefix = "{http://www.w3.org/2000/svg}"
    require(root.tag == prefix+"svg" and root.attrib == {"viewBox": "0 0 1024 1024"}, "SVG viewBox")

    def draw(node, inherited):
        tag = node.tag.removeprefix(prefix)
        require(node.tag == prefix+tag and not (node.text or "").strip() and
                not (node.tail or "").strip(), "unexpected SVG content")
        attrs = dict(node.attrib)
        styles = dict(inherited)
        for key in ("fill", "stroke", "stroke-width"):
            if key in attrs:
                styles[key] = attrs.pop(key)
        for key in ("fill", "stroke"):
            require(re.fullmatch(r"none|#[a-fA-F0-9]{6}", styles.get(key, "none")), f"SVG {key}")
        sw = styles.get("stroke-width", "1")
        require(re.fullmatch("[0-9]+", sw) and 0 < int(sw) <= 1024, "SVG stroke width")
        width = int(sw)
        if node is root or tag == "g":
            require(node is root or not attrs, "unsupported SVG group attribute")
            for child in node:
                draw(child, styles)
            return
        require(not len(node), "unexpected SVG children")
        fill = styles.get("fill", "none")
        stroke = styles.get("stroke", "none")
        require(fill != "none" or stroke != "none", "invisible SVG primitive")

        def number(s):
            require(re.fullmatch(r"-?\d+", s) and abs(int(s)) <= 4096, f"SVG integer {s}")
            return int(s)

        def get(keys):
            return [number(attrs.pop(k, "")) for k in keys.split()]

        paths = []
        if tag in ("ellipse", "circle"):
            x, y = get("cx cy")
            rx, ry = get("rx ry") if tag == "ellipse" else get("r") * 2
            require(min(rx, ry) > 0, "SVG radius")
            if fill != "none":
                canvas.ellipse(x, y, rx, ry, canvas.color(fill[1:]))
            if stroke != "none":
                canvas.ellipse(x, y, rx+width/2, ry+width/2, canvas.color(stroke[1:]), width)
        elif tag == "rect":
            x, y, w, h = get("x y width height")
            require(min(w, h) > 0, "SVG dimensions")
            paths = [[(x,y), (x+w,y), (x+w,y+h), (x,y+h), (x,y)]]
        elif tag == "line":
            require(stroke != "none", "line requires stroke")
            paths = [[tuple(get("x1 y1")), tuple(get("x2 y2"))]]
        elif tag in ("polyline", "polygon"):
            values = list(map(number, re.split("[,\\s]+", attrs.pop("points", "").strip())))
            require(len(values) >= (6 if tag == "polygon" else 4) and len(values)%2 == 0,
                    "invalid SVG points")
            points = list(zip(values[::2], values[1::2]))
            paths = [points + (points[:1] if tag == "polygon" else [])]
        elif tag == "path":
            d = attrs.pop("d", "")
            require(re.fullmatch(r"[MLHVZ\s,0-9-]+", d), "unsupported SVG path")
            tokens = re.findall(r"[MLHVZ]|-?\d+|-(?!\d)", d)[::-1]
            command = None
            while tokens:
                if tokens[-1].isalpha():
                    command = tokens.pop()
                require(command == "M" or (paths and command), "expected SVG moveto")
                if command == "Z":
                    paths[-1].append(paths[-1][0])
                    command = None
                    continue
                require(len(tokens) >= (2 if command in ("M", "L") else 1), "short SVG path")
                a = number(tokens.pop())
                if command in ("M", "L"):
                    b = number(tokens.pop())
                    if command == "M":
                        paths.append([])
                        command = "L"
                    point = (a, b)
                else:
                    x, y = paths[-1][-1]
                    point = (a, y) if command == "H" else (x, a)
                paths[-1].append(point)
            require(paths and all(len(p) >= 2 for p in paths), "empty SVG path")
        else:
            raise ValueError(f"unsupported SVG element {tag}")
        require(not attrs, f"unsupported SVG attributes {attrs}")
        for points in paths:
            if fill != "none":
                canvas.polygon(points, canvas.color(fill[1:]))
            if stroke != "none":
                canvas.stroke(points, width, canvas.color(stroke[1:]))

    draw(root, {})
    require(all(0 not in row for row in canvas.rows), "paint the full square background")
    return canvas


def rasterize(svg_string):
    return svg_canvas(svg_string).tga()


@cache
def shapes():
    """White masks. Rotating polygons use only the central half of the texture."""
    assets = {}
    for name in ("disc", "ring", "dashed-ring", "circle", "cone60", "cone90", "cone120", "cone180",
                 "lane", "arrow"):
        c = Canvas(1024)
        white, tint = c.color("ffffff"), c.color("ffffff", 78)
        if name == "arrow":
            c.polygon([(512,256), (768,464), (576,464), (576,768), (448,768), (448,464), (256,464)], white)
        elif name == "lane":
            c.polygon([(256,256), (768,256), (768,768), (256,768)], white)
            c.polygon([(276,264), (748,264), (748,760), (276,760)], tint)
        elif name.startswith("cone"):
            half = int(name[4:]) // 2
            arc = [(512 + 256 * math.sin(math.radians(i)), 512 - 256 * math.cos(math.radians(i)))
                   for i in range(-half, half+1)]
            points = [(512,512)] + arc + [(512,512)]
            c.polygon(points, tint)
            c.stroke(points, 12, white)
        else:
            c.ellipse(512, 512, 512, 512, white, 0 if name == "disc" else 52)
            if name == "circle":
                c.ellipse(512, 512, 460, 460, tint)
            if name == "dashed-ring":
                for y, row in enumerate(c.rows):
                    for x, value in enumerate(row):
                        if value and math.floor(math.atan2(y-511.5, x-511.5) * 12 / math.pi) % 2:
                            row[x] = 0
        assets[name] = c.tga()
    return assets


def outputs(page=None, *, include_maps=False):
    """Previews use the full-size art. The package also needs raw map textures."""
    raids, encounters = read_pages(page)
    validate(raids, encounters, page)
    assets = dict(shapes())
    result = {}
    ids = set(raids) | set(encounters)
    if not page:
        require({f.stem for f in (HERE/"art").glob("*.svg")} == ids, "unexpected or missing SVG")
    for slug in sorted(ids):
        require(slug not in assets, "reserved texture id")
        try:
            canvas = svg_canvas((HERE / "art" / f"{slug}.svg").read_text(encoding="utf-8"))
            assets[slug] = canvas.tga()
            if include_maps and slug in raids:
                result[f"{MAPS}/{slug}.tga"] = canvas.map_tga()
        except ValueError as exc:
            raise ValueError(f"{slug}: {exc}") from exc
    for key, blob in assets.items():
        validate_tga(blob)
        result[f"{MEDIA}/{key}.tga"] = blob
    require(sum(map(len, result.values())) <= MEDIA_BUDGET, "guide media exceeds 4 MB")
    result[DATA] = generated(raids, encounters, page)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--page")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--output", type=Path, default=ROOT)
    args = parser.parse_args()
    files = outputs(args.page, include_maps=True)
    count = len(files) - 1
    total = sum(len(files[f]) for f in files if f != DATA)
    if not args.page:
        # Keep the existing package inventory as the only manifest. Authors
        # can add a raid without touching the runtime or maintaining two lists.
        inventory = "scripts/required-assets.txt"
        prefixes = (MEDIA + "/", MAPS + "/")
        entries = [line for line in (ROOT/inventory).read_text().splitlines() if not line.startswith(prefixes)]
        entries.extend(sorted(f for f in files if f.startswith(prefixes)))
        files[inventory] = ("\n".join(entries) + "\n").encode()
    if args.check:
        if not args.page:
            for name, data in files.items():
                target = args.output / name
                require(target.is_file() and target.read_bytes() == data, f"stale {name}")
            for prefix in prefixes:
                require({p.name for p in (args.output/prefix).iterdir()} ==
                        {Path(f).name for f in files if f.startswith(prefix)}, "unexpected generated assets")
    else:
        require(not args.page or args.output.resolve() != ROOT, "scoped builds need a scratch --output")
        for name, data in files.items():
            target = args.output / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
    print(f"{args.page or 'Full guide'}: {count} textures, {total} bytes")


@cache
def advances(bold):
    """Read the shipped Selawik Unicode BMP cmap (format 4) and hmtx advances."""
    font = (ROOT / "Mytikas/Media/Fonts" / ("selawikb.ttf" if bold else "selawik.ttf")).read_bytes()

    def u16(offset):
        return struct.unpack_from(">H", font, offset)[0]

    def u32(offset):
        return struct.unpack_from(">I", font, offset)[0]

    offsets = {font[i:i+4]: u32(i+8) for i in range(12, 12 + u16(4)*16, 16)}
    cmap = offsets[b"cmap"]
    table = next(cmap + u32(i+4) for i in range(cmap+4, cmap+4+8*u16(cmap+2), 8)
                 if u16(i) in (0, 3) and u16(cmap + u32(i+4)) == 4)
    count = u16(table+6)//2
    units = u16(offsets[b"head"]+18)
    metrics = u16(offsets[b"hhea"]+34)
    chars = {}
    for i in range(count):
        end = table + 14 + i*2
        start = end + count*2 + 2
        delta = start + count*2
        ranges = delta + count*2
        for code in range(u16(start), u16(end)+1):
            glyph = code
            if u16(ranges):
                glyph = u16(ranges + u16(ranges) + 2*(code - u16(start)))
                if not glyph:
                    continue
            glyph = (glyph + u16(delta)) % 65536
            if glyph:
                chars[chr(code)] = u16(offsets[b"hmtx"] + 4*min(glyph, metrics-1))/units
    return chars


def width(text, size, bold=False):
    return sum(advances(bold).get(c, 1) for c in text)*size


def string(value, limit=None):
    require(isinstance(value, str) and value.strip() and value.isprintable(), f"expected text: {value!r}")
    require(limit is None or len(value) <= limit, f"exceeds {limit} characters: {value}")
    require(all(c in advances(False) and c in advances(True) for c in value) and "|" not in value,
            f"unsupported glyph or markup: {value}")


def positive(value):
    require(type(value) is int and value > 0, f"expected positive integer: {value!r}")


def number(value, maximum=1):
    require(type(value) in (int, float) and 0 <= value <= maximum, f"out of range: {value!r}")


def point(pair, maximum=1):
    require(isinstance(pair, list) and len(pair) == 2, f"invalid coordinate pair: {pair}")
    for value in pair:
        number(value, maximum)


def fields(item, required, optional=""):
    require(isinstance(item, dict), f"expected object: {item}")
    missing = set(required.split()) - item.keys()
    extra = item.keys() - set((required+" "+optional).split())
    require(not missing and not extra, f"missing fields {sorted(missing)}, unexpected {sorted(extra)}")


def array(value):
    require(isinstance(value, list), f"expected array: {value}")
    return value


def refs(page, keys, gap=False):
    require(array(keys) or gap and page["open"], "missing sources or unrecorded gap")
    for key in keys:
        require(key in page["sources"], f"unknown source: {key}")


def check_phase(page, index, phase, npcs):
    fields(phase, "name when kills boss spots zones lines", "others moves")
    string(phase["name"])
    if len(page["phases"]) == 1:
        require(phase["name"] == "Whole fight" and phase["when"] == "", "single phase must be Whole fight")
    else:
        string(phase["when"])
    string(phase["kills"], 70)
    for field in ("when", "kills", "positions"):
        require(f"phases.{index}.{field}" in page["evidence"], f"missing phase evidence {field}")

    markers = []

    def marker(at, name):
        point(at)
        require(all(0.04 <= v <= 0.96 for v in at), f"{name} outside room")
        for pos, other in markers:
            require(math.dist(at, pos) >= 0.085-1e-9, f"{name} at {at} too close to {other} at {pos}")
        markers.append((at, name))

    def facing(value):
        number(value, 360)
        require(value < 360, "invalid facing")

    active = set()
    for i, boss in enumerate([phase["boss"]] + array(phase.get("others", []))):
        fields(boss, "at facing" + (" npc label" if i else ""), "air npc label")
        if "label" in boss:
            string(boss["label"])
        if "air" in boss:
            require(type(boss["air"]) is bool, "air flag must be boolean")
        entry = boss.get("npc", page["npcs"][0]["id"])
        positive(entry)
        require(entry in npcs and entry not in active, f"unknown or duplicate active npc {entry}")
        active.add(entry)
        facing(boss["facing"])
        marker(boss["at"], f"boss {entry}")

    spots = set()
    for spot in array(phase["spots"]):
        fields(spot, "at tag role", "group")
        require(spot["role"] in ROLES[1:], "invalid marker role")
        string(spot["tag"], 3)
        if "group" in spot:
            if isinstance(spot["group"], str):
                string(spot["group"])
            else:
                positive(spot["group"])
        marker(spot["at"], spot["tag"])
        spots.add(spot["role"])

    areas = set()
    for zone in array(phase["zones"]):
        shape = zone["shape"]
        require(shape in ("circle", "ring", "cone", "lane"), "invalid zone shape")
        require(zone["kind"] in ("danger", "go", "adds"), "invalid zone kind")
        fields(zone, "n at r shape kind " + {"cone":"arc facing", "lane":"w facing"}.get(shape, ""), "labelAt")
        positive(zone["n"])
        point(zone["at"])
        for key in ("r", "w") if shape == "lane" else ("r",):
            number(zone[key])
            require(zone[key] > 0, f"invalid area {key}")
        if "facing" in zone:
            facing(zone["facing"])
        if shape == "cone":
            require(zone["arc"] in (60, 90, 120, 180), "invalid cone angle")
        marker(zone.get("labelAt", zone["at"]), f"area {zone['n']}")
        areas.add(zone["n"])

    for move in array(phase.get("moves", [])):
        fields(move, "role from to", "n")
        require(move["role"] in ROLES, "invalid movement role")
        point(move["from"])
        point(move["to"])
        require(move["from"] != move["to"], "zero-length movement")
        if "n" in move:
            positive(move["n"])
            require(move["n"] in areas, "unknown movement zone")

    counts = dict.fromkeys(ROLES, 0)
    unknown, explained = set(), set()
    require(len(array(phase["lines"])) <= 10, "too many lines")
    for line in phase["lines"]:
        role = line["role"]
        require(role in ROLES, "invalid line role")
        counts[role] += 1
        if line.get("unknown") is True:
            fields(line, "role unknown")
            require(page["open"], "unrecorded unknown role")
            unknown.add(role)
            continue
        fields(line, "role do src", "when n")
        refs(page, line["src"])
        text = line["do"]
        string(text)
        if "when" in line:
            string(line["when"])
            text = line["when"] + ": " + text
        string(text, 64)
        require(not re.search(r"[.!?]\s+\S|\b(?:i[lL]vl|item level|spell id)\b|\d+\s+damage\b",
                              text, re.I), f"one actionable sentence required: {text}")
        for n in array(line.get("n", [])):
            positive(n)
            explained.add(n)
    require(all(1 <= n <= 3 for n in counts.values()), "need 1-3 lines per role")
    require(all(counts[r] == 1 for r in unknown), "unknown role also has instructions")
    require(not any(m["role"] in unknown for m in phase.get("moves", [])), "movement for unknown role")
    require(spots == set(ROLES[1:]) - unknown, "role markers do not match supported roles")
    require(explained == areas, "instruction numbers do not match areas")


def check_encounter(page):
    string(page["summary"], 90)
    require(re.fullmatch("[A-Z]{1,3}", page["initials"]), "invalid initials")
    for alias in array(page["aliases"]):
        string(alias)
    require(re.fullmatch(SLUG, page["raid"]), "invalid raid slug")
    positive(page["encounterID"])
    require(isinstance(page["abilities"], dict) and (page["abilities"] or page["open"]), "missing abilities")
    for name, coverage in page["abilities"].items():
        require(name.strip() and isinstance(coverage, str) and coverage.strip(), "missing ability coverage")
    npcs = set()
    require(array(page["npcs"]), "missing NPCs")
    for npc in page["npcs"]:
        fields(npc, "id name", "displayID")
        string(npc["name"])
        positive(npc["id"])
        if "displayID" in npc:
            positive(npc["displayID"])
        require(npc["id"] not in npcs, "duplicate NPC")
        npcs.add(npc["id"])
    require(1 <= len(array(page["phases"])) <= 5, "invalid phase count")
    for i, phase in enumerate(page["phases"]):
        check_phase(page, i, phase, npcs)


def check_raid(page):
    string(page["short"])
    positive(page["instanceID"])
    positive(page["size"])
    positive(page["sort"])
    require(array(page["entrances"]), "missing entrance")
    for entry in page["entrances"]:
        fields(entry, "name zone at on leads way src", "mapID alliance horde")
        refs(page, entry["src"])
        for key in ("name", "zone", "leads", "way", "alliance", "horde"):
            if key in entry:
                string(entry[key])
                require(entry[key].count("›") < 3, "too many route steps")
        if entry["at"] is not None:
            point(entry["at"], 100)
            if "mapID" in entry:
                positive(entry["mapID"])
        else:
            require("mapID" not in entry, "indoor waypoint")
        if entry["on"] is not None:
            point(entry["on"])
        else:
            require(page["open"], "unrecorded entrance placement gap")
    ids = set()
    for door in array(page["doors"]):
        fields(door, "id name at")
        string(door["id"])
        require(door["id"] not in ids, "duplicate door")
        ids.add(door["id"])
        string(door["name"])
        point(door["at"])
    for item in array(page["bring"]):
        string(item)
    bosses = []
    require(array(page["sections"]), "missing sections")
    for section in page["sections"]:
        fields(section, "name order bosses", "note gate")
        for key in section.keys() - {"bosses"}:
            string(section[key])
        require(array(section["bosses"]), "empty section")
        bosses.extend(section["bosses"])
    require(len(set(bosses)) == len(bosses) and set(bosses) == set(page["heads"]), "invalid section membership")
    for slug, at in page["heads"].items():
        require(re.fullmatch(SLUG, slug), "invalid head slug")
        if at is None:
            require(page["open"], "unrecorded head placement gap")
        else:
            point(at)
    for key in ("labels", "shortNames", "badges"):
        for slug, value in page.get(key, {}).items():
            require(slug in bosses, f"unknown {key} reference")
            if key == "labels":
                point(value)
            elif key != "badges" or value is not None:
                string(value)


def validate_page(data):
    common = "id art name verified build sources evidence open "
    encounter = "raid" in data
    try:
        if encounter:
            fields(data, common+"aliases encounterID raid npcs summary initials phases abilities")
            required = {"summary", "art", "npcs"}
        else:
            fields(data, common+"short size instanceID sort entrances sections bring doors badges heads",
                   "labels shortNames")
            required = {"art", "heads", "sections", "doors", "bring", "instanceID"}
        require(re.fullmatch(SLUG, data["id"]) and data["id"] == data["art"], "invalid page slug or art")
        string(data["name"])
        verified = datetime.date.fromisoformat(data["verified"])
        positive(data["build"])
        for gap in array(data["open"]):
            require(isinstance(gap, str) and gap.strip(), "empty open question")
        require(isinstance(data["sources"], dict) and data["sources"], "missing sources")
        by_url = {}
        for key, source in data["sources"].items():
            fields(source, "url read updated kind independentGroup", "locator")
            for attr in source.keys() - {"updated"}:
                require(isinstance(source[attr], str) and source[attr].strip(), f"invalid source {key} {attr}")
            url = urlsplit(source["url"])
            require(key.strip() and url.scheme == "https" and url.hostname and
                    not re.search(r"\s", source["url"]), f"invalid source URL {key}")
            group = source["independentGroup"]
            require(by_url.setdefault(source["url"], group) == group, "conflicting independent groups")
            read = datetime.date.fromisoformat(source["read"])
            require(read <= verified, "source read after verification")
            if source["updated"] is not None:
                require(datetime.date.fromisoformat(source["updated"]) <= read, "source updated after read")
        require(required <= data["evidence"].keys(), "missing evidence")
        for path, keys in data["evidence"].items():
            refs(data, keys, gap=True)
            node = data
            for part in path.split("."):
                if part == "positions" and isinstance(node, dict) and "spots" in node:
                    continue
                node = node[int(part)] if isinstance(node, list) else node[part]
        if encounter:
            check_encounter(data)
        else:
            check_raid(data)
    except (ValueError, KeyError, TypeError, IndexError, AttributeError) as exc:
        raise ValueError(f"{data.get('id')}: {exc}") from exc


def validate(raids, encounters, page=None):
    require(not raids.keys() & encounters.keys(), "duplicate slug")
    for slug, data in (raids | encounters).items():
        validate_page(data)
        require(slug == data["id"], "page slug mismatch")
    for rid, (instance, size, roster) in ROSTER.items():
        if not page or page == rid:
            require(rid in raids and raids[rid]["instanceID"] == instance and raids[rid]["size"] == size,
                    f"missing or incorrect raid {rid}")
            require(roster.keys() <= raids[rid]["heads"].keys(), f"missing bosses in {rid}")
        for slug, eid in roster.items():
            if not page or page == slug:
                require(slug in encounters and encounters[slug]["encounterID"] == eid and
                        encounters[slug]["raid"] == rid, f"missing or incorrect encounter {slug}")
    if not page:
        require(len({r["instanceID"] for r in raids.values()}) == len(raids), "duplicate instance ID")
        require(len({e["encounterID"] for e in encounters.values()}) == len(encounters), "duplicate encounter ID")
        for rid, raid in raids.items():
            members = {slug for slug, e in encounters.items() if e["raid"] == rid}
            require(members == raid["heads"].keys(), f"wrong raid membership {rid}")
            require(len({encounters[s]["initials"] for s in members}) == len(members), "duplicate initials")
        require(all(e["raid"] in raids for e in encounters.values()), "unknown raid")


def sheet_pages(blob):
    """Read the page identifiers from the WebP XMP chunk without an image dependency."""
    require(blob[:4] == b"RIFF" and blob[8:12] == b"WEBP" and
            int.from_bytes(blob[4:8], "little") == len(blob)-8, "invalid WebP")
    offset = 12
    while offset + 8 <= len(blob):
        size = int.from_bytes(blob[offset+4:offset+8], "little")
        if blob[offset:offset+4] == b"XMP ":
            metadata = ET.fromstring(blob[offset+8:offset+8+size])
            return metadata.find(".//{urn:mytikas}pages").text.split()
        offset += 8 + size + size%2
    raise ValueError("missing sheet index")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError) as exc:
        sys.exit(str(exc))
