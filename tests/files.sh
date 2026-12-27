#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks changing files in a real MGEM session, with a mouse and a keyboard:
#   files.sh window   in a file window: new folder, new name, delete
#   files.sh trash    putting back and emptying
#   files.sh drag     dragging in a window, to the desktop and to the trash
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
# From Hyprland, whose bus has the trash.
# Waits up to three seconds for what a command prints to become this.
soon() { # what is checked, what is expected, command
    local found
    for _ in $(seq 30); do found="$("${@:3}")"; [ "$found" = "$2" ] && break; sleep 0.1; done
    check "$1" "$found" "$2"
}
window() { hyprctl eval "hl.dispatch(hl.dsp.exec_cmd('mgem-files $1'))" > /dev/null; sleep 2; }
window ~/work

if [ "$1" = window ]; then
    type -M ctrl -M shift -k n -m shift -m ctrl; sleep 0.8
    picture new
    type "drafts" -k Return; sleep 1.2
    check "a new folder with its name" "$(has ~/work)" "box,drafts,letter.txt,note.txt"
    type -k F2; sleep 0.8
    type "old" -k Return; sleep 1.2
    check "it is selected, and gets another name" "$(has ~/work)" "box,letter.txt,note.txt,old"
    type "let"; sleep 1.2; type -k F2; sleep 0.8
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

# In the window the icons are 110 apart, from 354 on, and at a height of 226. On the desktop
# the first file is at 63, 245, and Trash at 63, 585.
work_and() { echo "$(has ~/work) $(has "$1")"; }
drag 462 226 354 226
soon "a file goes into a folder" "box,note.txt letter.txt" work_and ~/work/box
drag 462 226 640 680
soon "and to the desktop" "box note.txt" work_and ~/Desktop
picture desktop
drag 63 245 700 450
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
drag 63 245 63 585
in_trash() { echo "$(has ~/Desktop) $(has ~/.local/share/Trash/files)"; }
soon "the desktop's Trash takes a file" " note.txt" in_trash
drag 63 160 63 585; sleep 1
check "but not the icon of Home" "$(ls -d ~/work) $(has ~/.local/share/Trash/files)" "$HOME/work note.txt"
exit "$failed"
