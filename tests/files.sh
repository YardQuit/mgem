#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks changing files in a real MGEM session, with a mouse and a keyboard:
#   files.sh window   in a file window: new folder, new name, delete
#   files.sh trash    putting back and emptying
#   files.sh undo     taking back a name, a copy and what was thrown away
#   files.sh drag     dragging in a window, to the desktop and to the trash
#   files.sh several  a frame, copying and pasting several files
#   files.sh long     how far a long copy is, and stopping it
#   files.sh desktop  the same for a copy to the desktop, and logging out during one
#   files.sh cut      dragging several, cutting them, and what other programs offer
#   files.sh search   the box that typing opens, with dead keys and from the View menu
#   files.sh search-marks  that what was marked comes back after a search
#   files.sh search-look  pictures of it in dark, at scale 1.5 and in a detailed list
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click", "double", "drag" and "type". The files are made in the
# container's own home folder.
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This makes and throws away files, so it runs only in the container." >&2; exit 2; }

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" ")'; }
has() { ls "$1" | paste -sd,; }
picture() { grim "/mgem/.project/tools/check/tmp-files-$1.png" 2> /dev/null; }

mkdir -p ~/work/box ~/Desktop
echo one > ~/work/letter.txt
echo two > ~/work/note.txt
if [ "$1" = several ] || [ "$1" = cut ]; then echo three > ~/work/page.txt; fi
if [ "$1" = cut ]; then echo four > ~/work/sheet.txt; fi
# From Hyprland, whose bus has the trash.
# Waits up to three seconds for what a command prints to become this.
soon() { # what is checked, what is expected, command
    local found
    for _ in $(seq 30); do found="$("${@:3}")"; [ "$found" = "$2" ] && break; sleep 0.1; done
    check "$1" "$found" "$2"
}
window() { hyprctl eval "hl.dispatch(hl.dsp.exec_cmd('mgem-files $1'))" > /dev/null; sleep 2; }
if [ "$1" = long ]; then
    # A cp that writes as slowly as a stick does.
    mkdir ~/bin
    cat > ~/bin/cp <<'SH'
#!/bin/bash
from="${@: -2:1}"
for _ in $(seq 30); do head -c 1000000 "$from" >> "./${from##*/}"; sleep 0.3; done
SH
    chmod +x ~/bin/cp
    head -c 30000000 /dev/zero > ~/work/film
    hyprctl eval "hl.dispatch(hl.dsp.exec_cmd('env PATH=$HOME/bin:$PATH mgem-files $HOME/work'))" > /dev/null; sleep 2
    type "film" -k Down -k Escape; type -M ctrl -k c -m ctrl; sleep 0.5
    type -k Home -k Return; sleep 1
    grim -g "290,163 684x24" /tmp/before.png
    type -M ctrl -k v -m ctrl; sleep 3; picture long
    check "it is on its way" "$(ls -A ~/work/box | cut -c1-11)" .mgem-part-
    grim -g "290,163 684x24" /tmp/early.png; sleep 1.5; grim -g "290,163 684x24" /tmp/later.png
    check "the info line goes along" "$(md5sum /tmp/before.png /tmp/early.png /tmp/later.png | cut -c1-32 | sort -u | wc -l)" 3
    point 700 500; click right; sleep 0.5; picture long-menu; type "s" -k Return; sleep 1; picture long-stopped
    check "stopped, it leaves nothing" "$(ls -A ~/work/box) $(stat -c %s ~/work/film)" " 30000000"
    exit "$failed"
fi
if [ "$1" = desktop ]; then
    # A cp that writes as slowly as a stick does, for a shell of our own.
    mkdir ~/bin
    cat > ~/bin/cp <<'SH'
#!/bin/bash
from="${@: -2:1}"
for _ in $(seq 60); do head -c 1000000 "$from" >> "./${from##*/}"; sleep 0.3; done
SH
    chmod +x ~/bin/cp
    head -c 60000000 /dev/zero > ~/work/film
    for process in /proc/[0-9]*; do
        if tr '\0' ' ' < "$process/cmdline" 2> /dev/null | grep -q '^quickshell.*apps/shell.qml'; then kill "${process#/proc/}"; fi
    done
    sleep 0.5
    # What a copy left that was killed.
    left="$(mktemp -d ~/Desktop/.mgem-part-XXXXXX)"; echo half > "$left/film"
    mkdir -p ~/.local/state/mgem/parts; printf '%s\0%s\0' "$(stat -c '%i %w' "$left")" "$left" > ~/.local/state/mgem/parts/1
    hyprctl eval "hl.exec_cmd('env PATH=$HOME/bin:$PATH mgem-shell > /tmp/shell.log 2>&1')" > /dev/null; sleep 2
    bash /usr/share/mgem/qml/Mgem/Files/clipboard.sh copy "file://$HOME/work/film" > /dev/null 2>&1 &
    sleep 0.5
    parts() { ls -A ~/Desktop | cut -c1-11; }
    bar() { grim -g "300,0 620x28" -t ppm - | md5sum; }
    check "what a killed copy left is gone after the login" "$(parts)" ""
    before="$(bar)"
    point 700 500; click; type -M ctrl -k v -m ctrl; sleep 3; picture desktop
    check "it is on its way" "$(parts)" .mgem-part-
    check "the menu bar tells of it" "$([ "$(bar)" = "$before" ] || echo yes)" yes
    point 30 14; click; type -k Up -k Return; sleep 0.8; picture desktop-logout
    check "logging out asks" "$(titles)" "Log out"
    type -k Escape; sleep 0.3
    point 1036 14; click; sleep 0.8; picture desktop-stop
    check "a click on it asks whether to stop" "$(titles)" "Stop copying"
    type -k Return
    soon "stopped, it leaves nothing" "" parts
    sleep 0.5
    check "and the bar is as before" "$([ "$(bar)" = "$before" ] && echo yes)" yes
    grep -iE 'error|TypeError|ReferenceError' /tmp/shell.log | grep -v -i 'dbus\|portal' | head -5
    exit "$failed"
fi
window ~/work

if [ "$1" = window ]; then
    type -M ctrl -M shift -k n -m shift -m ctrl; sleep 0.8
    picture new
    type "drafts" -k Return; sleep 1.2
    check "a new folder with its name" "$(has ~/work)" "box,drafts,letter.txt,note.txt"
    type -k F2; sleep 0.8
    type "old" -k Return; sleep 1.2
    check "it is selected, and gets another name" "$(has ~/work)" "box,letter.txt,note.txt,old"
    type "let" -k Down -k F2; sleep 0.8
    picture name
    type "mail" -k Return; sleep 1.2
    check "the ending of a file is kept" "$(has ~/work)" "box,mail.txt,note.txt,old"
    type -k F2; sleep 0.8; type -M ctrl -k a -m ctrl "note.txt" -k Return; sleep 1.2
    picture taken
    check "a name that is taken is refused" "$(has ~/work) $(cat ~/work/note.txt)" "box,mail.txt,note.txt,old two"
    type -k F2; sleep 0.8; type "x" -k Escape; sleep 0.5
    check "Escape changes nothing" "$(has ~/work)" "box,mail.txt,note.txt,old"
    type -k Delete; sleep 1.2
    check "Delete moves to the trash" "$(has ~/work) $(has ~/.local/share/Trash/files)" "box,note.txt,old mail.txt"
    type -k Home -k Return; sleep 1
    check "a folder opens" "$(titles)" Home/work/box/
    point 304 148; click; sleep 1
    check "the close box goes up" "$(titles)" Home/work/
    wtype -M shift -s 1500 -m shift & held=$!
    sleep 0.4; click; wait "$held"; sleep 0.5
    check "with Shift it closes the window" "$(titles)" ""
    exit "$failed"
fi

if [ "$1" = trash ]; then
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.5
    mv ~/work/letter.txt ~/work/mail.txt
    gio trash ~/work/mail.txt
    window trash:///
    type -k Right -k Delete; sleep 0.8
    check "in the trash Delete does nothing" "$(has ~/.local/share/Trash/files)" mail.txt
    point 377 230; click right; sleep 0.5; picture trash
    type "p" -k Return; sleep 1.2
    check "it is put back" "$(has ~/work) $(cat ~/work/mail.txt)" "box,mail.txt,note.txt one"
    gio trash ~/work/mail.txt; sleep 1.2
    point 700 500; click right; sleep 0.5; type "e" -k Return; sleep 0.8
    picture empty
    check "emptying asks first" "$(has ~/.local/share/Trash/files)" mail.txt
    type -k Return; sleep 1.5
    check "and then it is empty" "$(has ~/.local/share/Trash/files)" ""
    exit "$failed"
fi

if [ "$1" = undo ]; then
    undo() { type -M ctrl -k z -m ctrl; }
    all() { has ~/work; }
    type "letter" -k Down -k F2; sleep 0.8; type "mail" -k Return
    soon "a new name" "box,mail.txt,note.txt" all
    type -M ctrl -k a -m ctrl -k Delete
    soon "all is thrown away" "" all
    # Another one with the same name and place.
    echo other > ~/work/mail.txt; gio trash ~/work/mail.txt; sleep 0.5
    undo
    soon "and is back" "box,mail.txt,note.txt" all
    check "the right one" "$(cat ~/work/mail.txt)" one
    picture undo
    undo
    soon "so is the old name" "box,letter.txt,note.txt" all
    sleep 0.5; type "letter" -k Down -k Escape; type -M ctrl -k c -m ctrl; sleep 0.5; type -M ctrl -k v -m ctrl
    soon "a copy" "box,letter (2).txt,letter.txt,note.txt" all
    hyprctl dispatch 'hl.dsp.window.close()' > /dev/null; sleep 0.5
    point 700 500; click; undo
    soon "the desktop takes back what a window did" "box,letter.txt,note.txt" all
    picture undo-desktop
    check "a copy goes to the trash" "$(has ~/.local/share/Trash/files | grep -c 'letter (2).txt')" 1
    exit "$failed"
fi

if [ "$1" = search ]; then
    echo five > ~/work/mud.txt; echo six > ~/work/ñu.txt; sleep 1.2
    trashed() { has ~/.local/share/Trash/files; }
    # A dead key first. Were its sign lost, the "u" alone would find mud.txt first.
    type -k dead_tilde -k n; type "u"; sleep 0.5; picture search-dead
    type -k Down -k Delete
    soon "a sign made with a dead key begins the search" "ñu.txt" trashed
    type -k Escape -k Home; type "tt"; sleep 0.5; picture search
    type -k Down -k Delete
    soon "only what is found is thrown away" "letter.txt,ñu.txt" trashed
    type -k Escape
    type "bo" -k Return; sleep 1
    check "Return opens the first" "$(titles)" Home/work/box/
    type -M ctrl -k f -m ctrl; type "q"; sleep 0.5; picture search-nothing
    type -k BackSpace -k BackSpace; sleep 1
    check "emptied it closes, and Backspace goes up" "$(titles)" Home/work/
    point 145 14; click; sleep 0.3; type -k Down -k Return; sleep 0.8; picture search-menu
    type "mud" -k Down -k Delete
    soon "the View menu opens the box" "letter.txt,mud.txt,ñu.txt" trashed
    exit "$failed"
fi

if [ "$1" = search-marks ]; then
    trashed() { has ~/.local/share/Trash/files; }
    type "note" -k Down -k Escape; type "tt"; type -k Escape -k Delete
    soon "what was marked before the search is marked after it" "note.txt" trashed
    # Two marked, one of them copied in a search: the other is not marked again.
    type -k Home -k Right -M shift -k Right -m shift
    type "let"; type -k Down -M ctrl -k c -m ctrl -k Escape -k Delete
    soon "after a copy in the search the old marks are gone" "letter.txt,note.txt" trashed
    exit "$failed"
fi

if [ "$1" = search-look ]; then
    echo '{"dark": true}' > ~/.config/mgem/settings.json; sleep 1
    type "o"; sleep 0.5; picture search-dark
    hyprctl eval "hl.monitor({ output = '', mode = '1280x720', position = '0x0', scale = 1.5 })" > /dev/null; sleep 1.5
    picture search-dark-15
    type -k Escape; echo '{"dark": false, "fileView": "details"}' > ~/.config/mgem/settings.json; sleep 1
    type "o"; sleep 0.5; picture search-details-15
    exit "$failed"
fi

both() { echo "$(has ~/work) $(has ~/work/box)"; }
if [ "$1" = several ]; then
    # From the room under the icons over the three files, but not over the folder.
    point 850 330; outer_hold -430 -110; picture frame
    type -M ctrl -k c -m ctrl; sleep 0.5
    copied() { wl-paste --type text/uri-list | tr -d '\r' | grep . | sed 's|.*/||' | paste -sd,; }
    soon "the files in the frame are on the clipboard" "letter.txt,note.txt,page.txt" copied
    check "as a list that other programs read" "$(wl-paste --type text/uri-list | head -n 1 | tr -d '\r')" "file://$HOME/work/letter.txt"
    type -k Home -k Return; sleep 1
    type -M ctrl -k v -m ctrl
    soon "they are copied" "box,letter.txt,note.txt,page.txt letter.txt,note.txt,page.txt" both
    picture pasted
    echo other > ~/work/box/note.txt; rm ~/work/box/page.txt
    type -M ctrl -k v -m ctrl; sleep 1.5; picture taken-several
    check "names that are taken do not hold up the rest" "$(has ~/work/box) $(cat ~/work/box/note.txt)" "letter.txt,note.txt,page.txt other"
    exit "$failed"
fi

if [ "$1" = cut ]; then
    type "letter" -k Down -k Escape; type -M shift -k Right -m shift
    drag 574 226 354 226
    soon "several are dragged by one of them" "box,page.txt,sheet.txt letter.txt,note.txt" both
    sleep 1
    type "page" -k Down -k Escape; type -M shift -k Right -m shift -M ctrl -k x -m ctrl; sleep 0.5
    picture cut
    type -M ctrl -k v -m ctrl; sleep 0.8   # where they are already
    type -k Home -k Return; sleep 1
    type -M ctrl -k v -m ctrl
    soon "what is cut is moved" "box letter.txt,note.txt,page.txt,sheet.txt" both
    type -M ctrl -k v -m ctrl; sleep 0.8
    check "and only once" "$(wl-paste --list-types 2>&1 | grep -c uri-list) $(both)" "0 box letter.txt,note.txt,page.txt,sheet.txt"
    elsewhere() { echo "$(has ~/other) $(has ~/work/box)"; }
    mkdir ~/other; echo five > ~/other/song.txt
    printf 'file://%s\r\n' "$HOME/other/song.txt" | wl-copy --type text/uri-list; sleep 0.3
    type -M ctrl -k v -m ctrl
    soon "what another program offers is copied" "song.txt letter.txt,note.txt,page.txt,sheet.txt,song.txt" elsewhere
    check "and the note of the cut is gone" "$(ls "$XDG_RUNTIME_DIR" | grep -c mgem-cut)" 0
    rm ~/work/box/song.txt; wl-copy "file://$HOME/other/song.txt"; sleep 0.3
    type -M ctrl -k v -m ctrl; sleep 1; picture text
    check "a text is no file" "$(has ~/work/box)" "letter.txt,note.txt,page.txt,sheet.txt"
    exit "$failed"
fi

# In the window the icons are 110 apart, from 354 on, and at a height of 226. On the desktop
# the first file is at 63, 245, and Trash at 63, 585.
work_and() { echo "$(has ~/work) $(has "$1")"; }
drag 462 226 354 226
soon "a file goes into a folder" "box,note.txt letter.txt" work_and ~/work/box
drag 462 226 640 680
soon "and to the desktop" "box note.txt" work_and ~/Desktop
picture desktop
drag 63 330 700 450
soon "and from there into a window" "box,note.txt " work_and ~/Desktop
wtype -M ctrl -s 4000 -m ctrl & held=$!
sleep 0.3
drag 462 226 640 680; wait "$held"
soon "with Ctrl it is copied" "box,note.txt note.txt" work_and ~/Desktop
echo other > ~/Desktop/note.txt
drag 462 226 640 680; sleep 1
picture refused
check "nothing is written over" "$(titles) $(cat ~/work/note.txt ~/Desktop/note.txt | xargs)" "Home/work/ Not opened two other"
type -k Return; sleep 0.5
drag 354 226 700 226; sleep 1
check "beside the icons it stays" "$(has ~/work)" "box,note.txt"
drag 63 330 63 585
in_trash() { echo "$(has ~/Desktop) $(has ~/.local/share/Trash/files)"; }
soon "the desktop's Trash takes a file" " note.txt" in_trash
drag 63 160 63 585; sleep 1
check "but not the icon of Home" "$(ls -d ~/work) $(has ~/.local/share/Trash/files)" "$HOME/work note.txt"
exit "$failed"
