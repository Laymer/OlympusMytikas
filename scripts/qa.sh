#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
base=$(git rev-parse --verify --end-of-options "${1:?Usage: qa.sh BASE HEAD}^{commit}")
head=$(git rev-parse --verify --end-of-options "${2:?Usage: qa.sh BASE HEAD}^{commit}")
if [ "$head" != "$(git rev-parse HEAD)" ] || [ -n "$(git status --porcelain)" ]; then
    echo "Check out the candidate on a clean tree and commit all changes first" >&2
    exit 1
fi
printf 'base=%s tested=%s\n' "$base" "$head"
lua5.1 -e 'assert(_VERSION == "Lua 5.1")'
case ${3:-all} in
    static) python3 scripts/static.py ;;
    behavior) python3 scripts/suites.py ;;
    compatibility) python3 scripts/compatibility.py "$base" ;;
    replay) ./scripts/replay.sh "$base" "$head" ;;
    packaging) python3 scripts/check_candidate.py ;;
    faults) python3 tools/raid-readiness/faults.py . ;;
    all)
        for job in static behavior compatibility replay packaging faults; do
            "$0" "$base" "$head" "$job"
        done ;;
    *) echo "Unknown check" >&2; exit 1 ;;
esac
