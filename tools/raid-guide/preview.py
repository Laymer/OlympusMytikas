"""Paint RaidGuide.Draw results with generated TGA files and the shipped Selawik fonts.

Cyrillic and Hangul are approximate. Set RG_CYRILLIC_FONT or RG_KOREAN_FONT
to override DejaVu Sans and Noto Sans CJK respectively. Portraits use initials.
"""
import argparse
import io
import json
import math
import os
import re
import subprocess
import sys
import tempfile
from functools import cache, lru_cache
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

import build


def family(text):
    if re.search("[가-힣]", text):
        return "ko"
    if re.search("[\u0400-\u04ff]", text):
        return "cy"
    return "en"


@cache
def font(kind, size, bold):
    if kind == "ko":
        name = os.environ.get("RG_KOREAN_FONT", "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc")
    elif kind == "cy":
        name = os.environ.get("RG_CYRILLIC_FONT", "DejaVuSans-Bold.ttf" if bold else "DejaVuSans.ttf")
    else:
        name = build.ROOT / "Mytikas/Media/Fonts" / ("selawikb.ttf" if bold else "selawik.ttf")
    return ImageFont.truetype(str(name), size)


def layout(root, size, locale, page):
    tables = [build.advances(bold).copy() for bold in (False, True)]
    strings = (build.ROOT / "Mytikas/Guild/Locales" / f"{locale}.lua").read_text(encoding="utf-8")
    # The game replaces the entire font on a mixed-script label. Measure the
    # English trigger, punctuation and numbers in that fallback font too.
    glyphs = set("".join(line for line in strings.splitlines() if "RG_" in line))
    kind = family("".join(glyphs))
    if kind != "en":
        glyphs.update(chr(i) for i in range(32, 127))
        glyphs.update("–·‹›")
        for bold in (False, True):
            face = font(kind, 100, bold)
            tables.append({c: face.getlength(c)/100 for c in sorted(glyphs)})
    cmd = ["lua5.1", "tools/raid-guide/preview.lua", *map(str, size), locale, str(root/build.DATA),
           page or "", "metrics"]
    result = subprocess.check_output(cmd, cwd=build.ROOT, text=True, input=json.dumps(tables, ensure_ascii=False))
    return json.loads(result)


@cache
def texture(path):
    with Image.open(path) as image:
        return image.convert("RGBA")


@lru_cache(maxsize=64)
def small_mask(path, size):
    # Reuse the same downsized masks for dozens of discs on every page.
    # Tinting below creates a new image and leaves the cached alpha intact.
    return texture(path).resize(size, Image.Resampling.LANCZOS)


def paint(root, size, commands):
    panel = Image.new("RGB", size, "#11141A")
    draw = ImageDraw.Draw(panel, "RGBA")
    canvas = None
    clip = None
    for cmd in commands:
        x, y, w, h = (cmd[key] for key in ("x", "y", "w", "h"))
        left, top, right, bottom = map(round, (x, y, x+w, y+h))
        color = bytes.fromhex(cmd["color"])
        alpha = round(cmd["alpha"] * 255)
        kind = cmd["kind"]
        if cmd.get("canvas") and canvas is None:
            clip = (left, top, right, bottom)
            canvas = panel.crop(clip)
        if cmd.get("canvas"):
            target = canvas
            ox, oy = clip[:2]
            painter = ImageDraw.Draw(target, "RGBA")
        else:
            target, painter, ox, oy = panel, draw, 0, 0
        if kind == "rect":
            if right > left and bottom > top:
                painter.rectangle((left-ox, top-oy, right-ox-1, bottom-oy-1), fill=(*color, alpha))
        elif kind == "texture":
            path = root/build.MEDIA/(cmd["asset"] + ".tga")
            image = texture(path)
            if "uv" in cmd:
                u, v, t, b = cmd["uv"]
                image = image.crop((round(u*image.width), round(t*image.height),
                                    round(v*image.width), round(b*image.height)))
            dims = (max(1, right-left), max(1, bottom-top))
            if "uv" not in cmd and max(dims) <= 128 and cmd["color"] != "FFFFFF":
                image = small_mask(path, dims)
            else:
                image = image.resize(dims, Image.Resampling.LANCZOS)
            if cmd["color"] != "FFFFFF":
                tinted = Image.new("RGBA", image.size, tuple(color))
                tinted.putalpha(image.getchannel("A"))
                image = tinted
            if alpha != 255:
                image.putalpha(image.getchannel("A").point(lambda a: round(a*alpha/255)))
            if cmd.get("rotation"):
                image = image.rotate(-cmd["rotation"], Image.Resampling.BICUBIC, expand=True)
            target.paste(image, (round(x+w/2-image.width/2)-ox, round(y+h/2-image.height/2)-oy), image)
        else:
            label = cmd["initials"] if kind == "head" else cmd["text"]
            face = font(family(label), cmd["size"], cmd["bold"])
            align = "CENTER" if kind == "head" else cmd["align"]
            px, anchor = {"LEFT": (x, "lm"), "CENTER": (x+w/2, "mm"), "RIGHT": (x+w, "rm")}[align]
            painter.text((round(px)-ox, round(y+h/2)-oy), label, font=face, anchor=anchor, fill=(*color, alpha))
    panel.paste(canvas, clip)
    return panel


def sheet(items):
    names = " ".join(name for name, _ in items)
    metadata = ('<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">'
                '<rdf:Description xmlns:rg="urn:mytikas"><rg:pages>' + names +
                '</rg:pages></rdf:Description></rdf:RDF></x:xmpmeta>').encode()
    cols = min(3, max(1, math.ceil(math.sqrt(len(items)/2))))
    for width in (740, 640, 550, 470):
        height = round(width*items[0][1].height/items[0][1].width)
        grid = Image.new("RGB", ((width+12)*cols+12, (height+40)*math.ceil(len(items)/cols)+12), "#080C12")
        draw = ImageDraw.Draw(grid)
        for i, (name, image) in enumerate(items):
            x, y = 12+(width+12)*(i%cols), 8+(height+40)*(i//cols)
            draw.text((x, y), name, font=font("en", 17, True), fill="#F6C573")
            grid.paste(image.resize((width, height), Image.Resampling.LANCZOS), (x, y+28))
        for quality in (90, 80, 68):
            out = io.BytesIO()
            grid.save(out, format="WEBP", xmp=metadata, quality=quality, method=5)
            if out.tell() <= 1_500_000:
                return out.getvalue()
    raise ValueError("contact sheet exceeds 1.5 MB")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--all", action="store_true")
    mode.add_argument("--page")
    mode.add_argument("--contact-sheets", action="store_true")
    parser.add_argument("--size", default="1130x560")
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--locale", choices="enUS deDE esES frFR koKR ptBR ruRU ukUA".split(), default="enUS")
    args = parser.parse_args()
    w, h = map(int, args.size.split("x"))
    build.require(1130 <= w <= 4000 and 560 <= h <= 2400, "window size outside guide bounds")
    size = (w-22, h-74)
    args.output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temp:
        root = build.ROOT
        if args.page:
            root = Path(temp)
            for name, blob in build.outputs(args.page).items():
                path = root/name
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(blob)
        sheets = {}
        for page in layout(root, size, args.locale, args.page):
            state = page["state"]
            name = state["raid"]
            if state.get("boss"):
                name = f"{state['boss']}-{state['phase']}"
            image = paint(root, size, page["commands"])
            if args.contact_sheets:
                sheets.setdefault(state["raid"], []).append((name, image))
            else:
                image.save(args.output / (name+".png"))
                print(name)
        for raid, items in sheets.items():
            result = sheet(items)
            (args.output / (raid+".webp")).write_bytes(result)
            print(raid, len(items), len(result))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError) as exc:
        sys.exit(str(exc))
