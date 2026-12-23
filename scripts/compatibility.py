"""Validate the static addon contracts alongside the simulated clients."""
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

from check_candidate import git
from suites import run_lua


def entries(toc):
    return [s.strip().replace("\\", "/") for s in toc.splitlines()
            if s.strip() and not s.lstrip().startswith("#")]


def verify(base):
    path = "Mytikas/Mytikas.toc"
    toc = Path(path).read_text(encoding="utf-8-sig")
    for field, expected in {
        "Interface": "11509, 16001, 20506",
        "SavedVariables": "MytikasRecruitDB, KillOnSightDB, MytikasDB, BigBookDB, GuildyDB",
        "SavedVariablesPerCharacter": None,
    }.items():
        values = re.findall(rf"^##\s*{field}\s*:(.*)$", toc, re.I | re.M)
        if [v.strip() for v in values] != ([expected] if expected else []):
            sys.exit(f"Changed TOC field {field}")
    old = entries(git("show", f"{base}:{path}").decode("utf-8-sig"))
    current = entries(toc)
    common = set(current) & set(old)
    if not common:
        sys.exit("No baseline TOC entries retained")
    if [x for x in current if x in common] != [x for x in old if x in common]:
        sys.exit("Relative TOC order changed")
    root = ET.parse("Mytikas/Bindings.xml").getroot()
    bindings = {
        "Post a recruitment ad": "MytikasRecruit_Post",
        "Open the Mytikas Recruit window": "MytikasRecruit_UI",
        "Open the Big Book of Dickheads": "MytikasBigBook_UI",
    }
    if root.tag != "Bindings" or len(root) != len(bindings):
        sys.exit("Invalid binding list")
    for binding in root:
        name = binding.get("name")
        fn = bindings.pop(name, None)
        if (binding.tag != "Binding" or not fn or binding.get("category") != "Mytikas"
                or " ".join((binding.text or "").split()) != f"if {fn} then {fn}() end"):
            sys.exit(f"Changed keybinding {name}")


if __name__ == "__main__":
    verify(sys.argv[1])
    for name in ("compatibility", "locales", "raid", "restricted-tables", "gear-privacy",
                 "raid-guide", "guild-pins", "kos-pins", "legacy-board", "bigbook-replay", "kos-sender"):
        run_lua(name)
