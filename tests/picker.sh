#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the picking of colours in a real MGEM session, as screen_tools.sh says. The parts do not depend on each other:
#   picker.sh pick      the magnifier, with the mouse and the keyboard, what is kept and copied, and when there is none
#   picker.sh window    the window with the kept colours, its palettes and what is written out
#   picker.sh control   the magnifier and the kept colours in the Control Panel
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/screen_tools.sh"
file=~/.local/share/mgem/colours.json
kept() {
    jq -r '[.palettes[] | "\(.name):" + ([.colours[] | .colour + (if .name == "" then "" else "=" + .name end)]
        | join(","))] | join(" ")' "$file" 2> /dev/null
}
opened() { windows mgem-picker; }
glass() { wait_for 1 layer mgem-capture; sleep 0.6; }
pasted() { wl-paste --no-newline 2> /dev/null; }
picture() { grim "/mgem/.project/tools/check/tmp-picker-$1.png" 2> /dev/null; }

# Both are windows that are not in use, and dimmed until a colour is picked.
window blue "#204060" 20 450 200 200
# Beside the window of the program, which is in the middle.
window red "#a01020" 1060 450 200 200
case "${1:-}" in
pick)
    mgem-picker pick 2> /tmp/pick.log & glass
    point 100 550; sleep 0.3; picture glass
    click; wait_for ":#204060" kept; sleep 0.3
    check "a click keeps the colour and copies it" "$(kept) $(pasted)" ":#204060 #204060"
    check "without complaints" "$(complaints /tmp/pick.log)" ""
    echo '{"pickerForm": "rgb"}' > "$settings"; sleep 1
    mgem-picker pick 2> /dev/null & glass
    point 1159 550; type -k Right -k Right -k Return; wait_for ":#a01020,#204060" kept; sleep 0.3
    check "so does the keyboard, in the form that was chosen" "$(kept) $(pasted)" ":#a01020,#204060 rgb(160, 16, 32)"
    mgem-picker pick --print > /tmp/printed 2> /dev/null & picking=$!
    glass; point 100 550; click; wait "$picking"
    check "printed it is neither kept nor copied" "$(cat /tmp/printed) $(kept) $(pasted)" \
        "#204060 :#a01020,#204060 rgb(160, 16, 32)"
    mgem-picker pick 2> /dev/null & glass
    type -k Escape; sleep 0.5
    check "Escape leaves" "$(layer mgem-capture) $(kept) $(ls "$XDG_RUNTIME_DIR" | grep -c '^mgem-capture$')" \
        "0 :#a01020,#204060 0"
    echo "{ broken" > "$file"
    mgem-picker pick 2> /dev/null & glass
    point 100 550; click; sleep 1
    check "a file with a mistake is left alone, and the colour copied" "$(cat "$file") $(pasted)" \
        "{ broken rgb(32, 64, 96)"
    check "which a notice says" "$(told | cut -c -26)" "Colour copied but not kept"
    mgem-picker pick 2> /dev/null & glass
    mgem-lock wait; sleep 1
    check "the lock ends it" "$(layer mgem-capture)" 0 ;;
window)
    mgem-picker > /tmp/window.log 2>&1 & wait_for 1 opened; sleep 1
    picture empty
    type p; glass
    point 100 550; click; wait_for ":#204060" kept
    type p; glass
    point 1160 550; click; wait_for ":#a01020,#204060" kept
    check "what is picked is kept, the newest first" "$(kept)" ":#a01020,#204060"
    sleep 0.5; type -k F2; sleep 0.7; type "Brick <b>red</b>"; type -k Return; sleep 0.7
    check "a colour has a name" "$(kept)" ":#a01020=Brick <b>red</b>,#204060"
    printf 'rgb(53, 161, 82)' | wl-copy; sleep 0.3
    type -M ctrl v -m ctrl; sleep 0.5
    check "one that is copied can be put in" "$(kept)" ":#35a152,#a01020=Brick <b>red</b>,#204060"
    picture kept
    type -M ctrl c -m ctrl; sleep 0.5
    check "and copied as hex" "$(pasted)" "#35a152"
    type -k Delete; sleep 0.5
    check "Delete takes it away" "$(kept)" ":#a01020=Brick <b>red</b>,#204060"
    type -M ctrl n -m ctrl; sleep 0.7; type "../Mine"; type -k Return; sleep 0.7
    printf '#ABC' | wl-copy; sleep 0.3; type -M ctrl v -m ctrl; sleep 0.5
    check "a new palette takes the next ones" "$(kept)" ":#a01020=Brick <b>red</b>,#204060 ../Mine:#aabbcc"
    printf 'no colour' | wl-copy; sleep 0.3; type -M ctrl v -m ctrl; sleep 0.5
    check "what is no colour is not taken" "$(kept)" ":#a01020=Brick <b>red</b>,#204060 ../Mine:#aabbcc"
    # The menus are in the bar: Palette is the second there, and saving for GIMP its fifth.
    point 72 14; click; sleep 0.6; picture menu
    type -k Down -k Down -k Down -k Down -k Down -k Return; sleep 1.2; picture saving
    type -k Return; sleep 1.2
    check "a palette of GIMP" "$(head -5 ~/-.-Mine.gpl 2> /dev/null | paste -sd'|')" \
        "GIMP Palette|Name: ../Mine|Columns: 0|#|170 187 204	#aabbcc"
    # Another program keeps one meanwhile.
    mgem-picker pick 2> /dev/null & glass
    point 100 550; click; sleep 1
    check "both write to the same file" "$(kept)" ":#204060,#a01020=Brick <b>red</b> ../Mine:#aabbcc"
    type -k Escape; wait_for 0 opened
    check "Escape closes it" "$(opened)" 0
    check "without complaints" "$(complaints /tmp/window.log)" "" ;;
control)
    mkdir -p "$(dirname "$file")"
    echo '{"palettes": [{"name": "", "colours": [{"colour": "#7733bb", "name": ""}]}]}' > "$file"
    mgem-control > /tmp/control.log 2>&1 & sleep 2.5
    type "accent"; type -k Return; sleep 0.5; picture control
    # The last of the round colours is one's own.
    type -k Tab -k Right -k Return; sleep 0.8; picture chooser
    type -k Tab -k Tab -k Tab -k Tab -k space; sleep 0.8
    check "a kept colour is used at once" "$(jq -r '.accentColour' "$settings")" "#7733bb"
    type -k Tab -k space; glass
    point 100 550; click; sleep 1.2; picture chosen
    check "and one of the screen" "$(jq -r '.accentColour' "$settings")" "#204060"
    check "without complaints" "$(complaints /tmp/control.log | grep -v 'quickshell\.')" "" ;;
*)
    sed -n '4,/^set/s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
exit "$failed"
