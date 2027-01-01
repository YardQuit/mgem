#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the menus of programs in the bar at the top in a real MGEM session:
#   menus.sh choose    what can be chosen, with the text editor
#   menus.sh follow    that the bar goes by the window in use
#   menus.sh mouse     that a click in a menu leaves the keyboard with the window in use
#   menus.sh picker    the window to choose a file in
#   menus.sh front     that this window is over its own, also when it is asked for twice
#   menus.sh hurry     the same, when the person is faster than the drive
#   menus.sh typed     names that are typed, and a file that is no text
#   menus.sh flood     a program that says far too much
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session",
# which gives it "point", "click" and "type".
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export XDG_CURRENT_DESKTOP=MGEM:Hyprland

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-$1.png" 2> /dev/null; }
titles() { hyprctl -j clients | jq -r '[.[].title] | sort | join(" / ")'; }
# Tells how many names the bar has at the left: 3 for the desktop, 4 for the text editor.
bar() {
    sleep 0.5
    grim -t ppm -g "0,4 250x18" - | python3 -c '
import sys
data = sys.stdin.buffer.read()[-250 * 18 * 3:]
inked = [min(data[(y * 250 + x) * 3 + 1] for y in range(18)) < 128 for x in range(250)]
# Between two names is more room than between two letters.
print(sum(inked[x] and not any(inked[max(0, x - 12):x]) for x in range(250)))'
}
# The same, once it looks like this, or after eight seconds.
becomes() {
    local now
    for _ in $(seq 12); do now="$(bar)"; [ "$now" = "$1" ] && break; done
    echo "$now"
}
# Opens the menu at this place in the bar and chooses the item that so many presses of Down reach.
choose() {
    point "$1" 14; click; sleep 0.3
    local keys=(); for _ in $(seq "$2"); do keys+=(-k Down); done
    type "${keys[@]}" -k Return; sleep 0.8
}
file=90 edit=145 desk=30
text() { mgem-text "$@" >> /tmp/text.log 2>&1 & sleep 2.2; }
end_shell() {
    for process in /proc/[0-9]*; do
        if { tr '\0' ' ' < "$process/cmdline"; } 2> /dev/null | grep -q '^quickshell.*apps/shell.qml'; then
            kill "$@" "${process#/proc/}"
        fi
    done
}

case "$1" in
choose)
    printf 'one two\n' > ~/a.txt; text ~/a.txt
    type "zero "; choose $file 3
    check "Save saves" "$(cat ~/a.txt)" "zero one two"
    picture menus-saved
    choose $edit 1
    check "Undo undoes" "$(titles)" "a.txt *"
    # What cannot be chosen now is passed over: Select all, Copy, and Paste twice.
    choose $edit 3; choose $edit 3; type -k End; choose $edit 2; choose $edit 2
    choose $file 3
    check "Copy and Paste reach the clipboard" "$(tr '\n' '|' < ~/a.txt)" "one two|one two|one two|"
    choose $desk 1
    check "About is about the program" "$(titles)" "About Text / a.txt"
    type -k Escape; sleep 0.4
    choose $file 5
    check "Close closes" "$(titles)" "" ;;
follow)
    desktop=3 mine=4
    check "the desktop has its own" "$(bar)" "$desktop"
    printf 'one\n' > ~/a.txt; text ~/a.txt
    check "the bar has the menus of the window in use" "$(bar)" "$mine"
    end_shell; sleep 0.5
    hyprctl eval 'hl.exec_cmd("mgem-shell")' > /dev/null
    check "also after the shell was started again" "$(becomes "$mine")" "$mine"
    # mgem-shell starts it again by itself.
    end_shell -9; sleep 1
    check "and after it was killed" "$(becomes "$mine")" "$mine"
    point 600 690; click
    check "a click on the desktop gives its own" "$(bar)" "$desktop"
    point 900 600; click
    check "one on the window those of the program" "$(bar)" "$mine"
    mgem-control > /dev/null 2>&1 & sleep 2.5
    check "a program without menus leaves the desktop's" "$(bar)" "$desktop"
    choose $desk 1
    check "but Desk tells about that program" "$(titles)" "About Control Panel / Control Panel / a.txt"
    printf 'before' | wl-copy
    # OK has no key of its own for Copy, which is reached with Tab.
    type -k Tab -k space; sleep 0.8; picture about-program
    check "Copy puts it on the clipboard" "$(wl-paste | head -n 2 | tr '\n' '|')" \
        "Program: Control Panel|Version: from source|"
    type -k Escape; sleep 0.5
    check "and Escape closes it" "$(titles)" "Control Panel / a.txt"
    hyprctl dispatch 'hl.dsp.window.move({ x = 60, y = 30, relative = false })' > /dev/null
    hyprctl dispatch 'hl.dsp.window.move({ window = "class:mgem-text", x = 760, y = 94, relative = false })' > /dev/null
    # The way to the bar leads over the desktop and the other window, where a slow pointer rests.
    # After a rest Hyprland looks for the window under the pointer only at the second movement.
    way() {
        move() { WAYLAND_DISPLAY=wayland-0 wlrctl pointer move "$@"; }
        move -170 0; move -580 -340
        if [ "$1" = slow ]; then move 2 0; move 2 0; sleep 1; fi
        move 0 -286; sleep 0.5
    }
    point 900 640; click; way slow
    check "the window in use stays so on a slow way to the bar" "$(hyprctl -j activewindow | jq -r .class)" mgem-text
    check "and its menus stay" "$(bar)" "$mine"
    mkdir -p ~/.config/mgem; echo '{"clickFocus": false}' > ~/.config/mgem/settings.json; sleep 1
    # Now the other window gets the focus on the way.
    point 730 690; point 900 640
    check "the focus follows the pointer where that is chosen" "$(bar)" "$mine"
    way quick
    check "it is over the other one now" "$(hyprctl -j activewindow | jq -r .class)" mgem-control
    check "the bar keeps the menus the pointer was on the way to" "$(bar)" "$mine"
    point 150 300
    check "and lets them go when it leaves" "$(bar)" "$desktop"
    kill "$(hyprctl -j clients | jq '.[] | select(.class == "mgem-text") | .pid')"
    check "a program that is gone has no menus" "$(bar)" "$desktop" ;;
mouse)
    # Undo is in the menu that hangs from Edit. It is over the desktop first, and then over another window.
    undo() { point $edit 14; click; sleep 0.3; point $((edit + 15)) 42; click; sleep 0.6; }
    place() { hyprctl dispatch "hl.dsp.window.move({ window = \"class:$1\", x = $2, y = $3, relative = false })" > /dev/null; }
    text; place mgem-text 700 300; point 800 500; click
    for time in first second third; do
        type "a"; check "the window has the keyboard, the $time time" "$(titles)" "New text *"
        undo; check "a click in its menu does what it says" "$(titles)" "New text"
        check "and leaves its menus in the bar" "$(bar)" 4
    done
    point 30 14; click; sleep 0.3; point 600 600; click; sleep 0.3
    type "a"; check "a menu closed without a choice gives the keyboard back too" "$(titles)" "New text *"
    # From File by way of View to Edit by keys, and then Undo, with the pointer over the desktop and then lying in the File menu.
    for place in "600 600" "70 100"; do
        point $file 14; click; sleep 0.3
        # shellcheck disable=SC2086
        point $place
        type -k Right; type -k Right; type -k Left; type -k Down -k Return; sleep 0.6
        check "the keyboard stays with the menu beside, pointer at $place" "$(titles)" "New text"
        type "a"
    done
    # Arrows that follow each other at once, as from a key that is held down. None may be lost or reach the window.
    point $file 14; click; sleep 0.3; point 600 600
    type -k Right -k Right -k Left -k Down -k Return; sleep 0.6
    check "no arrow is lost on the way to the menu beside" "$(titles)" "New text"
    type "a"
    mgem-control > /dev/null 2>&1 & sleep 2; place mgem-control 100 30
    # Where the Control Panel, which is 1000 wide, does not lie over it.
    point 1180 500; click; undo
    check "over another window it does the same" "$(titles)" "Control Panel / New text"
    type "a"; check "and the window in use stays so" "$(titles)" "Control Panel / New text *"
    [ "$failed" = 0 ] || picture menus-mouse ;;
picker)
    mkdir -p ~/letters; printf 'dear\n' > ~/letters/one.txt; printf 'x\n' > ~/b.txt
    text
    choose $file 2; picture picker-open
    check "Open asks for a file" "$(titles)" "New text / Open"
    type l -k Return; sleep 0.8; picture picker-folder
    type -k Return; sleep 1.2
    check "an empty window takes the file" "$(titles)" "one.txt"
    choose $file 2; type -k BackSpace; sleep 0.8; type b -k Return; sleep 2.5
    check "another file gets a window of its own" "$(titles)" "b.txt / one.txt"
    type "y"; choose $file 4; picture picker-save
    type "c d%.txt" -k Return; sleep 1
    check "Save as takes a name" "$(titles) $(cat ~/'c d%.txt.txt' 2> /dev/null)" "c d%.txt.txt / one.txt yx"
    choose $file 4; type -M ctrl a -m ctrl; type "letters" -k Return; sleep 0.8
    type -M ctrl a -m ctrl; type "one.txt" -k Return; sleep 0.8
    check "a folder's name goes into it, and a file is asked about" \
        "$(titles) $(cat ~/letters/one.txt)" "Save as / c d%.txt.txt / one.txt dear" ;;
front)
    # Hyprland lists the windows from the lowest to the highest.
    order() { hyprctl -j clients | jq -r '[.[].title] | join(" < ")'; }
    printf 'x\n' > ~/one.txt
    mgem-pdf > /tmp/pdf.log 2>&1 & sleep 2.5
    check "a program without a file asks for one over its window" "$(order)" "PDF < Open"
    point 300 690; click; sleep 0.3
    check "a click brings its window to the front" "$(order)" "Open < PDF"
    choose $file 1; sleep 0.5; picture front-again
    check "Open brings back the one that is there" "$(order)" "PDF < Open"
    type "one" -k Return; sleep 1
    check "and what is in the folder is still listed" "$(titles)" "one.txt"
    check "nothing went wrong in it" "$(grep -c FilePicker /tmp/pdf.log)" "0" ;;
hurry)
    # A folder that takes its time to be listed.
    mkdir -p ~/bin ~/slow; printf 'home\n' > ~/one.txt; printf 'slow\n' > ~/slow/one.txt; printf 'a\n' > ~/a.txt
    printf '#!/usr/bin/sh\ncase "$*" in *list*/slow*) sleep 5 ;; esac\nexec /usr/bin/gio "$@"\n' > ~/bin/gio
    chmod +x ~/bin/gio
    PATH=~/bin:$PATH text ~/a.txt
    type "new "; choose $file 4
    type -M ctrl a -m ctrl; type "slow" -k Return
    type -M ctrl a -m ctrl; type "one.txt" -k Return; sleep 1; picture hurry-asked
    check "a name in a folder not read yet is asked about" "$(titles)" "Save as / a.txt *"
    type -k Return; sleep 1
    check "the file in that folder is meant" "$(cat ~/one.txt ~/slow/one.txt | tr '\n' '|')" "home|new a|" ;;
typed)
    printf 'home\n' > ~/one.txt; printf 'a\n' > ~/a.txt; text ~/a.txt
    choose $file 4; point 600 282; click; sleep 0.4; picture typed-chosen
    point 700 558; click; type -k End; type "2"
    echo more >> ~/a.txt; sleep 2; type -k Return; sleep 1
    check "a name that was typed stays when the folder changes" "$(titles) $(ls ~ | tr '\n' ' ')" \
        "one.txt2 Desktop a.txt one.txt one.txt2 "
    # A picture in place of a text.
    head -c 300 /dev/urandom > ~/a.txt; choose $file 5; text
    choose $file 2; type "a" -k Return; sleep 1; type "still"; sleep 0.5
    check "after a file that is no text the window can still be used" "$(titles)" "New text *" ;;
flood)
    shell="$(grep -l 'apps/shell.qml' /proc/[0-9]*/cmdline 2> /dev/null | xargs grep -l '^quickshell' | head -1 | cut -d/ -f3)"
    held() { awk '/VmRSS/ { print int($2 / 1024) }' "/proc/$shell/status"; }
    before="$(held)"
    timeout 25 python3 - "$XDG_RUNTIME_DIR/mgem-menus-$WAYLAND_DISPLAY" << 'EOF'
import json, socket, sys, time
def link():
    end = socket.socket(socket.AF_UNIX); end.connect(sys.argv[1]); end.settimeout(3); return end
def closed(end):
    try:
        return end.recv(1) == b""
    except socket.timeout:
        return False
    except OSError:
        return True
def check(what, right):
    print("PASS" if right else "FAIL", what)
end, sent = link(), 0
try:
    for _ in range(400):
        sent += end.send(b"x" * 262144)
except OSError:
    pass
check("a line without an end is cut off", closed(end))
many = [link() for _ in range(300)]
time.sleep(1)
check("there is an end to the connections", sum(map(closed, many[-3:])) == 3)
for end in many: end.close()
time.sleep(1)
end = link()
line = lambda n: json.dumps({"name": "Loud", "active": True, "menus": [{"title": f"T{n}", "items": []}]}).encode() + b"\n"
for n in range(20000): end.sendall(line(n))
print("PASS a new one is heard after them")
time.sleep(1)
EOF
    check "it holds little of all that" "$([ $(($(held) - before)) -lt 60 ] && echo yes || echo "$before, $(held)")" yes
    check "and the bar is the desktop's again" "$(bar)" 3
    choose $desk 1
    check "and works" "$(titles)" "About MGEM" ;;
esac
check "there are no complaints" "$(grep -E 'WARN|ERROR' /tmp/text.log | grep -vE 'locale|textinput|PeerClosedError')" ""
exit "$failed"
