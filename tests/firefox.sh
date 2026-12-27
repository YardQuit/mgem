#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how Firefox is told whose title bar it has, in a home folder made for it.
set -uo pipefail
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
HOME="$(mktemp -d)"; export HOME
unset XDG_CONFIG_HOME
trap 'rm -r "$HOME"' EXIT
say() { python3 -I /mgem/qml/Mgem/Programs/firefox.py "$@" 2>&1; }
line() { echo "user_pref(\"browser.tabs.inTitlebar\", $1);"; }

check "without Firefox nothing is made" "$(say desktop) $(ls -A "$HOME")" " "
base="$HOME/.mozilla/firefox" flatpak="$HOME/.var/app/org.mozilla.firefox/config/mozilla/firefox"
mkdir -p "$base/a.default" "$base/b.old" "$HOME/elsewhere" "$flatpak/c.default" "$base/unlisted"
printf '[Install4F]\nDefault=a.default\n[Profile1]\nName=b\nIsRelative=1\nPath=b.old\n[Profile0]\nIsRelative=1\nPath=a.default\n[Profile2]\nIsRelative=0\nPath=%s\n[Profile3]\nPath=gone\n' \
    "$HOME/elsewhere" > "$base/profiles.ini"
printf '[Profile0]\nIsRelative=1\nPath=c.default\n' > "$flatpak/profiles.ini"
printf '// mine\nuser_pref("a.b", 1);' > "$base/b.old/user.js"
chmod 640 "$base/b.old/user.js"
mkdir "$HOME/dots"; echo "$(line 1)" > "$HOME/dots/user.js"; ln -s "$HOME/dots/user.js" "$HOME/elsewhere/user.js"

say own
check "nothing is done before it is chosen" "$(find "$HOME" -name user.js -type f | wc -l) $(cat "$HOME/dots/user.js")" "2 $(line 1)"
say desktop
check "all profiles have it" "$(cat "$base/a.default/user.js" "$flatpak/c.default/user.js" | sort -u)" "$(line 0) // MGEM"
check "other lines stay" "$(cat "$base/b.old/user.js")" "$(printf '// mine\nuser_pref("a.b", 1);\n%s // MGEM' "$(line 0)")"
check "and the rights" "$(stat -c %a "$base/b.old/user.js")" 640
check "a link stays one" "$(readlink "$HOME/elsewhere/user.js") $(tail -n 1 "$HOME/dots/user.js")" "$HOME/dots/user.js $(line 0) // MGEM"
check "a folder that is no profile is left alone" "$(ls -A "$base/unlisted")" ""
before="$(stat -c %i "$base/b.old/user.js")"; say desktop
check "it is not written again" "$(stat -c %i "$base/b.old/user.js")" "$before"

line 0 > "$base/b.old/prefs.js"
say own
check "the usual value is set once where Firefox kept ours" "$(tail -n 1 "$base/b.old/user.js")" "$(line 2) // MGEM"
check "elsewhere the line goes" "$(ls -A "$base/a.default") $(cat "$HOME/dots/user.js")" " $(line 1)"
: > "$base/b.old/prefs.js"; say own
check "and there too, after Firefox has read it" "$(cat "$base/b.old/user.js")" "$(printf '// mine\nuser_pref("a.b", 1);')"
chmod 500 "$base/a.default"
check "a profile that cannot be written is told of" "$(say desktop | cut -d: -f2) $(tail -n 1 "$base/b.old/user.js")" " Permission denied $(line 0) // MGEM"
chmod 700 "$base/a.default"
check "nothing is left behind" "$(find "$HOME" -name '.user.js.*')" ""
exit "$failed"
