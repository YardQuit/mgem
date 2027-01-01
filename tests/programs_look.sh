#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how other programs are given the look:
#   programs_look.sh script   the script that writes the themes and sets the choices, by itself
#   programs_look.sh switch   light and dark mode one after another, slowly and quickly
#   programs_look.sh themes   themes that change, are incomplete or gone
#   programs_look.sh open     open programs with GTK 3 and 4, by their pixels, as the mode and the theme change
# The first runs in "dev run", the others inside a session, started by "dev session".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
chosen() { gsettings get org.gnome.desktop.interface "$1" | tr -d "'"; }

script() {
    local look data state
    look="$(cd "$(dirname "$0")/.." && pwd)/qml/Mgem/Programs/look.sh"
    HOME="$(mktemp -d)"; export HOME XDG_CONFIG_HOME="$HOME/.config"
    data=$HOME/data state=$HOME/state
    run() { sh "$look" "$data" "$state" "$@"; }
    # A list of files as the script reads it: a path and a text for each.
    files() { while [ $# -gt 0 ]; do printf '%s\n%s\036' "$1" "$2"; shift 2; done; }
    mkdir -p "$data"/{themes,icons}/MGEM-0000000{1,2,3} "$data/themes/MGEM-mine"

    text=$'two\nlines with \\n, 100 % and "quotes"\n'
    # As the shell does, the second list is given only when the first one has been taken.
    asked=$({ files themes/MGEM-aaaaaaaa/gtk-3.0/gtk.css "$text" themes/MGEM-aaaaaaaa/index.theme one; printf '\036'; sleep 0.5
        files icons/MGEM-bbbbbbbb/16/a.svg a icons/MGEM-bbbbbbbb/22/a.svg b icons/MGEM-bbbbbbbb/index.theme two; printf '\036'
    } | run MGEM-aaaaaaaa MGEM-bbbbbbbb "" "" interface gtk-theme MGEM-aaaaaaaa | paste -sd' ')
    check "it asks for the themes that are missing" "$asked" "themes icons"
    check "a text is written as it was given" "$(cat "$data/themes/MGEM-aaaaaaaa/gtk-3.0/gtk.css"; echo .)" "$text."
    check "and all files of the icons" "$(cat "$data"/icons/MGEM-bbbbbbbb/{16/a.svg,22/a.svg,index.theme})" abtwo
    check "the choice is set" "$(chosen gtk-theme)" MGEM-aaaaaaaa
    check "nothing is taken away while the other mode is not known" "$(ls "$data/themes" "$data/icons" | grep -c 0000000)" 6

    before=$(find "$data" -type f -printf '%i %T@ %p\n' | sort)
    asked=$(run MGEM-aaaaaaaa MGEM-bbbbbbbb MGEM-00000001 MGEM-00000002 < /dev/null)
    check "themes that are there are not asked for" "$asked" ""
    check "nor written" "$(find "$data" -type f -printf '%i %T@ %p\n' | sort)" "$before"
    check "those of the look and of the other mode stay, and what is not MGEM's" "$(cd "$data" && echo themes/* icons/*)" \
        "themes/MGEM-00000001 themes/MGEM-aaaaaaaa themes/MGEM-mine icons/MGEM-00000002 icons/MGEM-bbbbbbbb"

    # The shell ends in the middle of a list.
    files icons/MGEM-cccccccc/16/a.svg a icons/MGEM-cccccccc/22/a.svg b |
        run MGEM-aaaaaaaa MGEM-cccccccc "" "" > "$HOME/asked" 2> "$HOME/problem"
    check "a theme that was cut off is not complete" "$(ls "$data/icons/MGEM-cccccccc") $(cat "$HOME/problem")" \
        $'16\n22 cannot write icons/MGEM-cccccccc'
    check "and is asked for again" "$({ files icons/MGEM-cccccccc/index.theme three; printf '\036'; } |
        run MGEM-aaaaaaaa MGEM-cccccccc "" "")$(cat "$data/icons/MGEM-cccccccc/index.theme")" iconsthree

    # A folder for themes that cannot be written in. The list is longer than what awk reads at once.
    rm -r "$data"; mkdir -p "$data"/{themes,icons}
    long=$(seq -f 'rule%g { color: red; }' 5000)
    chmod 555 "$data/themes"
    { files themes/MGEM-dddddddd/gtk-3.0/gtk.css "$long" themes/MGEM-dddddddd/gtk-4.0/gtk.css "$long" \
        themes/MGEM-dddddddd/index.theme one; printf '\036'; sleep 0.5
        files icons/MGEM-eeeeeeee/16/a.svg a icons/MGEM-eeeeeeee/index.theme two; printf '\036'
    } | run MGEM-dddddddd MGEM-eeeeeeee "" "" interface gtk-theme MGEM-dddddddd interface icon-theme MGEM-eeeeeeee \
        > /dev/null 2> "$HOME/problem"
    chmod 755 "$data/themes"
    check "with a theme that cannot be written the icons are whole" "$(cat "$data"/icons/MGEM-eeeeeeee/{16/a.svg,index.theme})" atwo
    check "nothing else is made" "$(cd "$data" && find . -type f -o -type d -empty | sort | xargs)" \
        "./icons/MGEM-eeeeeeee/16/a.svg ./icons/MGEM-eeeeeeee/index.theme ./themes"
    check "and only what is there is chosen" "$(chosen gtk-theme) $(chosen icon-theme)" "MGEM-aaaaaaaa MGEM-eeeeeeee"

    # As on a full disk.
    mkdir -p "$data"/icons/MGEM-ffffffff/16 "$data"/icons/MGEM-0000000{1,2} "$data/themes/MGEM-aaaaaaaa"
    touch "$data/themes/MGEM-aaaaaaaa/index.theme"
    ln -s /dev/full "$data/icons/MGEM-ffffffff/16/a.svg"
    { files icons/MGEM-ffffffff/16/a.svg a icons/MGEM-ffffffff/index.theme three; printf '\036'; } |
        run MGEM-aaaaaaaa MGEM-ffffffff MGEM-aaaaaaaa MGEM-00000001 interface icon-theme MGEM-ffffffff > /dev/null 2>&1
    check "a theme that found no room is not complete" "$(ls "$data/icons/MGEM-ffffffff")" 16
    check "and the one in use stays" "$(chosen icon-theme) $(cd "$data/icons" && echo *)" \
        "MGEM-eeeeeeee MGEM-00000001 MGEM-eeeeeeee MGEM-ffffffff"

    # Taking away an earlier theme is cut off at once.
    mkdir "$HOME/bin"
    printf '#!/usr/bin/sh\n[ "$1" = -rf ] || exec /usr/bin/rm "$@"\n' > "$HOME/bin/rm"; chmod +x "$HOME/bin/rm"
    touch "$data/icons/MGEM-00000001/index.theme"
    PATH="$HOME/bin:$PATH" run MGEM-aaaaaaaa MGEM-eeeeeeee MGEM-aaaaaaaa MGEM-eeeeeeee < /dev/null
    check "a theme that is half taken away is not complete" "$(ls "$data/icons/MGEM-00000001")" ""
    rm -r "$HOME"
}

data=~/.local/share
dark() { jq .dark ~/.config/mgem/settings.json; }
# The themes that are there, with how many files each has when it is complete.
whole() { for one in "$data"/{themes,icons}/MGEM-*; do [ -f "$one/index.theme" ] && find "$one" -type f | wc -l; done | xargs; }
ready() { [ "$(whole | wc -w)" = 4 ] && [ "$(ls -d "$data"/{themes,icons}/MGEM-* | wc -l)" = 4 ]; }
until_ready() { for _ in $(seq 80); do ready && return; sleep 0.1; done; }
paper() { grep -oh 'theme_bg_color [^;]*' "$data/themes/$1/gtk-3.0/gtk.css" | cut -d' ' -f2; }
# What programs are told, and whether it is there: the scheme, the paper of the theme and the paper behind the icons.
told() {
    echo "$(chosen color-scheme) $(paper "$(chosen gtk-theme)") $(grep -c "$1" "$data/icons/$(chosen icon-theme)/48/text-x-generic.svg")"
}
light='prefer-light #fafafa 1' night='prefer-dark #080d15 1'

switch() {
    until_ready
    check "the themes of both modes are there soon after the start" "$(whole | tr ' ' '\n' | sort -n | uniq -c | xargs)" \
        "$(whole | awk '{ print "2 " $1 " 2 " $3 }')"
    listed() { find "$data"/{themes,icons} -printf '%i %T@ %p\n' | sort; }
    before=$(listed)
    mgem light-or-dark; sleep 0.4
    check "programs are told of the dark mode" "$(told '#080d15')" "$night"
    sleep 1.5; mgem light-or-dark; sleep 0.4
    check "and of the light one" "$(told '#fafafa')" "$light"
    sleep 1.5
    check "a switch writes no files" "$(listed)" "$before"
    for _ in $(seq 31); do hyprctl eval 'hl.dispatch(hl.dsp.global("mgem:dark"))' > /dev/null; sleep "0.0$((RANDOM % 9))"; done
    sleep 1.5
    check "many quick switches end in the right mode" "$(dark) $(told '#080d15')" "true $night"
    check "with all themes there" "$(listed)" "$before"

    # Whenever look.sh runs, it takes this away. It does once more after the last switch.
    sleep 2
    mkdir "$data/themes/MGEM-00000000"
    for step in 1 2 3 4 5 6 7 8 9 10; do
        # In one step, since an empty file is another look.
        jq ".volumeStep = $step" ~/.config/mgem/settings.json > ~/.config/mgem/new && mv ~/.config/mgem/{new,settings.json}
        sleep 0.1
    done
    sleep 2
    check "a setting that is nothing to other programs starts nothing" "$(ls "$data/themes" | grep -c 00000000)" 1
}

themes() {
    until_ready
    # A theme of one's own that changes all the time, with switches between.
    mkdir -p "$data/mgem/themes"
    own() {
        echo "{\"name\": \"Own\", \"light\": {\"paper\": \"#ffff$1\", \"ink\": \"#000000\"}, \"dark\": {\"paper\": \"#0000$1\", \"ink\": \"#ffffff\"}}" \
            > "$data/mgem/themes/own.json"
        echo "{\"theme\": \"own\", \"fontSize\": $((12 + 0x$1 % 5)), \"dark\": $2}" > ~/.config/mgem/settings.json
    }
    for step in 10 11 12 13 14 15 16 17 18 19; do own $step true; sleep "0.$((RANDOM % 5))"; own $step false; sleep "1.$((RANDOM % 3))"; done
    own 2a true; sleep 2.5
    check "a theme that changes ends in its last colours" "$(told '#00002a')" "prefer-dark #00002a 1"
    check "and so does its other mode" "$(for one in "$data"/themes/MGEM-*; do paper "${one##*/}"; done | sort | xargs)" "#00002a #ffff2a"

    # What a session leaves that was cut off while it wrote the other mode.
    other=$(basename "$(ls -d "$data"/icons/MGEM-* | grep -v "$(chosen icon-theme)")")
    rm -r "$data/icons/$other/index.theme" "$data/icons/$other/48"
    mgem light; sleep 1
    check "an incomplete theme is written again" "$(told '#ffff2a')" "prefer-light #ffff2a 1"
    rm -r "$data"/{themes,icons}/MGEM-????????
    mgem dark; sleep 1
    check "and one that is gone" "$(told '#00002a')" "prefer-dark #00002a 1"
    until_ready
    check "then both modes are ready again" "$(whole | wc -w)" 4
}

# The colour in the middle of a window, as it is on the screen.
seen() {
    local x y
    read -r x y < <(hyprctl -j clients | jq -r --arg title "$1" '.[] | select(.title == $title) | "\(.at[0] + 150) \(.at[1] + 100)"')
    grim -g "$x,$y 1x1" -t ppm - | tail -c 3 | od -An -tx1 | tr -d ' ' | sed 's/^/#/'
}

open() {
    until_ready
    # Only one of the two windows is in use, and the other would be seen darker than it is.
    mkdir -p ~/.config/mgem
    echo '{"depth": [{"name": "dark", "others": 0}, {"name": "light", "others": 0}]}' > ~/.config/mgem/settings.json; sleep 1
    mgem mode grid
    for version in 3 4; do
        hyprctl eval "hl.exec_cmd('python3 /mgem/tests/made_up_gtk.py $version > /tmp/gtk$version 2>&1')" > /dev/null; sleep 1.5
    done
    for step in dark "theme clay" "theme mono" "theme night" light dark light "theme clay" dark "theme mono" "theme clay" light dark; do
        # shellcheck disable=SC2086
        mgem $step; sleep 0.9
        paper=$(paper "$(chosen gtk-theme)")
        check "GTK 3 and 4 have the paper of the theme after \"$step\"" "$(seen "GTK 3") $(seen "GTK 4")" "$paper $paper"
    done
}

case "${1:-}" in
    script | switch | themes | open) "$1" ;;
    *) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
