"""Prove broken fixtures cannot turn a missing test into a successful run."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = Path(__file__).resolve().parents[1] / "scripts"


class Discovery(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / "tests").mkdir()
        (self.root / "scripts").mkdir()
        self.manifest = self.root / "scripts/lua-suites.txt"
        self.manifest.write_text("sample\n")
        self.lua = self.root / "tests/sample.lua"
        self.lua.write_text("assert(true)")
        self.module = self.root / "tests/test_sample.py"
        self.module.write_text("import unittest\nclass Test(unittest.TestCase):\n def test_ok(self): self.assertTrue(True)")

    def run_fixture(self, error=None):
        result = subprocess.run([sys.executable, "-B", SCRIPTS / "suites.py"], cwd=self.root,
                                capture_output=True, text=True)
        if error is None:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(error, result.stderr)

    def test_manifest(self):
        self.run_fixture()
        for bad in ("", "sample\nsample", "../sample", "sample\n\n", "sample\nabsent"):
            with self.subTest(bad=bad):
                self.manifest.write_text(bad)
                self.run_fixture("Lua")
        self.manifest.write_text("sample")
        (self.root / "tests/new.lua").write_text("assert(true)")
        self.run_fixture("differs from discovery")

    def test_skipped_lua(self):
        for body in ("", "-- assert(true)", "if false then assert(true) end",
                     "assert(true)\nif true then return end\nassert(false)", "os.exit(0)"):
            with self.subTest(body=body):
                self.lua.write_text(body)
                self.run_fixture("failed or skipped")

    def test_empty_or_skipped_module(self):
        extra = self.root / "tests/test_extra.py"
        extra.write_text("import unittest")
        self.run_fixture("Empty or duplicate")
        extra.write_text(self.module.read_text().replace("self.assertTrue(True)", "self.skipTest('off')"))
        self.run_fixture("skipped or failed")
        extra.write_text("raise SystemExit(0)")
        self.run_fixture("exited before completion")
