#!/bin/sh
# Ubuntu 24.04 x86-64. Install into a private directory on PATH.
set -eu
prefix=${1:?Supply an absolute installation directory}
mkdir -p "$prefix/bin"
python3 -m venv "$prefix"
"$prefix/bin/pip" install ruff==0.14.10 shellcheck-py==0.11.0.1
for rock in argparse:0.7.2-1 luafilesystem:1.9.0-1 luacheck:1.2.0-1; do
    luarocks --lua-version=5.1 --tree="$prefix" install "${rock%:*}" "${rock#*:}"
done
archive=$(mktemp)
trap 'rm -f "$archive"' EXIT
curl -fsSL --retry 3 https://github.com/rhysd/actionlint/releases/download/v1.7.12/actionlint_1.7.12_linux_amd64.tar.gz -o "$archive"
echo "8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8  $archive" | sha256sum -c -
tar -xzf "$archive" -C "$prefix/bin" actionlint
