#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks what every program says for --version, from the source tree and from an installed
# one that exists only in a scratch folder, that the sentence and the icon of each program are the
# same in About and in its .desktop file, and that the icons for other desktops are as they are
# drawn. Needs no screen: "dev run tests/version.sh".
set -uo pipefail
[ -e /run/.containerenv ] || { echo "This runs only in a container." >&2; exit 2; }
cd "$(dirname "$0")/.."
failed=0
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}

# Without a screen a program that opens a window would fail or go on, not print this.
for program in bin/mgem* terminal/bin/mgem-terminal; do
    name="${program##*/}"
    check "$name from the source tree" "$(PATH="$PWD/bin:$PATH" timeout 5 "$program" --version 2>&1)" \
        "$name, MGEM from source"
done

mkdir -p "$work/usr/bin" "$work/usr/share/mgem"
cp bin/mgem* terminal/bin/mgem-terminal "$work/usr/bin/"
installed() { PATH="$work/usr/bin:$PATH" timeout 5 "$work/usr/bin/$1" --version 2>&1; }
# As the spec writes it, with what build-rpm.sh defines.
written() {
    printf '%s\n' '# Written by packaging/mgem.spec.' 'version=0.0.1' "build=$1" "commit=$2" "date=$3" \
        > "$work/usr/share/mgem/release"
}
written 12 1a2b3c4 2026-12-29
check "installed" "$(installed mgem-files)" "mgem-files, MGEM 0.0.1, build 12, commit 1a2b3c4, 2026-12-29"
check "mgem itself" "$(installed mgem)" "mgem, MGEM 0.0.1, build 12, commit 1a2b3c4, 2026-12-29"
written "" "" ""
check "the terminal, from a package of its own" "$(installed mgem-terminal)" "mgem-terminal, MGEM 0.0.1"
check "built without a number" "$(installed mgem-pdf)" "mgem-pdf, MGEM 0.0.1"

for file in applications/*.desktop terminal/*.desktop; do
    name="$(basename "$file" .desktop)"
    comment="$(sed -n 's/^Comment=//p' "$file")"
    said="$(grep -A3 "^        \"$name\": {" qml/Mgem/About/Catalogue.qml | sed -n 's/.*sentence: qsTr("\(.*\)")/\1/p')"
    check "the sentence on $name" "$comment." "$said"
    check "the icon of $name" "$(sed -n 's/^Icon=//p' "$file")" \
        "$(grep -A1 "^        \"$name\": {" qml/Mgem/About/Catalogue.qml | sed -n 's/.*icon: "\([^"]*\)".*/\1/p')"
done
check "the icons for other desktops" "$(packaging/draw-icons.sh "$work/icons" 2>&1 && diff -r "$work/icons" applications/icons)" ""
exit "$failed"
