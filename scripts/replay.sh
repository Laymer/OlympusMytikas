#!/bin/sh
set -eu
base=${1:-a738a8ec015d78d9be4c2168ad8f26e3f0b6f001}
head=${2:-HEAD}
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
mkdir "$dir/tests"
for suite in addon-load forever-map rank-roster raid raid-readiness; do
    git show "$head:tests/$suite.lua" > "$dir/tests/$suite.lua"
done
git show "$head:tests/raid-readiness-data.lua" > "$dir/tests/raid-readiness-data.lua"
for side in base head; do
    if [ "$side" = base ]; then rev=$base; else rev=$head; fi
    git rev-parse "$rev^{commit}"
    mkdir "$dir/$side"
    git archive "$rev" Mytikas > "$dir/src.tar"
    (
        cd "$dir/$side"
        tar xf ../src.tar
        cp -R ../tests .
        for suite in addon-load forever-map rank-roster raid raid-readiness; do
            if [ "$suite" = raid-readiness ] && [ "$side" = base ] && [ ! -f Mytikas/Guild/Core/RaidReadiness.lua ]; then
                echo "skip raid-readiness: not in base"
                continue
            fi
            grep -Eq '^[[:space:]]*assert\(' "tests/$suite.lua"
            lua5.1 "tests/$suite.lua"
        done
    )
done
