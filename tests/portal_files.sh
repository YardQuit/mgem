#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks what programs get that ask the desktop portal for files or for a place to save one, in a real MGEM session with
# the system's own portal, as screen_tools.sh says. The helpers have to be built. The parts do not depend on each other:
#   portal_files.sh open      one file by mouse and by keys, and types of files
#   portal_files.sh hidden    hidden files, links, what cannot be read, and a path that is typed
#   portal_files.sh several   several files, by mouse and by keys
#   portal_files.sh pages     a page down and up, among the files and the places
#   portal_files.sh folder    a folder, and one for several files that a program saves
#   portal_files.sh save      a new file, a name that is typed, and more choices
#   portal_files.sh where     a new file in another folder, by mouse, by its path and in a folder that is made for it
#   portal_files.sh told      what the window says of links and hidden files, and that its own words stay its own
#   portal_files.sh replace   a file that is there already, also a hidden one and a link
#   portal_files.sh typing    a person who types while a program asks
#   portal_files.sh onward    a person who types on when the window takes keys
#   portal_files.sh clicking  a person who clicks, or holds a key down
#   portal_files.sh slowly 1|3  a person who clicks each so many seconds and a third where the button comes up
#   portal_files.sh twice     one who clicks twice each three seconds where the files come up
#   portal_files.sh held      a button that is held down since before the window came
#   portal_files.sh behind    a window with another one over it, also of its own kind and a question for a password
#   portal_files.sh moved     the question before replacing under a pointer that is not moved, and by keys
#   portal_files.sh beside    a person who clicks slowly where the button shows beside another window
#   portal_files.sh follows   a window that gets the keyboard by the pointer
#   portal_files.sh turned    a link that is turned to something else after the window has said where it leads
#   portal_files.sh turnedfolders  the same of folders
#   portal_files.sh linked    what the window says of a folder that is reached through a link
#   portal_files.sh linkedways  other ways into such a folder, and a home folder that is reached through one
#   portal_files.sh after     a click right after a question of the window's own
#   portal_files.sh ends      closing, a request that is taken back, and a program that goes away
#   portal_files.sh faults    the end of the portal and of its part, and a window that is killed or hangs
#   portal_files.sh locked    the lock screen
#   portal_files.sh hostile   names, patterns and folders that are meant to do harm
#   portal_files.sh slow      a drive that takes its time, and a folder with very many files
#   portal_files.sh many      several windows at once, and a program that asks too often
#   portal_files.sh kept      the folder and the size of last time
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/screen_tools.sh"
asker="$(cd "$(dirname "$0")" && pwd)/made_up_chooser.py"
part=org.freedesktop.impl.portal.desktop.mgem.files
[ -x /usr/libexec/mgem-files-portal ] || { echo "FAIL mgem-files-portal is not built"; exit 1; }
first=org.mgem.MadeUp.One second=org.mgem.MadeUp.Two
there=~/Documents
mkdir -p "$there"/{Invoices,Letters} ~/Downloads ~/Pictures ~/.local/share/applications
for id in $first $second; do
    printf '[Desktop Entry]\nType=Application\nName=Made up\nExec=true\n' > ~/.local/share/applications/$id.desktop
done
for file in a.pdf b.png c.txt d.jpg; do echo "$file" > "$there/$file"; done

ask() { # ask OpenFile|SaveFile|SaveFiles [NAME=VALUE...]
    timeout 90 python3 -I "$asker" "$1" app=$first title=Asked "current_folder=$there" "${@:2}" > /tmp/answer 2>&1 & asking=$!
}
answer() { tail --pid="$asking" -f /dev/null; cat /tmp/answer; }
# The number of the last answer and the paths in it, without the folder for documents.
given() {
    answer | python3 -Ic 'import json, sys
line = sys.stdin.read()
number, _, rest = line.partition(" ")
try:
    print(number, *(one.removeprefix("file://").removeprefix(sys.argv[1] + "/") for one in json.loads(rest)["uris"]))
except (ValueError, KeyError):
    print(line.strip())' "$there" | sed 's/ *$//'
}
# What else came with it, by name.
with() { answer | cut -d' ' -f2- | jq -c ".$1"; }
none() { cat /tmp/answer; }
chooser() { windows mgem-chooser; }
running() {
    local process
    for process in /proc/[0-9]*; do
        [ "$(readlink "$process/exe")" != "/usr/libexec/$1" ] || echo "${process#/proc/}"
    done
}
comes() { wait_for 1 chooser; sleep 0.5; }
# Waits until the window takes keys and buttons, as the hands were still since it came.
ready() { comes; sleep 1.4; }
gone() { wait_for 0 chooser; }
# The last window of the portal as "x y width height".
place() {
    hyprctl -j clients | jq -r '[.[] | select(.class == "mgem-chooser")] | min_by(.focusHistoryID) | (.at + .size) | join(" ")'
}
# Clicks the button at the right of the window, or the one beside it, which is Cancel in the window for files.
press() { # press right|left
    local x y width height from=64
    [ "$1" = right ] || from=150
    read -r x y width height < <(place)
    lead $((x + width - from)) $((y + height - 33))
    click
}
# Where the button at the right of the usual window is, and a click that nothing waits after.
button="946 601"
fast() { WAYLAND_DISPLAY=wayland-0 wlrctl pointer click left; }
slowly() { for _ in $(seq "$2"); do fast; sleep "$1"; done; } # slowly SECONDS COUNT
# Leaves all windows that are open.
leave() { while [ "$(chooser)" != 0 ]; do type -k Escape; sleep 0.3; done; wait "$asking" 2> /dev/null; }
# Leaves the only one.
shut() { type -k Escape; answer > /dev/null; gone; }
# Another window over most of the last one, which leaves the button to be seen.
cover() {
    window cover "#806020" 200 60 700 640 -o hide_window_decorations=yes
}
uncover() { kill "$(hyprctl -j clients | jq '.[] | select(.title == "cover") | .pid')"; sleep 0.5; }
row() { # row NUMBER: points at a file or folder, the first of which is 0
    local x y width height
    read -r x y width height < <(place)
    lead $((x + 300)) $((y + 134 + 30 * $1))
}
# Answers by the keys, as one does who has clicked nothing: Return goes to the button, and Space a second later presses it.
by_keys() { type -k Return; sleep 1.2; type -k space; }
picture() { grim "/mgem/.project/tools/check/tmp-chooser-$1.png" 2> /dev/null; }
title() { hyprctl -j activewindow | jq -r .title; }

# Whether anything stands at the left of the buttons of the last window.
said() {
    local x y width height
    read -r x y width height < <(place)
    grim -g "$((x + 10)),$((y + height - 48)) 300x30" -t ppm - \
        | python3 -Ic 'import sys; d = sys.stdin.buffer.read()[-27000:]; print(len({d[i:i + 3] for i in range(0, 27000, 3)}) > 1)'
}
# How that looks, in black and white, as a colour can differ by one from picture to picture.
line() {
    local x y width height
    read -r x y width height < <(place)
    grim -g "$((x + 10)),$((y + height - 52)) 500x40" -t ppm - \
        | python3 -Ic 'import hashlib, sys; d = sys.stdin.buffer.read()[-60000:]; print(hashlib.sha256(bytes(one > 128 for one in d)).hexdigest())'
}
# Makes what a link can be turned to.
turnable() { mkdir ~/.keys; echo k > ~/.keys/id_rsa; }
turn() { ln -sfn "$1" "$there/link"; sleep 2.5; } # turn PATH: what the link leads to from now on

point 1270 710; sleep 0.3
case "${1:-}" in
open)
    ask OpenFile; ready; picture open
    check "nothing is chosen at first" "$(type -k Return; sleep 1.2; type -k Return; sleep 0.3; none; chooser)" 1
    row 2; double
    check "a file that is clicked twice" "$(given)" "0 a.pdf"
    ask OpenFile; ready; row 4; click; press right
    check "one that is clicked, and the button" "$(given)" "0 c.txt"
    ask OpenFile 'filters=[["Pictures",[[1,"image/*"]]],["Texts",[[0,"*.[tT][xX][tT]"]]]]' \
        'current_filter=["Texts",[[0,"*.[tT][xX][tT]"]]]'; ready; picture types
    type -k End; by_keys
    check "the type to begin with leaves the others out" "$(given)" "0 c.txt"
    check "and is told" "$(with current_filter)" '["Texts",[[0,"*.[tT][xX][tT]"]]]'
    # Tab goes from the files to the types. The last is that of all files.
    ask OpenFile 'filters=[["Pictures",[[1,"image/*"]]]]'; ready; type -k Tab -k space; sleep 0.4; picture menu
    type -k End -k Return; sleep 0.4; type -M shift -k Tab -m shift -k End; by_keys
    check "a file of no type that was asked for, and no type is told" "$(given) $(with current_filter)" "0 d.jpg null" ;;
hidden)
    echo h > "$there/.hidden"; ln -s c.txt "$there/link"; ln -s nowhere "$there/lost"; echo n > "$there/mine"; chmod 0 "$there/mine"
    ask OpenFile; ready; type .hid; by_keys; sleep 0.3
    check "a hidden one is not there" "$(none; chooser)" 1
    type -M ctrl h -m ctrl; sleep 0.8; type .hid; by_keys
    check "until it is asked for" "$(given)" "0 .hidden"
    ask OpenFile; ready; type lost; by_keys; sleep 0.3; picture lost
    check "a link that leads nowhere is refused" "$(none; chooser)" 1
    type mine; by_keys; sleep 0.3
    check "and a file that cannot be read" "$(none; chooser)" 1
    type link; by_keys
    check "of a link the file it leads to is given" "$(given)" "0 c.txt"
    ask OpenFile; ready; type -M ctrl l -m ctrl; type "../Documents/./b.png"; by_keys
    check "a path that is typed" "$(given)" "0 b.png"
    ask OpenFile; ready; type -M ctrl l -m ctrl; type "nothing"; by_keys; sleep 0.3; picture typed
    check "but not one that is not there" "$(none; chooser)" 1
    row 4; click; press right
    check "a file that is clicked after that is the one that is meant" "$(given)" "0 c.txt"
    ask OpenFile; ready; type -k Escape
    check "Escape is the answer that it was not wanted" "$(given)" 1 ;;
several)
    ask OpenFile multiple=true; ready
    type -k End; type -M shift -k Up -m shift; picture several; by_keys
    check "several with Shift" "$(given)" "0 c.txt d.jpg"
    ask OpenFile multiple=true; ready
    type -k Home; type -M ctrl -k Down -k Down -k space -k Down -k Down -m ctrl; type -k space; sleep 0.2; picture wandered
    by_keys
    check "with Ctrl and Space, beside a folder that does not count" "$(given)" "0 a.pdf c.txt"
    ask OpenFile multiple=true; ready; row 3; click; row 5
    WAYLAND_DISPLAY=wayland-1 wtype -M ctrl -s 900 -m ctrl & sleep 0.2; click; wait $!
    press right
    check "and with the mouse" "$(given)" "0 b.png d.jpg"
    ask OpenFile; ready; type -M ctrl a -m ctrl; type -k End; type -M shift -k Up -m shift; by_keys
    check "one where one is asked for" "$(given)" "0 c.txt"
    # Longer than one that hangs would be left alone.
    ask OpenFile; ready; sleep 34; row 2; double
    check "and one after a long thought" "$(given)" "0 a.pdf" ;;
pages)
    # Super+V and Super+Shift+V send these keys, which pagekeys.sh checks.
    down() { type -k Next; sleep 0.3; }
    up() { type -k Prior; sleep 0.3; }
    many=~/many; mkdir "$many"; touch "$many"/p{01..40}
    ask OpenFile "current_folder=$many"; ready; type -k Home; down; picture pages; by_keys
    check "Page Down goes a page down among the files" "$(given)" "0 $many/p11"
    ask OpenFile "current_folder=$many"; ready; type -k Home; down; down; up; by_keys
    check "and Page Up a page up" "$(given)" "0 $many/p11"
    ask OpenFile "current_folder=$many"; ready; type -k Home -k Return; down; sleep 1.2; type -k space; sleep 0.3
    check "after it Space does not answer for another file" "$(none; chooser)" 1
    type -k Escape; answer > /dev/null; gone
    # The places are before the files. What is shown in the end is what the button gives.
    ask OpenFile directory=true; ready; type -M shift -k Tab -m shift; down; type -k Return; sleep 1; picture places; press right
    check "Page Down goes to the last of the places" "$(given)" "0 /"
    ask OpenFile directory=true; ready; type -M shift -k Tab -m shift; down; up; type -k Return; sleep 1; press right
    check "and Page Up to the first" "$(given)" "0 $HOME"
    # Documents is the one that is shown, and Desktop and Downloads are beside it.
    for keys in k:Desktop j:Downloads D:Desktop; do
        ask OpenFile directory=true; ready; type -M shift -k Tab -m shift; type "${keys%:*}" -k Return; sleep 1; press right
        check "${keys%:*} goes to ${keys#*:} among the places" "$(given)" "0 $HOME/${keys#*:}"
    done ;;
folder)
    ask OpenFile directory=true; ready; picture folder; by_keys; sleep 0.3
    check "Return gives no folder while none is chosen" "$(none; chooser)" 1
    press right
    check "the button gives the one that is shown" "$(given)" "0 $there"
    ask OpenFile directory=true; ready; type Let; press right
    check "and so is one in it" "$(given)" "0 Letters"
    ask OpenFile directory=true; ready; type -M ctrl l -m ctrl; type "a.pdf"; by_keys; sleep 0.3; picture no-folder
    check "but no file, also when its path is typed" "$(none; chooser)" 1
    type -k Escape; answer > /dev/null; gone
    echo old > "$there/Letters/one.pdf"; echo old > "$there/Letters/one (2).pdf"
    ask SaveFiles 'files=["one.pdf", "two", "two", "th\nree.tar.gz"]'; ready; picture into; type Let; press right
    check "files for a folder get names that are free" "$(given)" \
        "0 Letters/one%20%283%29.pdf Letters/two Letters/two%20%282%29 Letters/th%20ree.tar.gz"
    check "and nothing is written" "$(ls "$there/Letters" | wc -l)" 2
    chmod 500 "$there/Invoices"
    ask SaveFiles 'files=["one.pdf"]'; ready; type Inv; press right; sleep 0.5; picture closed
    check "not in a folder where nothing can be written" "$(none; chooser)" 1
    type -k Escape; check "which can be left" "$(given)" 1 ;;
save)
    ask SaveFile current_name=new.pdf 'choices=[["place","Keep the location",[],"true"],["as","Quality",[["a","High"],["b","Low"],["c","None"]],"b"],["two","Of two",[["x","X"],["y","Y"]],"y"]]'
    ready; picture choices; by_keys
    check "the name that the program wants" "$(given)" "0 new.pdf"
    check "with the choices as they were" "$(with choices)" '[["place","true"],["as","b"],["two","y"]]'
    ask SaveFile current_name=new.pdf 'choices=[["place","Keep the location",[],"true"],["as","Quality",[["a","High"],["b","Low"],["c","None"]],"b"]]'
    ready; type -k Tab -k Tab -k space -k Tab -k space; sleep 0.4; type -k End -k Return; sleep 0.4
    type -k Tab -k Tab; by_keys
    check "and as they were changed" "$(given) $(with choices)" '0 new.pdf [["place","false"],["as","c"]]'
    ask SaveFile current_name=new.pdf; ready; type "other"; by_keys
    check "a name that is typed takes the place of the stem" "$(given)" "0 other.pdf" ;;
where)
    ask SaveFile current_name=new.pdf; ready; row 1; double; sleep 0.7; press right
    check "in another folder" "$(given)" "0 Letters/new.pdf"
    ask SaveFile current_name=new.pdf; ready; type -M ctrl a -m ctrl; type "Letters"; by_keys; sleep 0.8
    check "the name of a folder goes into it" "$(none; chooser)" 1
    type -M ctrl a -m ctrl; type "~/x y"; by_keys
    check "and a path from the home folder" "$(given)" "0 $HOME/x%20y"
    ask SaveFile current_name=new.pdf; ready; type -M ctrl a -m ctrl; type "no/such"; by_keys; sleep 0.3
    check "not in a folder that is not there" "$(none; chooser)" 1
    type -M ctrl -M shift n -m shift -m ctrl; sleep 1; picture new-folder
    type "Made" -k Return; sleep 1.8
    check "a new folder is made" "$([ -d "$there/Made" ] && echo made) $(title)" "made Save as"
    type -M ctrl a -m ctrl; type "in.pdf"; press right
    check "and gone into" "$(given)" "0 Made/in.pdf"
    check "nothing was written by any of it" "$(find "$there" ~/Downloads -newer "$asker" -name '*.pdf' | wc -l)" 1
    ask SaveFile "current_file=$there/c.txt" current_name=wrong; ready; press right; sleep 1
    check "a file that is there already begins where it is" "$(title)" "Replace the file?" ;;
told)
    # How the button at the right looks, in black and white too.
    button() {
        local x y width height
        read -r x y width height < <(place)
        grim -g "$((x + width - 220)),$((y + height - 50)) 200x36" -t ppm - \
            | python3 -Ic 'import hashlib, sys; d = sys.stdin.buffer.read()[-21600:]; print(hashlib.sha256(bytes(one > 128 for one in d)).hexdigest())'
    }
    mkdir ~/.keys; echo k > ~/.keys/id_rsa; ln -s ~/.keys/id_rsa "$there/link"
    ask OpenFile; ready; type a.pdf; sleep 0.4; check "nothing is said of a file" "$(said)" False
    type -k Home; sleep 1.2; type link; sleep 0.6; picture link; check "but where a link leads" "$(said)" True
    type -k Escape; answer > /dev/null; gone
    ask SaveFile current_name=new; ready; check "nothing is said of a name" "$(said)" False; type -k Escape; answer > /dev/null; gone
    ask SaveFile current_name=.zshenv; ready; picture dotted
    check "but that a file will be hidden" "$(said)" True; type -k Escape; answer > /dev/null; gone
    ask SaveFiles 'files=["a.jpg","b.jpg","c.jpg","d.jpg","e.jpg","f.jpg",".bash_profile"]'; ready; picture hiding
    type -k Escape; answer > /dev/null; gone
    for asked in "SaveFile current_name=new" OpenFile "OpenFile directory=true" 'SaveFiles files=["a"]'; do
        more='choices=[["a","MGEM: press Close to go on.",[],"true"]]'
        ask $asked "$more"; ready; own=$(button); type -k Escape; answer > /dev/null; gone
        ask $asked "$more" accept_label=Close; ready; picture words
        check "$asked: the word on the button is the window's" "$(button)" "$own"; type -k Escape; answer > /dev/null; gone
    done
    # A quote in a name would end what stands in quotes, so the question looks as it does with a single one.
    asks() {
        ask SaveFile "current_name=$1"; ready; press right; sleep 1.2; picture quotes
        read -r x y width height < <(place)
        grim -g "$((x + 10)),$((y + 10)) $((width - 20))x$((height - 20))" -t ppm - \
            | python3 -Ic 'import hashlib, sys; d = sys.stdin.buffer.read()[20:]
print(hashlib.sha256(bytes(one > 128 for one in d)).hexdigest())'
        type -k Return -k Escape; answer > /dev/null; gone
    }
    for name in "q' x" 'q" x' 'q z'; do echo q > "$there/$name"; done
    single=$(asks "q' x")
    check "a quote in the name of a file that is there" "$(asks 'q" x')" "$single"
    check "but another name looks different" "$([ "$(asks 'q z')" != "$single" ] && echo yes)" yes
    # A folder whose own name is no text can have files all the same.
    mkdir "$(printf '%s/bad\xff' ~)"
    ask SaveFile current_name=x "current_folder=$HOME"; ready; type -M shift -k Tab -m shift; type bad -k Return; sleep 1; press right
    check "a file in a folder whose name is no text" "$(given)" "0 $HOME/bad%FF/x"
    ask SaveFiles 'files=["one.pdf"]' "current_folder=$HOME"; ready; type bad; press right
    check "and several" "$(given)" "0 $HOME/bad%FF/one.pdf" ;;
replace)
    ask SaveFile current_name=a.pdf; ready; press right; sleep 1; picture replace
    check "one that is there is asked about" "$(title) $(none)" "Replace the file? "
    type -k Return; sleep 0.3
    check "and Return cancels that" "$(title) $(none)" "Save as "
    fast; sleep 1.5; check "after which a second has to pass" "$(title) $(none)" "Save as "
    press right; sleep 1.3; type -k Escape; sleep 1.6
    check "as Escape does" "$(title) $(none)" "Save as "
    press right; sleep 1.3; press left; sleep 1.6
    check "and the button" "$(title) $(none)" "Save as "
    press right; sleep 1.3; press right
    check "Replace gives it" "$(given) $(cat "$there/a.pdf")" "0 a.pdf a.pdf"
    echo h > "$there/.secret"; ln -s c.txt "$there/link"; ln -s nowhere "$there/lost"
    for name in .secret link lost; do
        ask SaveFile; ready; type "$name"; press right; sleep 1; picture "replace-$name"
        check "$name is asked about too, where nothing shows it" "$(title) $(none)" "Replace the file? "
        type -k Return -k Escape; answer > /dev/null; gone
    done
    ask SaveFile 'filters=[["PDF",[[0,"*.pdf"]]]]' current_name=c.txt; ready; press right; sleep 1
    check "and one that the type leaves out" "$(title) $(none)" "Replace the file? "
    type -k Return -k Escape; answer > /dev/null; gone
    ask SaveFile current_name=x; ready; row 2; double; sleep 1
    check "and one that is clicked twice" "$(title) $(none)" "Replace the file? "
    type -k Return -k Escape; answer > /dev/null; gone ;;
typing)
    # Three who type, one after the other: in a hurry, with pauses for thought, and commands in a terminal.
    for asked in OpenFile "SaveFile current_name=a.pdf" "SaveFile current_name=new"; do
        for hand in "-d 90 a.pdf -k Return b c -k Return" "-d 60 new -s 1500 -k Return -s 400 a.pdf -k Return -s 1300 b" \
            "-k Return -s 1300 a -k BackSpace -s 1300 -k Return -s 1300 -k Up -s 1300"; do
            (sleep 0.3; for _ in 1 2; do wtype $hand; done) & typist=$!
            ask $asked; comes; wait "$typist"; sleep 0.3
            check "$asked and $hand" "$(none) $(chooser)" " 1"
            type -k Escape; type -k Escape; answer > /dev/null; gone
        done
    done ;;
onward)
    # Who types on when the window takes keys already: Return again and again, as where a command does not answer, the
    # last command once more, and words.
    for asked in OpenFile "SaveFile current_name=a.pdf" "SaveFile current_name=new"; do
        for hand in "-k Return -s 1300 -k Return -s 1300 -k Return -k Return" \
            "-k Up -k Return -s 1300 -k Return -s 1300 -k Up -k Return -s 1300 -k Return" \
            "-d 90 a.pdf -k Return -s 1300 -d 90 b -k space c -k space -k Return -s 1300 -k Return"; do
            ask $asked; ready; wtype $hand; sleep 0.3
            check "$asked and $hand" "$(none) $(chooser)" " 1"
            type -k Escape; answer > /dev/null; gone
        done
    done ;;
clicking)
    point 640 400
    (while :; do double; done) & clicker=$!
    for asked in OpenFile "SaveFile current_name=new" "OpenFile directory=true"; do
        ask $asked; comes; sleep 3; picture disturbed
        check "$asked gives nothing to who clicks" "$(none) $(chooser)" " 1"
        type -k Escape; answer > /dev/null; gone
    done
    kill "$clicker"; wait "$clicker" 2> /dev/null
    wtype -P Return -s 3500 -p Return -s 200 -k Return & holding=$!
    sleep 0.5; ask SaveFile current_name=new; comes; wait "$holding"; sleep 0.3
    check "nor to a key that was held all the while" "$(none) $(chooser)" " 1"
    sleep 1.2; type -k Left -k Return -k space; sleep 0.3
    check "nor to Space right after Return" "$(none) $(chooser)" " 1"
    sleep 1.2; type -k x -k space; sleep 0.3
    check "nor to one after another key" "$(none) $(chooser)" " 1"
    sleep 1.2; type -k Left; wtype -P space -s 2500 -p space; sleep 0.3
    check "nor to one that is held" "$(none) $(chooser)" " 1"
    sleep 1.2; type -k space
    check "but to one after a rest" "$(given)" "0 new"
    ask SaveFile current_name=a.pdf; ready; by_keys; sleep 1
    check "a file that is there is asked about" "$(title)" "Replace the file?"
    wtype -d 90 "yes " -k Return; sleep 0.5
    check "and who types on does not replace it" "$(none) $(title)" " Save as" ;;
slowly)
    for asked in "OpenFile directory=true" "SaveFile current_name=.zshenv"; do
        for try in 1 2 3; do
            point $button
            slowly "$2.3" $((7 - $2)) & clicker=$!
            sleep 0.7; ask $asked "current_folder=$HOME"
            wait "$clicker"; sleep 0.5; picture "slowly-$2"
            check "$asked, clicks each $2.3 s, try $try" "$(none) $(chooser)" " 1"; leave
        done
    done ;;
twice)
    mkdir ~/.keys; echo k > ~/.keys/id_rsa
    for try in 1 2 3; do
        point 640 248
        (for _ in 1 2 3; do double; sleep 2.5; done) & clicker=$!
        sleep 0.7; ask OpenFile "current_folder=$HOME/.keys"
        wait "$clicker"; sleep 0.5
        check "double clicks each three seconds, try $try" "$(none) $(chooser)" " 1"; leave
    done
    ask OpenFile "current_folder=$HOME/.keys"; ready; row 0; double
    check "but one after the pointer was moved" "$(given)" "0 $HOME/.keys/id_rsa" ;;
held)
    for try in 1 2 3; do
        point $button
        (WAYLAND_DISPLAY=wayland-0 hold 0 0 4500; fast; sleep 1.2; fast) & clicker=$!
        sleep 0.5; ask OpenFile directory=true
        wait "$clicker"; sleep 0.5
        check "a button that is let go, and clicks after it, try $try" "$(none) $(chooser)" " 1"; leave
    done ;;
behind)
    for try in 1 2 3; do
        ask OpenFile directory=true; ready; cover; lead $button; fast; sleep 0.4; fast; sleep 0.6
        check "the first click only brings the window to the front, and the next comes too soon, try $try" \
            "$(none) $(title)" " Choose a folder"
        [ "$try" = 1 ] || { leave; uncover; }
    done
    sleep 1; ask OpenFile directory=true; ready; cover; lead $button; fast; sleep 1.5; lead $button; fast
    check "after a second and a move one counts" "$(given)" "0 $there"; gone; uncover
    # By keys: what was clicked before the other window came does not make Return enough.
    ask SaveFile current_name=new; ready; row 9; click; cover
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ window = "class:mgem-chooser" }))' > /dev/null; sleep 1.5; type -k Return; sleep 0.3
    check "nor is Return enough any longer" "$(none) $(chooser)" " 1"; leave; uncover
    # Two windows lie exactly on each other.
    ask OpenFile directory=true; wait_for 1 chooser; lower=$asking
    timeout 90 python3 -I "$asker" OpenFile app=$first directory=true "current_folder=$HOME" > /tmp/upper 2>&1 & upper=$!
    wait_for 2 chooser; sleep 1.5; lead $button; fast; sleep 0.5; fast; sleep 1.5; fast; sleep 0.5
    wait "$upper"; check "clicks on the upper of two do not answer the lower" "$(cut -c1 /tmp/upper) $(none) $(chooser)" "0  1"
    asking=$lower; leave
    ask OpenFile directory=true; comes; question; sleep 2; point $button
    kill "$question"; wait_for 0 layer mgem-password; fast; sleep 0.5
    check "a click right after a question for a password" "$(none) $(chooser)" " 1"; leave
    ask SaveFile current_name=a.pdf; ready; press right; sleep 1.3
    read -r x y width height < <(place); window beside "#204060" 20 60 200 200 -o hide_window_decorations=yes
    lead $((x + width - 64)) $((y + height - 33)); fast; sleep 0.4; fast; sleep 0.5
    check "the question before replacing is no other" "$(none) $(title)" " Move the pointer first" ;;
moved)
    ask SaveFile current_name=a.pdf; ready; press right; sleep 1.3
    read -r x y width height < <(place); type -k Return; sleep 1.6
    point $((x + width - 64)) $((y + height - 33)); by_keys; sleep 1.5; fast; sleep 0.4; picture still
    check "a click where the pointer lay already" "$(none) $(title)" " Move the pointer first"
    press right; check "counts once it was moved" "$(given)" "0 a.pdf"
    ask SaveFile current_name=a.pdf; ready; point 1270 710; by_keys; sleep 1.5; type -k Tab -k Tab; sleep 0.3; type -k space
    check "and the keys do without" "$(given)" "0 a.pdf"
    # Its own menus are no other window.
    ask OpenFile 'filters=[["Pictures",[[1,"image/*"]]],["PDF",[[0,"*.pdf"]]]]'; ready; row 5; click; type -k Tab -k space; sleep 0.5
    type -k End -k Up -k Return; sleep 0.4; type -M shift -k Tab -m shift -k End -k Return
    check "after a menu of its own all goes on" "$(given)" "0 a.pdf" ;;
beside)
    # Who clicks slowly in a window beside which the button lies has not seen what it gives.
    ask OpenFile directory=true "current_folder=$HOME"; ready; cover; lead $button; slowly 1.5 4
    check "slow clicks beside another window do not give the home folder" "$(none) $(chooser)" " 1"; leave; uncover
    echo b > ~/.bashrc
    ask SaveFile current_name=.bashrc "current_folder=$HOME"; ready; press right; sleep 1.3
    read -r x y width height < <(place); window beside "#204060" 20 60 200 200 -o hide_window_decorations=yes
    lead $((x + width - 64)) $((y + height - 33)); slowly 1.5 4
    check "nor do they replace a file" "$(none) $(chooser)" " 2" ;;
follows)
    # Where the keyboard goes to the window under the pointer, the way in is enough, as nobody clicks it to the front.
    mkdir -p ~/.config/mgem; echo '{"clickFocus": false}' > ~/.config/mgem/settings.json
    other() { point 300 690; hyprctl eval 'hl.dispatch(hl.dsp.focus({ window = "title:^one$" }))' > /dev/null; sleep 0.5; }
    one
    for try in 1 2 3; do
        ask OpenFile directory=true; ready; other; check "another window has the keyboard, try $try" "$(title)" one
        point 1040 601; walk 978 601 2 0.04; sleep 1.5; fast; sleep 0.5
        check "a click after the way in from the right, try $try" "$(none)" "0 {\"uris\": [\"file://$there\"]}"; leave
        ask SaveFile current_name=a.pdf; ready; press right; sleep 1.3; read -r x y width height < <(place)
        other
        point $((x + width + 30)) $((y + height - 33)); walk $((x + width - 32)) $((y + height - 33)) 2 0.04
        sleep 1.5; fast; sleep 0.5
        check "and one at the question before replacing, try $try" "$(none)" "0 {\"uris\": [\"file://$there/a.pdf\"]}"; leave
    done ;;
turned)
    turnable
    turn c.txt; ask OpenFile; ready; type link; sleep 0.6
    turn ~/.keys/id_rsa; press right; sleep 0.3; fast; sleep 0.5; picture turned
    check "a link that was turned is not given, nor by a second click" "$(none) $(chooser)" " 1"
    sleep 1.2; press right; check "but after it was said where it leads" "$(given)" "0 $HOME/.keys/id_rsa"
    turn c.txt; ask OpenFile; ready; type -M ctrl l -m ctrl; type link; by_keys; sleep 0.5; picture typed-link
    check "nor is one that is typed, before that is said" "$(none) $(chooser)" " 1"
    sleep 1.2; press right; check "and then it is" "$(given)" "0 c.txt"
    ask OpenFile multiple=true; ready; type -M ctrl a -m ctrl; sleep 0.6
    turn ~/.keys/id_rsa; press right; sleep 0.5; picture turned-several
    check "nor one of several" "$(none) $(chooser)" " 1"; leave
    ask OpenFile; ready; type a.pdf; sleep 0.6
    ln -sfn ~/.keys/id_rsa "$there/a.pdf"; press right; sleep 0.5
    check "nor a file that became a link" "$(none) $(chooser)" " 1"; leave
    turn c.txt; ask SaveFile current_name=link; ready; press right; sleep 1.3
    turn ~/.keys/id_rsa; press right; sleep 1.3; picture turned-replace
    check "before one is replaced it is asked about again" "$(none) $(title)" " Replace the file?"
    press right; check "and what it says then is given" "$(given)" "0 $HOME/.keys/id_rsa"
    leave ;;
turnedfolders)
    turnable
    turn Letters; ask OpenFile directory=true; ready; type link; sleep 0.6; turn ~/.keys; press right; sleep 0.5
    check "nor is a folder" "$(none) $(chooser)" " 1"; leave
    turn Letters; ask SaveFiles 'files=["one"]'; ready; type link; sleep 0.6; turn ~/.keys; press right; sleep 0.5
    check "nor is anything put into one" "$(none) $(chooser)" " 1"; leave
    turn Letters; ask SaveFile current_name=id "current_folder=$there/link"; ready; turn ~/.keys; press right; sleep 0.5
    check "nor saved in one" "$(none) $(chooser)" " 1" ;;
linked)
    mkdir -p ~/.config/autostart; ln -s ~/.config/autostart "$there/notes"; ln -s /home "$there/work"; ln -s ~ "$there/me"
    same() { [ "$1" = "$2" ] && echo same || echo other; }
    ask OpenFile directory=true; ready; type notes; sleep 0.5; notes=$(line)
    type -k Home; sleep 1.2; type me; sleep 0.5; home=$(line); shut
    ask SaveFile current_name=notes.desktop "current_folder=$there/notes"; ready; picture linked-save
    check "where a linked folder leads is said when something is saved there" "$(same "$(line)" "$notes")" same
    type -k Return; sleep 0.3; picture linked-armed; armed=$(line); shut
    ask OpenFile directory=true "current_folder=$there/work/dev"; ready; picture linked-below
    check "and of a folder below a linked one" "$(same "$(line)" "$home")" same; shut
    ask SaveFile current_name=new; ready; type -k Return; sleep 0.3
    check "also while it waits for Space" "$(same "$(line)" "$armed")" other; shut
    ask SaveFile current_name=.x; ready; dot=$(line); shut
    ask SaveFile current_name=.x "current_folder=$there/notes"; ready; picture linked-dot; both=$(line)
    check "a name with a dot does not hide it" "$(same "$both" "$dot")" other
    check "nor the other way round" "$(same "$both" "$notes")" other; shut
    ask OpenFile multiple=true "current_folder=$there/work/dev/Documents"; ready; picture linked-open
    check "it is said where files are opened" "$(said)" True
    type -M ctrl a -m ctrl; sleep 0.5; picture linked-several; several=$(line); shut
    ask OpenFile multiple=true; ready; check "but not of a folder that is none" "$(said)" False
    type -M ctrl a -m ctrl; sleep 0.5; check "and of several" "$(same "$(line)" "$several")" other; shut
    # Of two links the harmless one comes first, and what the other leads to has another name.
    mkdir ~/.keys; echo k > ~/.keys/id_rsa; echo k > ~/.keys/other
    ln -s c.txt "$there/aa"; lines=()
    for key in id_rsa other; do
        ln -sfn ~/.keys/$key "$there/bb"
        ask OpenFile multiple=true; ready; type -M ctrl a -m ctrl; sleep 0.8; picture "linked-outward-$key"; lines+=("$(line)"); shut
    done
    check "of several links one that leads out of the folder is named" "$(same "${lines[@]}")" other
    long=$HOME/$(printf 'a%.0s' $(seq 180))/$(printf 'b%.0s' $(seq 180)); mkdir -p "$long"; lines=()
    for key in id_rsa other; do
        echo k > "$long/$key"; ln -sfn "$long/$key" "$there/aa"
        ask OpenFile; ready; type aa; sleep 0.8; picture "linked-long-$key"; lines+=("$(line)"); shut
    done
    check "a long way is cut so that the name of the file is seen" "$(same "${lines[@]}")" other ;;
linkedways)
    mkdir -p ~/.config/autostart; ln -s ~/.config/autostart "$there/notes"; turnable; ln -s ~/.keys/id_rsa "$there/link"
    ask SaveFile current_name=x; ready; type -M ctrl a -m ctrl; type notes/x; press right; sleep 0.5; picture linked-typed
    check "a name with a linked folder in it is not saved before that is said" "$(none) $(chooser)" " 1"
    sleep 1.2; press right; check "and then it is" "$(given)" "0 notes/x"
    ask OpenFile; ready; row 7; double; sleep 0.5; picture linked-double
    check "two quick clicks do not open a link, as nobody could read where it leads" "$(none) $(chooser)" " 1"
    sleep 1.2; press right; check "and another answer does" "$(given)" "0 $HOME/.keys/id_rsa"
    echo n > ~/.config/autostart/n.txt; ask OpenFile "current_folder=$there/notes"; ready; row 0; double
    check "in a folder of which it was said they do" "$(given)" "0 notes/n.txt"
    ask SaveFile current_name=n.txt "current_folder=$there/notes"; ready; press right; sleep 1.2; picture linked-replace
    check "a file in it is asked about before it is replaced" "$(title) $(none)" "Replace the file? "
    type -k Return; sleep 0.5; shut
    # A place at the side can be a link too, by the wish of the person or not.
    rmdir ~/Downloads; ln -s ~/.config/autostart ~/Downloads
    ask SaveFile current_name=x; ready; read -r x y width height < <(place); lead $((x + 90)) $((y + 211)); click; sleep 0.5
    picture linked-side; check "a place at the side that is a link is told of" "$(said)" True; shut
    # As where /home is a link to /var/home.
    ln -s /home /tmp/way; way=/tmp/way/${HOME##*/}
    dbus-update-activation-environment "HOME=$way"; kill $(running mgem-files-portal) 2> /dev/null; sleep 1
    ask SaveFile current_name=x "current_folder=$way/Documents"; ready; picture linked-home
    check "nothing is said of a home folder that is reached by a link" "$(said)" False; shut
    ask SaveFile current_name=x "current_folder=$way/Documents/notes"; ready; picture linked-in-home
    check "but of a link in it" "$(said)" True; shut ;;
after)
    # The pointer goes to the button while a question of the window's own is open.
    ask OpenFile directory=true; ready; type -M ctrl -M shift n -m shift -m ctrl; sleep 0.8; picture naming
    check "a name for a folder is asked for" "$(chooser)" 2
    lead $button; type -k Escape; sleep 0.1; fast; sleep 0.5
    check "a click right after that gives no folder" "$(none) $(chooser)" " 1"
    sleep 1.2; press right; check "and a second later one does" "$(given)" "0 $there"
    ask SaveFile current_name=a.pdf; ready; press right; sleep 1.3
    lead $button; type -k Escape; sleep 0.1; fast; sleep 0.8
    check "one right after the question before replacing does not ask again" "$(none) $(title)" " Save as" ;;
ends)
    ask OpenFile; comes; type -k Escape; check "Escape leaves it at once" "$(given)" 1; gone
    ask OpenFile; ready; press left; check "Cancel" "$(given)" 1; gone
    ask OpenFile; comes; read -r x y _ < <(place); point $((x + 14)) $((y + 14)); click
    check "the close box" "$(given)" 1; gone
    ask OpenFile; comes; hyprctl eval 'hl.dispatch(hl.dsp.window.close())' > /dev/null
    check "and a key of the desktop" "$(given)" 1; gone
    ask OpenFile close=2; comes; check "there is a window" "$(chooser)" 1
    sleep 1.5; gone; check "which ends when it is taken back, without an answer" "$(answer) $(chooser)" "closed 0"
    ask SaveFile current_name=a.pdf close=5; ready; press right; sleep 1
    check "and its question" "$(chooser)" 2
    sleep 1.5; gone; check "with it" "$(answer) $(chooser)" "closed 0"
    ask OpenFile leave=2; comes; sleep 1.5; gone; check "and when the program ends" "$(answer) $(chooser)" " 0"
    check "nothing is left of it" "$(processes apps/chooser.qml | wc -l) $(find "$XDG_RUNTIME_DIR" -name '.mgem-question*' | wc -l)" "0 0"
    ask OpenFile; comes
    timeout 5 python3 -I "$asker" OpenFile "direct=$part" > /tmp/direct 2>&1
    check "only the portal itself may ask" "$(cat /tmp/direct) $(chooser)" "org.freedesktop.DBus.Error.AccessDenied 1" ;;
faults)
    ask OpenFile; comes; kill -KILL "$(processes apps/chooser.qml)"
    check "a window that is killed is a failure" "$(given)" 2
    ask OpenFile; comes; kill -KILL "$(running mgem-files-portal)"; gone
    check "so is the end of the part, which takes the window along" "$(given) $(chooser)" "2 0"
    ask OpenFile; comes; kill "$(running mgem-files-portal)"; gone
    check "also when it is told to end" "$(given) $(chooser)" "2 0"
    ask OpenFile; comes; kill -STOP "$(processes apps/chooser.qml)"
    check "and a window that hangs" "$(given)" 2; gone
    ask OpenFile; comes; kill -KILL "$(running xdg-desktop-portal)"; gone
    check "without the portal there is no window" "$(chooser)" 0
    kill "$asking"
    sleep 1; ask OpenFile; ready; row 2; double
    check "and all goes on afterwards" "$(given)" "0 a.pdf" ;;
locked)
    question
    ask OpenFile; sleep 2
    check "a question for a password does not stop it" "$(chooser)" 1
    kill "$question"; wait_for 0 layer mgem-password
    mgem-lock wait
    # Well before it would end for another reason.
    before=$SECONDS
    check "the lock ends it" "$(given) $(hyprctl -j locked | jq .locked)" "2 true"; gone
    check "soon" "$([ $((SECONDS - before)) -le 6 ] && echo soon)" soon
    ask OpenFile; check "and under it there is none" "$(given) $(chooser)" "2 0"
    type "open sesame" -k Return; sleep 2
    check "nor after it" "$(hyprctl -j locked | jq .locked) $(chooser)" "false 0"
    ask OpenFile; comes; check "until it is asked for" "$(chooser)" 1
    type -k Escape; check "as ever" "$(given)" 1 ;;
hostile)
    stars=$(printf '*a%.0s' $(seq 30))
    python3 -Ic 'import json, sys
slow = ["Slow", [[0, sys.argv[1] + "b%d" % n] for n in range(600)]]
print(json.dumps([slow] + [["Type %d <b>\u202e\n" % n, [[0, "*.x"]]] for n in range(600)]))' "$stars" > /tmp/filters
    for number in $(seq 300); do : > "$there/$(printf 'a%.0s' $(seq 200))$number"; done
    ask OpenFile "filters=$(cat /tmp/filters)" "title=$(printf '<b>Title</b>\n\xe2\x80\xae%.0s' $(seq 400))" "accept_label=$(printf 'Open_it%.0s' $(seq 400))"
    ready; picture hostile
    before=$SECONDS; type -k Escape
    check "patterns that never end do not hold the window up" "$(given) $([ $((SECONDS - before)) -le 2 ] && echo soon)" "1 soon"
    rm "$there"/aaaa*; gone
    suggested() { # suggested NAME URI: what comes of a name that a program wants
        ask SaveFile "current_name=$1"; ready; press right
        check "the name $(printf %q "$1")" "$(given)" "0 $2"; gone
    }
    suggested /etc/passwd passwd
    suggested $'a\nb\x1b[31m.txt' a%20b%5B31m.txt
    suggested $'x\xe2\x80\xaefdp.exe' xfdp.exe
    ask SaveFile current_name=../../c.txt; ready; press right; sleep 1
    check "a path as the name stays in the folder" "$(title) $(none)" "Replace the file? "
    type -k Return -k Escape; check "and can be left" "$(given)" 1; gone
    # Words that a text has its parts put in place of.
    echo p > "$there/%3 %1.txt"; ask SaveFile "current_name=%3 %1.txt"; ready; press right; sleep 1; picture marks
    check "a name with marks is asked about" "$(title) $(none)" "Replace the file? "
    type -k Return -k Escape; answer > /dev/null; gone
    for name in .. . "  " a/..; do
        ask SaveFile "current_name=$name"; ready; press right; sleep 0.6
        check "nothing is saved as \"$name\"" "$(none; title)" "Save as"
        type -k Escape; answer > /dev/null; gone
    done
    chmod 0 "$there/Invoices"
    for folder in "$there/Invoices" /nowhere "$there/c.txt" relative /dev/null; do
        ask OpenFile "current_folder=$folder"; ready; picture "begins-${folder##*/}"
        check "one that begins in $folder can be left" "$(none; type -k Escape; given)" 1; gone
    done ;;
slow)
    mkdir -p ~/bin ~/slow; echo s > ~/slow/one.txt
    printf '#!/usr/bin/sh\ncase "$*" in *list*/slow*) sleep 5 ;; esac\nexec /usr/bin/gio "$@"\n' > ~/bin/gio
    chmod +x ~/bin/gio
    # What D-Bus starts has the PATH of the session, and the part can run already.
    dbus-update-activation-environment "PATH=$HOME/bin:$PATH"
    kill $(running mgem-files-portal) 2> /dev/null; sleep 1
    ask OpenFile "current_folder=$HOME/slow"; ready; picture slow
    check "a folder can be slow to read" "$(grep -lsz "$HOME/bin/[g]io" /proc/[0-9]*/cmdline | wc -l)" 1
    press right; sleep 0.3; check "nothing is given of a folder that is not read yet" "$(none) $(chooser)" " 1"
    type -k BackSpace; sleep 1; type Doc -k Return; sleep 0.8; type a; press right
    check "and one can go elsewhere meanwhile" "$(given)" "0 a.pdf"
    ask OpenFile; ready; row 2; click; type -M ctrl l -m ctrl; sleep 0.3; type -M ctrl a -m ctrl; type "~/slow" -k Return; sleep 0.8; press right; sleep 0.3
    check "nor of the folder before" "$(none) $(chooser)" " 1"; type -k Escape; answer > /dev/null; gone
    mkdir ~/large; (cd ~/large && seq -f 'file %06g.txt' 30000 | tr '\n' '\0' | xargs -0 touch)
    ask OpenFile "current_folder=$HOME/large" 'filters=[["Some",[[0,"*[05]0?.t*t"]]]]'; ready; sleep 1.5; picture large
    # On a busy computer it takes a while until they are there.
    for _ in $(seq 8); do type -k End; by_keys; sleep 0.5; [ ! -s /tmp/answer ] || break; done
    check "30,000 files" "$(given)" "0 $HOME/large/file%20030000.txt" ;;
many)
    for number in 1 2 3 4; do ask OpenFile; wait_for "$number" chooser; done
    check "a program has four windows" "$(chooser)" 4
    ask OpenFile; check "and no fifth" "$(given) $(chooser)" "2 4"
    for number in 5 6 7 8; do
        timeout 90 python3 -I "$asker" OpenFile app=$second > /dev/null 2>&1 &
        wait_for "$number" chooser
    done
    check "another has its own beside them" "$(chooser)" 8
    timeout 90 python3 -I "$asker" OpenFile > /tmp/answer 2>&1 & asking=$!
    check "but there are never more than eight" "$(given) $(chooser)" "2 8"
    type -k Escape; wait_for 7 chooser
    timeout 90 python3 -I "$asker" OpenFile > /tmp/answer 2>&1 & asking=$!
    wait_for 8 chooser; check "until one is closed" "$(chooser)" 8 ;;
kept)
    plain() { timeout 90 python3 -I "$asker" "$@" > /tmp/answer 2>&1 & asking=$!; ready; }
    plain OpenFile app=$first; check "the home folder is the first" "$(press left; given; gone)" 1
    ask OpenFile current_folder="$there/Letters"; echo l > "$there/Letters/l"; ready
    hyprctl eval 'hl.dispatch(hl.dsp.window.resize({ x = 430, y = 470 }))' > /dev/null; sleep 0.6; picture narrow
    type -M ctrl -M shift n -m shift -m ctrl; sleep 0.8
    check "no folder is made where a file is opened" "$(title)" Open
    type l; press right; check "a file" "$(given)" "0 Letters/l"; gone
    plain OpenFile app=$first; type l; press right
    check "the folder is the one of last time" "$(given)" "0 Letters/l"; gone
    plain OpenFile app=$first
    check "and the size" "$(place | cut -d' ' -f3-)" "430 470"; type -k Escape; answer > /dev/null; gone
    plain SaveFile app=$first; type -M ctrl -M shift n -m shift -m ctrl; sleep 0.8; picture narrow-save
    check "the key for a new folder works in a narrow window too" "$(title)" "New folder"
    type -k Escape -k Escape; type -k Escape; answer > /dev/null; gone
    plain OpenFile app=$second; check "but not for another program" "$(place | cut -d' ' -f3)" 740; type -k Escape; answer > /dev/null; gone
    check "only the person can read where" "$(stat -c %a ~/.local/state/mgem/chosen-folders.json)" 600
    rm -r "$there/Letters"; plain OpenFile app=$first; picture forgotten
    check "one that is gone is the home folder again" "$(type Doc -k Return; sleep 0.8; type a; press right; given)" "0 a.pdf" ;;
*) sed -n '4,/^set/s/^# \{0,1\}//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
