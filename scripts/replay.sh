#!/bin/sh
set -eu
base=${1:-a738a8ec015d78d9be4c2168ad8f26e3f0b6f001}
head=${2:-HEAD}
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
git archive "$head" tests > "$dir/tests.tar"
for side in base head; do
    if [ "$side" = base ]; then rev=$base; else rev=$head; fi
    git rev-parse "$rev^{commit}"
    mkdir "$dir/$side"
    git archive "$rev" Mytikas > "$dir/src.tar"
    (
        cd "$dir/$side"
        tar xf ../src.tar
        tar xf ../tests.tar
        for suite in addon-load forever-map rank-roster raid; do
            test -s "tests/$suite.lua"
            lua5.1 "tests/$suite.lua"
        done
    )
done
