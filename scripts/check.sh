#!/bin/sh
set -eu
cd "$(dirname "$0")/.."

find Mytikas tests -name "*.lua" -type f -exec luac5.1 -p {} +
if grep -rIl 'MytikasV2' Mytikas; then
    echo "The files above still name MytikasV2" >&2
    exit 1
fi
for suite in addon-load forever-map rank-roster raid raid-readiness; do
    grep -Eq '^[[:space:]]*assert\(' "tests/$suite.lua"
    lua5.1 "tests/$suite.lua"
done
python3 scripts/check_candidate.py
