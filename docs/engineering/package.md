# Package verification

Run `./scripts/check.sh` on a clean commit and `./scripts/qa.sh origin/main HEAD packaging` to repeat the package check. The verifier compares every ZIP name and byte against tracked Mytikas files, checks archive limits and Windows paths, and requires one installable Mytikas directory, its TOC, a complete Lua file list and all entries in `scripts/required-assets.txt`. Keep that inventory current for licenses, fonts and media.

Use the fixture tests for publishing paths. Leave historical tags and website downloads untouched. Never publish a release or include player records during testing.

## Raid Guide media

Run `python3 tools/raid-guide/build.py --check` before packaging. The 4,000,000-byte guide budget includes every texture in `Mytikas/Media/raids` and `Mytikas/Media/raidmaps`, including reusable shapes and uncompressed overview copies. Only generated textures and Lua ship. Keep source research, SVG files, Pillow and review sheets outside the addon. A successful archive check cannot confirm that Forever decodes RLE. Restart fully for the [client checks](client.md#raid-guide).
