#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the categories and collections of the window with the programs, in a real MGEM session:
#   collections.sh new      the window of a new user, who has not asked for the list
#   collections.sh list     what the list shows, the search beside it, and hiding it
#   collections.sh follow   a changed and a damaged settings file, and a window too narrow for the list
#   collections.sh make     making collections, and filling them by dragging and from the menu
#   collections.sh change   renaming, ordering and deleting them
#   collections.sh start    starting all of one, and moving a program to another category
# A session is one on a screen of 1280 x 720 at scale 1, started by "dev session", which gives it
# "point", "click", "drag" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
file=~/.config/mgem/settings.json
own=~/.local/share/applications
# With the list, which is not shown before the person asks for it, unless what is given says otherwise or has a mistake.
settings() { jq -c '{programList: true} + .' <<< "$1" > "$file" 2> /dev/null || echo "$1" > "$file"; sleep 1; }
# What is kept, in one line.
collections() { jq -r '[.collections[]? | "\(.name):\(.programs | join(","))"] | join(" ")' "$file" 2> /dev/null; }
kept() { jq -c ".$1" "$file" 2> /dev/null; }
started() { sleep 0.5; sort /tmp/started 2> /dev/null | paste -sd' '; rm -f /tmp/started; }

program() { # name, categories
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s/bin/note %s\nCategories=%s;\n' "$1" "$HOME" "$1" "$2" \
        > "$own/$1.desktop"
}

# Opens the window, with these settings or those of a new user, and finds where it is.
open() {
    mkdir -p "$own" ~/bin
    printf '#!/usr/bin/sh\necho "$1" >> /tmp/started\n' > ~/bin/note; chmod +x ~/bin/note
    program apple Game; program banana Office; program cherry "Network;WebBrowser"
    sleep 1
    [ $# = 0 ] || settings "$1"
    hyprctl eval "hl.exec_cmd('mgem-programs >> /tmp/programs.log 2>&1')" > /dev/null; sleep 2.5
    read -r X Y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-programs") | "\(.at[0]) \(.at[1])"')
}

# The places in the window: a line of the list by its distance from the top of the window, and an icon by its number
# in the first row, beside the list or without it.
line() { point $((X + 72)) $((Y + $1)); }
icon() { point $((X + 275 + 113 * $1)) $((Y + 149)); }
# The lines, when there are no collections, one or two.
all=120 first=191 second=219
press() { type -k "$1"; }
keys() { local key; for key in "$@"; do type -k "$key"; done; }
# Starts the first program of those that are shown, by the keys of the search.
starts() { point $((X + 300)) $((Y + 77)); click; keys Down Home Return; started; }
menu() { type -M shift -k F10 -m shift; }

finish() {
    check "nothing is wrong in what the window says" \
        "$(grep -E 'TypeError|ReferenceError|ProgramS|ProgramM|ProgramG|FileSearch|FileGrid' /tmp/programs.log | head -3)" ""
}

new() {
    open
    point $((X + 63)) $((Y + 149)); click; press Return
    check "a new user sees the programs alone" "$(started) $(kept programList)" "apple "
    press F9; line 262; click
    check "F9 shows the list, and that is kept" "$(starts) $(kept programList)" "cherry true"
    press Escape; type -M ctrl w -m ctrl; sleep 1
    hyprctl eval "hl.exec_cmd('mgem-programs >> /tmp/programs.log 2>&1')" > /dev/null; sleep 2.5
    line 262; click
    check "it is there in the next window too" "$(starts)" cherry
    finish
}

list() {
    open '{"collections": [{"name": "Work", "programs": ["gone", "cherry", "banana"]}]}'
    # With one collection the categories begin with Internet at 272.
    line 290; click
    check "a category shows its own programs" "$(starts)" cherry
    line 318; click
    check "and another one its own" "$(starts)" banana
    line $first; click
    check "a collection shows what is in it" "$(starts)" banana
    type "apple"; press Return
    check "typing searches all programs" "$(started)" apple
    press Escape
    check "and the choice is shown when the search is emptied" "$(starts)" banana
    line $all; click
    check "all programs" "$(starts)" apple
    line 290; click; type "apple"; press Return
    check "what is typed in the list goes to the search" "$(started)" apple
    press Escape; line $all; click
    press F9; sleep 0.5
    check "F9 hides the list, and that is kept" "$(kept programList)" false
    point $((X + 63)) $((Y + 149)); click; press Return
    check "the programs have its room" "$(started)" apple
    point $((X + 26)) $((Y + 77)); click; sleep 0.5
    check "the button shows it again" "$(kept programList)" true
    line $first; click
    check "and it is there" "$(starts)" banana
    keys Tab Down Down Return Down Home Return
    check "the list has the keyboard after Tab, the arrows choose in it, and Return goes back" "$(started)" cherry
    finish
}

follow() {
    open '{}'
    settings '{"collections": [{"name": "Fresh", "programs": ["cherry"]}]}'
    line $first; click
    check "a collection that another program made is there" "$(starts)" cherry
    settings '{"collections": [{"name": "Fresh", "programs": ["banana"]}]}'
    check "and follows the file" "$(starts)" banana
    settings '{"collections": []}'
    check "one that is gone shows all again" "$(starts)" apple
    settings '{"collections": [{"name": '
    press F9; sleep 0.5
    check "a file with a mistake is left as it is" "$(cat "$file")" '{"collections": [{"name": '
    settings '{}'
    lua() { hyprctl dispatch "hl.dsp.$1" > /dev/null; sleep 1; }
    lua "window.resize({ x = 480, y = 616 })"
    read -r X Y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-programs") | "\(.at[0]) \(.at[1])"')
    point $((X + 63)) $((Y + 149)); click; press Return
    check "a narrow window has no list" "$(started) $(kept programList)" "apple true"
    echo '{}' > "$file"; sleep 1
    press F9; line 262; click
    check "but it can be asked for, which is not kept" "$(starts) $(kept programList)" "cherry null"
    finish
}

make() {
    open '{}'
    line $first; click; sleep 0.5
    type "Work"; press Return; sleep 0.5
    check "the line for a new collection makes one" "$(collections)" "Work:"
    line $all; click
    icon 0; drag $((X + 275)) $((Y + 149)) $((X + 72)) $((Y + first)); sleep 0.5
    check "a program is dragged into it" "$(collections)" "Work:apple"
    # The first collection's line comes where "Add to collection" was, and a second click must not go to it.
    icon 1; click right; sleep 0.5
    point $((X + 489)) $((Y + 205)); double; sleep 0.5; press Escape
    check "a second click does not go to the line that comes" "$(collections)" "Work:apple"
    icon 1; click; menu; keys Down Down Right Down Down Return; sleep 0.5
    check "and put there from its menu" "$(collections)" "Work:apple,banana"
    icon 0; click; menu; keys Down Down Right Down Down Return; sleep 0.5
    check "and taken out by the same line" "$(collections)" "Work:banana"
    icon 2; click right; sleep 0.3; keys Down Down Return End Return; sleep 0.7
    type "Play"; press Return; sleep 0.5
    check "a new one can be made with the program" "$(collections)" "Work:banana Play:cherry"
    line $first; click
    check "and the list shows it" "$(starts)" banana
    line $second; click; icon 0; click; menu; keys Down Down Right Down Down Return; sleep 0.5
    check "a program can be in two" "$(collections)" "Work:banana,cherry Play:cherry"
    line $first; click; icon 0; click; menu; keys Up; sleep 0.3; grim /tmp/remove.png; press Return; sleep 0.5
    check "the last line of its menu takes it out of the one that is shown" "$(collections)" "Work:cherry Play:cherry"
    line $second; click; icon 0; click; press Delete; sleep 0.5
    check "so does Delete, and it stays in the other" "$(collections)" "Work:cherry Play:"
    line $all; click; icon 0; click; press Delete; menu; keys Up; press Escape; press Escape; sleep 0.5
    check "among all programs Delete does nothing" "$(collections)" "Work:cherry Play:"
    finish
}

change() {
    open '{"collections": [{"name": "Work", "programs": ["gone", "banana"]}, {"name": "Play", "programs": ["apple"]}]}'
    line $first; click; keys F2; sleep 0.7
    type "Play"; press Return; sleep 0.7
    check "a name that another has is not taken" "$(collections)" "Work:gone,banana Play:apple"
    type -M ctrl a -m ctrl; type "Office"; press Return; sleep 0.5
    check "F2 renames" "$(collections)" "Office:gone,banana Play:apple"
    check "and it is still shown" "$(starts)" banana
    line $second; click; type -M ctrl -k Up -m ctrl; sleep 0.5
    check "Ctrl and an arrow move it" "$(collections)" "Play:apple Office:gone,banana"
    type -M ctrl -k Delete -m ctrl; sleep 1; press Escape; sleep 0.3
    check "deleting asks, and Escape keeps it" "$(collections)" "Play:apple Office:gone,banana"
    line $first; click right; sleep 0.3; keys Down Down Down Return; sleep 1; press Return; sleep 0.5
    check "and its menu deletes" "$(collections)" "Office:gone,banana"
    check "the programs stay installed" "$(line $all; click; starts)" apple
    check "what is not installed stays in the file" "$(jq -r '.collections[0].programs[0]' "$file")" gone
    program gone Utility; sleep 2; line $first; click; keys Right End Return
    check "and is back when it is installed again" "$(started)" gone
    finish
}

start() {
    local n ids=""
    mkdir -p "$own"
    for n in 1 2 3 4 5 6 7 8 9; do ids+="\"p$n\", "; program "p$n" Utility; done
    open "{\"collections\": [{\"name\": \"Two\", \"programs\": [\"banana\", \"apple\"]},
        {\"name\": \"Nine\", \"programs\": [${ids%, }]}]}"
    line $first; click right; sleep 0.3; keys Down Return
    check "all of a collection are started" "$(started)" "apple banana"
    line $second; click right; sleep 0.3; keys Down Return; sleep 0.7
    check "more than eight only after a question" "$(started)" ""
    press Escape; sleep 0.3
    check "which can be refused" "$(started)" ""
    line $second; click right; sleep 0.3; keys Down Return; sleep 1; press Return
    check "or answered" "$(started)" "p1 p2 p3 p4 p5 p6 p7 p8 p9"
    line $all; click; icon 0; click; menu; keys Down Down Down Right Down Down Down Return; sleep 0.5
    check "a program is put in another category" "$(kept programCategories)" '[{"name":"apple","category":"office"}]'
    menu; keys Down Down Down Right End Return; sleep 0.5
    check "and back in its own" "$(kept programCategories)" "[]"
    finish
}

"$1"
exit "$failed"
