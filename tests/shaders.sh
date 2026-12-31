#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks that each compiled shader is made from the source beside it. The compiled ones
# are kept in the repository, so that building the RPM needs no Qt.
#   shaders.sh         check
#   shaders.sh make    compile them again, after a change to a source
set -euo pipefail
[ -e /run/.containerenv ] || { echo "This runs only in a container." >&2; exit 2; }
cd "$(dirname "$0")/.."
new="$(mktemp)"
trap 'rm -f "$new"' EXIT
for source in $(find qml -name '*.frag'); do
    /usr/lib64/qt6/bin/qsb --glsl "100 es,120,150" -o "$new" "$source"
    if [ "${1:-}" = make ]; then
        cat "$new" > "$source.qsb"
    elif cmp -s "$new" "$source.qsb"; then
        echo "PASS $source"
    else
        echo "FAIL $source.qsb is not made from its source: run shaders.sh make"
        exit 1
    fi
done
