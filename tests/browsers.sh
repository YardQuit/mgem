#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how Firefox and Ladybird are told whose title bar they have, and Ladybird its colours, in a home folder made
# for it.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
HOME="$(mktemp -d)"; export HOME
unset XDG_CONFIG_HOME XDG_STATE_HOME
trap 'rm -r "$HOME"' EXIT
browsers() { python3 -I /mgem/qml/Mgem/Programs/browsers.py "$@" 2>&1; }
# The title bar alone, with the colours left to the browser.
say() { browsers "$1" own; }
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

rm -r "$base" "$HOME/.var"
bird="$HOME/.config/Ladybird/Profiles" flat="$HOME/.var/app/org.ladybird.Ladybird/config/Ladybird/Profiles"
draws() { grep -oP '"ui.window.use_client_side_decorations": *\K\w+' "$1/Settings.json"; }
say desktop
check "without Ladybird nothing is made" "$(ls "$HOME/.config" "$HOME/.local" 2>&1 | grep -v 'No such')" ""
mkdir -p "$bird/default" "$bird/work" "$bird/odd" "$flat/default"
kept='{"window":{"width":900},"configVariables":{"a.b":18446744073709551615,"ui.window.use_client_side_decorations":true},"name":"Å"}'
echo "$kept" > "$bird/work/Settings.json"; chmod 640 "$bird/work/Settings.json"
echo '{"configVariables":{"ui.window.use_client_side_decorations":false}}' > "$bird/odd/Settings.json"
say own
check "Ladybird's is left alone before it is chosen" \
    "$(cat "$bird/work/Settings.json") $(draws "$bird/odd") $(ls "$bird/default")" "$kept false "
say desktop
check "all its profiles have the desktop's" \
    "$(draws "$bird/default")$(draws "$bird/work")$(draws "$bird/odd")$(draws "$flat/default")" falsefalsefalsefalse
check "its other settings and the rights stay" \
    "$(sed 's/: /:/g; s/, /,/g' "$bird/work/Settings.json") $(stat -c %a "$bird/work/Settings.json")" \
    "${kept/true/false} 640"
before="$(stat -c %i "$bird/work/Settings.json")"; say desktop
check "nor is this written again" "$(stat -c %i "$bird/work/Settings.json")" "$before"
say own
check "it draws its own again" "$(draws "$bird/default")$(draws "$bird/work")$(draws "$flat/default")" truetruetrue
check "but not where the person had chosen otherwise" "$(draws "$bird/odd")" false
sed -i 's/: true/: false/' "$bird/work/Settings.json"; say own
check "also when an open Ladybird wrote the old value after us" "$(draws "$bird/work")" true
say own; sed -i 's/: true/: false/' "$bird/work/Settings.json"; say own
check "then the choice in Ladybird works again" "$(draws "$bird/work")" false
mv "$bird/work/Settings.json" "$HOME/dots/bird.json"; ln -s "$HOME/dots/bird.json" "$bird/work/Settings.json"
sed -i 's/: false/: true/' "$HOME/dots/bird.json"; say desktop
check "a link to its settings stays one" \
    "$(readlink "$bird/work/Settings.json") $(draws "$bird/work")" "$HOME/dots/bird.json false"
rm "$bird/work/Settings.json"
list="$HOME/.local/state/mgem/ladybird-title.json"
echo '{"configVariables":{"ui.window.use_client_side_decorations":true}}' > "$bird/work/Settings.json"
echo '[]' > "$list"; chmod 400 "$list"
check "nothing is set that could not be taken back" \
    "$(say desktop | grep -c "$bird/work: Permission") $(draws "$bird/work")" "1 true"
chmod 600 "$list"; echo '["' > "$list"; chmod 400 "$bird/work/Settings.json"
check "settings that are read-only are left" \
    "$(say desktop | grep -c "$bird/work: Permission") $(draws "$bird/work")" "1 true"
chmod 600 "$bird/work/Settings.json"; say desktop
check "and a damaged list is begun again" "$(draws "$bird/work") $(grep -c "$bird/work" "$list")" "false 1"
echo '{"configVar' > "$bird/work/Settings.json"
check "settings that cannot be read are left and told of" \
    "$(say desktop | cut -d: -f2) $(cat "$bird/work/Settings.json")" ' its settings cannot be read {"configVar'
rm -r "$bird" "$flat"; mkdir "$HOME/bin"; printf '#!/bin/sh\n' > "$HOME/bin/ladybird"; chmod +x "$HOME/bin/ladybird"
PATH="$HOME/bin:$PATH" say desktop
check "the first start of an installed Ladybird has it too" \
    "$(draws "$bird/default") $(stat -c %a "$bird/default")" "false 700"

rm -r "$bird" "$HOME/bin" "$HOME/.local"
known="$HOME/.local/state/mgem/ladybird-colours.json"
# A profile as a new one of Ladybird's, or with no settings at all.
fresh() {
    rm -rf "$bird" "$known"; mkdir -p "$bird/default"
    [ -z "${1-}" ] || echo "$1" > "$bird/default/Settings.json"
}
theme() { grep -oP '"colorTheme": *"\K\w+' "$bird/default/Settings.json"; }
# As Ladybird writes it, and a person who has chosen there.
set_theme() { sed -i --follow-symlinks "s/\(\"colorTheme\": *\"\)\w*/\1$1/" "$bird/default/Settings.json"; }
tell() { browsers own "$1"; }

fresh; tell harbor
check "a profile without settings gets the colours" "$(theme)" harbor
fresh '{"appearance":{"colorTheme":"neutral","showHomeButton":true},"x":1}'; tell harbor
check "so does a neutral one, and the rest stays" "$(cat "$bird/default/Settings.json")" \
    '{"appearance": {"colorTheme": "harbor", "showHomeButton": true}, "x": 1}'
before="$(stat -c %i "$bird/default/Settings.json" "$known")"; tell harbor
check "it is not written again" "$(stat -c %i "$bird/default/Settings.json" "$known")" "$before"
tell copper
check "they follow the theme" "$(theme)" copper
tell neutral; tell moss
check "also by way of neutral" "$(theme)" moss
tell own
check "turned off, the usual ones are back" "$(theme)" neutral
tell harbor
check "and on again" "$(theme)" harbor

set_theme cherry; tell harbor
check "a theme chosen after ours is left" "$(theme)" cherry
set_theme neutral; tell moss; tell own; tell moss
check "now and later" "$(theme)" neutral
fresh; tell harbor; set_theme neutral; tell harbor
check "neutral chosen after ours is a choice too" "$(theme)" neutral
fresh; tell harbor; set_theme cherry; tell own
check "turning off leaves a chosen one" "$(theme)" cherry
fresh '{"appearance":{"colorTheme":"lagoon"}}'; tell harbor
check "a theme chosen before ours is left" "$(theme)" lagoon
set_theme neutral; tell harbor
check "also after it is given up" "$(theme)" neutral
fresh '{"appearance":{"colorTheme":"harbor"}}'; tell harbor; tell copper
check "the one we would have set, chosen before, is the person's" "$(theme)" harbor
fresh; tell own
check "off, nothing is made or remembered" "$(ls -A "$bird/default") $(ls "$known" 2> /dev/null)" " "

# An open Ladybird: a script has its own name as that of its process.
mkdir -p "$HOME/open"; printf '#!/bin/sh\nread _\n' > "$HOME/open/ladybird"; chmod +x "$HOME/open/ladybird"
mkfifo "$HOME/pipe"
open() { "$HOME/open/ladybird" < "$HOME/pipe" & exec 9> "$HOME/pipe"; sleep 0.3; }
close() { exec 9>&-; wait; }
fresh '{"appearance":{"colorTheme":"neutral"}}'; open
tell harbor; tell copper
set_theme neutral; tell copper
check "the value that an open Ladybird writes back is no choice" "$(theme)" copper
set_theme harbor; tell moss
check "nor one of ours that stood between" "$(theme)" moss
set_theme neutral; close; tell moss
check "nor after it has closed" "$(theme)" moss
set_theme neutral; tell moss
check "then neutral is a choice again" "$(theme)" neutral
fresh; open; tell harbor; set_theme cherry; tell harbor; close
check "a new theme chosen in an open one is a choice" "$(theme)" cherry
fresh; open; tell harbor; tell own
set_theme harbor; tell own
check "turned off, an open one does not keep ours" "$(theme)" neutral
close; tell own
check "and once it has closed we forget" "$(cat "$known")" "{}"

fresh '{"appearance":{"colorTheme":"neutral"}}'
mv "$bird/default/Settings.json" "$HOME/dots/bird.json"; ln -s "$HOME/dots/bird.json" "$bird/default/Settings.json"
chmod 640 "$HOME/dots/bird.json"; tell harbor
check "a link stays one, with its rights" "$(readlink "$bird/default/Settings.json")" "$HOME/dots/bird.json"
check "and it has the colours" "$(theme) $(stat -c %a "$HOME/dots/bird.json")" "harbor 640"
chmod 400 "$HOME/dots/bird.json"
check "read-only settings are left and told of" "$(tell copper | cut -d: -f2) $(theme)" " Permission denied harbor"
chmod 600 "$HOME/dots/bird.json"; tell copper
check "and are not taken for chosen afterwards" "$(theme)" copper
chmod 400 "$known"; rm "$HOME/dots/bird.json" "$bird/default/Settings.json"
check "nothing is set that could not be remembered" \
    "$(tell moss | grep -c Permission) $(ls -A "$bird/default")" "1 "
chmod 600 "$known"; echo '["' > "$known"; echo '{}' > "$bird/default/Settings.json"; tell moss
check "a damaged memory is begun again" "$(theme)" moss
echo '[]' > "$known"; tell copper
check "and what it no longer knows of is left" "$(theme)" moss
echo '{"appear' > "$bird/default/Settings.json"; rm "$known"
check "damaged settings are left and told of" \
    "$(tell moss | grep -c '^The colours .*cannot be read') $(cat "$bird/default/Settings.json")" '1 {"appear'

fresh; browsers desktop harbor
check "title and colours together" "$(draws "$bird/default") $(theme)" "false harbor"
browsers own harbor
check "colours alone" "$(draws "$bird/default") $(theme)" "true harbor"
browsers desktop own
check "title alone" "$(draws "$bird/default") $(theme)" "false neutral"
check "nothing of ours is left there" "$(find "$HOME" -name '.Settings.json.*' -o -name '.ladybird*')" ""
exit "$failed"
