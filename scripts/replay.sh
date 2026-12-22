#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
exec python3 scripts/replay.py "${1:-a738a8ec015d78d9be4c2168ad8f26e3f0b6f001}" "${2:-HEAD}"
