#!/bin/sh
set -eu
base=${1:-a738a8ec015d78d9be4c2168ad8f26e3f0b6f001}
head=${2:-HEAD}
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
mkdir "$dir/tests"
if git cat-file -e "$head:scripts/lua-suites.txt" 2>/dev/null; then
    git show "$head:scripts/lua-suites.txt" > "$dir/suites"
else
    # Historical candidates predate the suite manifest.
    printf '%s\n' addon-load forever-map rank-roster raid raid-readiness > "$dir/suites"
fi
test -s "$dir/suites"
: > "$dir/shared"
# A regression suite that first ships with the fix can be expected to
# fail on the older code. Replay all shared suites on both revisions.
while read -r suite; do
    case "$suite" in *[!a-z0-9-]*|"") echo "Invalid suite name" >&2; exit 1 ;; esac
    if git cat-file -e "$base:tests/$suite.lua" 2>/dev/null; then
        echo "$suite" >> "$dir/shared"
    fi
    git show "$head:tests/$suite.lua" > "$dir/tests/$suite.lua"
done < "$dir/suites"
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
        while read -r suite; do
            case "$suite" in
                bigbook-replay|gear-privacy|restricted-tables|legacy-board|kos-sender)
                    if [ "$side" = base ] && ! grep -Fxq "$suite" ../shared; then
                        echo "new regression suite on head: $suite"
                        continue
                    fi ;;
            esac
            if [ "$suite" = raid-readiness ] && [ "$side" = base ] && [ ! -f Mytikas/Guild/Core/RaidReadiness.lua ]; then
                echo "skip raid-readiness: not in base"
                continue
            fi
            grep -Eq '^[[:space:]]*assert\(' "tests/$suite.lua"
            lua5.1 "tests/$suite.lua" "$side"
        done < ../suites
    )
done
