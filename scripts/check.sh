#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

find Mytikas tests -name "*.lua" -type f -exec luac5.1 -p {} +
if grep -rIl 'MytikasV2' Mytikas; then
    echo "The files above still name MytikasV2" >&2
    exit 1
fi
python3 scripts/suites.py
python3 scripts/check_candidate.py
