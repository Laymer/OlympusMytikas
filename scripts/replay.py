"""Run pristine base tests twice, then the candidate tests on the candidate."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

SUITES = Path(__file__).resolve().with_name("suites.py")


def snapshot(rev, dest):
    # git archive deliberately excludes tests. Use an isolated index instead.
    sha = subprocess.check_output(["git", "rev-parse", "--verify", "--end-of-options",
                                   rev + "^{commit}"], text=True).strip()
    print(dest.name, sha, flush=True)
    env = dict(os.environ, GIT_INDEX_FILE=str(dest.with_suffix(".index")))
    subprocess.run(["git", "read-tree", sha], env=env, check=True)
    subprocess.run(["git", "checkout-index", "--all", f"--prefix={dest}/"], env=env, check=True)
    # Only ancestors of the first manifest commit qualify for discovery-only replay.
    first = "3d6daa92076a0d6f2745708e7e9620e4ccc2dedf"
    return sha != first and subprocess.run(
        ["git", "merge-base", "--is-ancestor", sha, first]).returncode == 0


def exercise(root, historical):
    inventory = root.with_suffix(".json")
    cmd = [sys.executable, "-B", SUITES, "--inventory", inventory]
    if historical:
        cmd.append("--historical")
    subprocess.run(cmd, check=True, cwd=root)
    return json.loads(inventory.read_text())


def replay(base, head):
    with tempfile.TemporaryDirectory() as tmp:
        old, shared, new = (Path(tmp) / n for n in ("base", "shared", "candidate"))
        old_format = snapshot(base, old)
        new_format = snapshot(head, new)
        shutil.copytree(new, shared)
        shutil.rmtree(shared / "tests")
        shutil.copytree(old / "tests", shared / "tests")
        manifest = Path("scripts/lua-suites.txt")
        (shared / manifest).unlink(missing_ok=True)
        if (old / manifest).exists():
            shutil.copyfile(old / manifest, shared / manifest)
        previous = exercise(old, old_format)
        if exercise(shared, old_format).keys() != previous.keys():
            sys.exit("Baseline test inventory changed during replay")
        current = exercise(new, new_format)
        reduced = {name: (count, current.get(name, 0)) for name, count in previous.items()
                   if current.get(name, 0) < count}
        if reduced:
            sys.exit(f"Missing test IDs or fewer executed Lua assertion sites (base, head): {reduced}")


if __name__ == "__main__":
    replay(*sys.argv[1:])
