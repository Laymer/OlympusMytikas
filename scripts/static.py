"""Run correctness checks on Git's file list, including files outside the addon."""
import subprocess
import sys

from check_candidate import git


def run(*args):
    result = subprocess.run(args)
    if result.returncode:
        sys.exit(f"{args[0]} failed")


def version(tool, expected, flag="--version"):
    actual = subprocess.check_output([tool, flag], text=True, stderr=subprocess.STDOUT)
    if expected not in actual.splitlines():
        sys.exit(f"Expected {expected}, found {actual}")


version("luacheck", "Luacheck: 1.2.0", "-v")
version("ruff", "ruff 0.14.10")
version("shellcheck", "version: 0.11.0")
version("actionlint", "1.7.12", "-version")
paths = git("ls-files", "-z").decode().split("\0")[:-1]
lua = [p for p in paths if p.endswith(".lua")]
shell = [p for p in paths if p.endswith(".sh")]
if subprocess.run(["git", "grep", "-Il", "MytikasV2", "--", "Mytikas"]).returncode != 1:
    sys.exit("Check for obsolete addon names failed")
run("luac5.1", "-p", "--", *lua)
run("luacheck", "-q", "--codes", "--", *lua)
run("ruff", "check", "--target-version", "py310", "--select", "E9,F", "--",
    *(p for p in paths if p.endswith(".py")))
for path in shell:
    run("dash", "-n", "./" + path)
run("shellcheck", "-s", "sh", "--", *shell)
run("actionlint", *(p for p in paths if p.startswith(".github/workflows/") and p.endswith((".yml", ".yaml"))))
