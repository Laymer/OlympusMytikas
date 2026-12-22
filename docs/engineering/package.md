# Package verification

Run `./scripts/check.sh` on a clean commit and `./scripts/qa.sh origin/main HEAD packaging` to repeat the package check. The verifier compares every ZIP name and byte against tracked Mytikas files, checks archive limits and Windows paths, and requires one installable Mytikas directory, its TOC, a complete Lua file list and all entries in `scripts/required-assets.txt`. Keep that inventory current for licenses, fonts and media.

Use the fixture tests for publishing paths. Leave historical tags and website downloads untouched. Never publish a release or include player records during testing.
