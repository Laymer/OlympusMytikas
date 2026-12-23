# Raid Guide

Olympus Mytikas members can open **Raid Guide** next to Raid Readiness or type `/mytikas raid`. The shortcut uses the guild window even when J belongs to Blizzard. `/mytikas guide` still opens Start here. Only Forever (16001) displays tactics. The other interfaces show a translated explanation.

## Before the pull

Select a raid, then a boss on the overview. The room faces north. Gold arrows show boss facing. Gold numbers before an instruction identify areas on the diagram. For example, 1·3 links the instruction to both areas 1 and 3. Red marks danger regardless of the color of the spell in game. Amber marks adds and cyan marks a destination. T, M, R and H identify tanks, melee, ranged and healers. MT and OT distinguish tank assignments. A is everyone. A dashed boss ring indicates flight. The red strip names the wipe risk. You can highlight a role or hover over a marker or instruction. The whole raid's instructions stay visible.

Phase changes are manual. Each opening starts at the first phase. There is no live positioning, encounter tracking, chat output or roster lookup. The game adapter reads the eighth result of GetInstanceInfo only when opening. A known current raid takes precedence over the remembered raid. Explicit choices save raid, boss and role in `ns.Settings().raidGuide`. Access and client support are checked again on interaction. Waypoints require a click and all three supported map operations. The Blackmaw portal is indoors and has written directions only.

## Reading the evidence

A question mark denotes one independent source group. When it follows the schematic label, at least one placement or part of the room has only one source group. A missing role instruction or map position is identified in the interface. Positions and distances are schematic. Directions in the diagrams illustrate a supported arrangement, including one example of a variable attack. They cannot promise an exact safe radius. The verification stamp refers to the source review and target UI build. It does not indicate a successful in-game test.

Thanks to the authors of [DBM-Vanilla](https://github.com/DeadlyBossMods/DBM-Vanilla/tree/5e90d33f18373f47f6287e4ee56c883d9eef2bb5/DBM-Raids-Forever) for observations from pulls and [AdventureGuideClassic](https://github.com/fooxytv/AdventureGuideClassic/tree/50ecf9d7aa15c14d4a6ebca8a7c67fe21d571686/data/Raids/forever) for identification data. The research files credit the guides, raid logs, maps and clear videos for each page. The artwork and short instructions are original. Research notes, URLs and ability inventories stay outside the package.

Review the [Forever hotfixes](https://worldofwarcraft.blizzard.com/en-us/news/24315281) before updating. Distinguish the December 21 [community report about Sonya](https://wowforever.be/news/sonya-darkhallow-hits-softer-in-her-last-phase/) from official changes. Record disagreements, unsupported claims and omitted mechanics in the source JSON.

## Maintenance

1. Read the [authoring contract](../../tools/raid-guide/README.md). Edit the affected JSON and flat-fill SVG. Keep slugs stable and record the sources for every changed claim.
2. Run `python3 tools/raid-guide/build.py --page onyxia --check` with the relevant slug. A scoped build isolates the page for authoring. Run `python3 tools/raid-guide/build.py` for the whole roster, then `python3 tools/raid-guide/build.py --check`. The compiler verifies the checked-in bytes offline and uses only the Python standard library.
3. Use a separate environment with Lua 5.1 and `pip install -r tools/raid-guide/requirements-preview.txt`. Run `python3 tools/raid-guide/preview.py --all --size 1130x560 --output /tmp/guide-small` and repeat at 1600x900. Use `--locale` for other languages. Set `RG_KOREAN_FONT` or `RG_CYRILLIC_FONT` to a local font path if necessary. Selawik lacks Hangul and Cyrillic. Noto Sans KR and DejaVu Sans approximate the client fonts. The preview uses initials in place of client portraits.
4. Ask a second reader to check sources, markers and hotfixes and a fresh reader to explain each picture without seeing the sources. Repeat after any relevant change. A successful blind read is qualitative. It does not measure human reading speed.
5. Regenerate the sheets with `python3 tools/raid-guide/preview.py --contact-sheets --output docs/engineering/raid-guide`. Keep [Barrow Deeps](raid-guide/barrow-deeps.webp), [Hyjal Summit](raid-guide/hyjal-summit.webp) and [Onyxia's Lair](raid-guide/onyxias-lair.webp) under 1.5 MB each. Register new textures in `scripts/required-assets.txt` and run [QA and replay](parity.md) on the committed candidate.

## Architecture and verification limits

The compiler emits readable Lua and type 10 BGRA textures. Each raid overview also has a type 2 uncompressed 256×256 copy in `Media/raidmaps`. The client draws this beneath the full-resolution image on the same clipped frame, above the opaque panel. Both copies use the same crop and marker coordinates. The game and Pillow painters consume the same geometry, interactions and draw order from `RaidGuide.Draw`. The map crop uses 730 of 1024 rows. The client draws into pooled frames with a clipped art layer. The [Forever UI source](https://github.com/Gethe/wow-ui-source/tree/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_APIDocumentationGenerated) is the API reference for build 71619. Only a client can confirm texture decoding, portrait and model loading, font metrics, combat restrictions and actual waypoint support.

With Mytikas open on Forever, type `/guildy shots raids` to capture every guide page. The screenshot run uses a temporary guide panel and restores the prior selection. It avoids roster scans and checks access and the displayed page immediately before each capture. Use `/guildy shots stop` to cancel. No live client checks have been run. Follow the [ten-step client checklist](client.md#raid-guide).
