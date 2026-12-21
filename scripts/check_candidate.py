"""Check the committed archive against tracked files and run release tests."""
import io
from pathlib import Path
import re
import subprocess
import sys
import unittest
import zipfile

from package_addon import check_manifest


def git(*args):
    return subprocess.check_output(["git", *args])


def verify():
    paths = git("ls-files", "-z", "Mytikas").decode().split("\0")[:-1]
    expected = {name: Path(name).read_bytes() for name in paths}
    data = git("archive", "--format=zip", "HEAD", "Mytikas/")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        files = [entry for entry in archive.infolist() if not entry.is_dir()]
        if len(files) != len(expected) or {e.filename: archive.read(e) for e in files} != expected:
            sys.exit("Commit addon changes before checking ZIP parity")
    toc = expected["Mytikas/Mytikas.toc"].decode("utf-8-sig")
    version = re.search(r"(?m)^## Version: (\d+\.\d+\.\d+)\s*$", toc)
    if not version:
        sys.exit("Missing release version")
    check_manifest(expected, version[1])
    entries = [line.strip().replace("\\", "/") for line in toc.splitlines()
               if line.strip() and not line.lstrip().startswith("#")]
    if len(set(entries)) != len(entries) or set(entries) != {
        name.removeprefix("Mytikas/") for name in paths if name.endswith(".lua")
    }:
        sys.exit("Duplicate or incomplete TOC")
    for asset in ("Guild/LICENSE", "libs/LICENSE-Ace3.txt", "libs/LICENSE-HereBeDragons.txt",
                  "Media/mytikas-logo.tga"):
        if not expected.get("Mytikas/" + asset):
            sys.exit("Missing asset " + asset)
    print(f"Verified {len(expected)} ZIP files and {len(entries)} TOC entries")


if __name__ == "__main__":
    verify()
    sys.path.insert(0, str(Path.cwd()))
    loader = unittest.TestLoader()
    for module in ("package_addon", "prepare_release", "publish_curseforge"):
        if not loader.discover("tests", pattern=f"test_{module}.py").countTestCases():
            sys.exit("Missing or empty suite " + module)
    suite = loader.discover("tests", pattern="test_*.py")
    sys.exit(not unittest.TextTestRunner(verbosity=2).run(suite).wasSuccessful())
