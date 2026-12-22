"""Discover tests independently of the manifest and run them from the checkout under test."""
import argparse
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import sys
import unittest

RUNNER = Path(__file__).resolve().with_name("run-suite.lua")
MANIFEST = Path("scripts/lua-suites.txt")


def lua_suites(historical=False):
    found = {str(p.relative_to("tests").with_suffix("")) for p in Path("tests").rglob("*.lua")
             if p != Path("tests/raid-readiness-data.lua")}
    names = sorted(found) if historical and not MANIFEST.exists() else MANIFEST.read_text().splitlines()
    if not names or len(set(names)) != len(names) or any(
            not re.fullmatch(r"[a-z0-9]+(?:[-/][a-z0-9]+)*", n) for n in names):
        sys.exit(f"Empty, duplicate or malformed Lua suite list: {names}")
    if set(names) != found:
        sys.exit(f"Lua manifest differs from discovery: {set(names) ^ found}")
    return names


def run_lua(name, root=".", historical=False):
    path = f"tests/{name}.lua"
    cmd = ["lua5.1", RUNNER, path]
    if historical:
        cmd.append("historical")
    result = subprocess.run(cmd, cwd=root, text=True, capture_output=True, timeout=90)
    completed = re.search(r"QA complete " + re.escape(path) + r" ([1-9]\d*)\n\Z", result.stdout)
    if result.returncode or not completed:
        sys.exit(f"{path} failed or skipped\n{result.stdout}{result.stderr}")
    print(result.stdout, end="")
    return int(completed[1])


def test_ids(suite):
    for test in suite:
        if isinstance(test, unittest.TestSuite):
            yield from test_ids(test)
        else:
            yield test.id()


def python_tests():
    # Load every module even in subdirectories without __init__.py.
    sys.path[0] = str(Path.cwd())
    suite = unittest.TestSuite()
    ids = set()
    for path in sorted(Path("tests").rglob("*.py")):
        if path.name == "__init__.py":
            continue
        name = ".".join(path.with_suffix("").parts)
        spec = importlib.util.spec_from_file_location(name, path)
        module = importlib.util.module_from_spec(spec)
        sys.modules[name] = module
        spec.loader.exec_module(module)
        tests = unittest.defaultTestLoader.loadTestsFromModule(module)
        found = set(test_ids(tests))
        if not found or found & ids or len(found) != tests.countTestCases():
            sys.exit(f"Empty or duplicate tests in {path}")
        ids.update(found)
        suite.addTests(tests)
    result = unittest.TextTestRunner().run(suite)
    if not ids or not result.wasSuccessful() or result.skipped or result.testsRun != len(ids):
        sys.exit("Python tests missing, skipped or failed")
    return sorted(ids)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--historical", action="store_true")
    parser.add_argument("--inventory", type=Path)
    args = parser.parse_args()
    names = lua_suites(args.historical)
    inventory = {name: run_lua(name, historical=args.historical) for name in names}
    try:
        inventory.update(dict.fromkeys(python_tests(), 1))
    except SystemExit as exc:
        if not exc.code:
            sys.exit("Python suite exited before completion")
        raise
    if args.inventory:
        args.inventory.write_text(json.dumps(inventory))
