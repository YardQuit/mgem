#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks what programs get that ask the desktop portal for a picture of the screen or a colour, in a real MGEM session
# with the system's own portal, as screen_tools.sh says. The helpers have to be built. The parts do not depend on each
# other:
#   portal_pictures.sh choose    a part, a window and a colour that are chosen, leaving, and what is saved and copied
#   portal_pictures.sh typing    a person who types or clicks while a program asks, and what takes the whole screen
#   portal_pictures.sh allowed   a program that may take pictures by itself, one that may not, and one without an ID
#   portal_pictures.sh closed    a request that is taken back, a program that ends, the portal's end, and one that hangs
#   portal_pictures.sh busy      two at once, and a program while the person takes a picture
#   portal_pictures.sh flood     a program that asks again and again
#   portal_pictures.sh print     Print while a program that is allowed asks again and again
#   portal_pictures.sh locked    the lock screen and a question for a password
#   portal_pictures.sh direct    a program that goes around the portal
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/screen_tools.sh"
asker="$(cd "$(dirname "$0")" && pwd)/made_up_asker.py"
part=org.freedesktop.impl.portal.desktop.mgem.screenshot
[ -x /usr/libexec/mgem-screenshot-portal ] || { echo "FAIL mgem-screenshot-portal is not built"; exit 1; }
mkdir -p ~/.local/share/applications
for id in org.mgem.MadeUp.One org.mgem.MadeUp.Two; do
    printf '[Desktop Entry]\nType=Application\nName=Made up\nExec=true\n' > ~/.local/share/applications/$id.desktop
done

ask() { timeout 90 python3 -I "$asker" "$@" > /tmp/answer 2>&1 & asking=$!; }
answer() { tail --pid="$asking" -f /dev/null; cat /tmp/answer; }
# The number of the process of a program in /usr/libexec.
running() {
    local process
    for process in /proc/[0-9]*; do
        [ "$(readlink "$process/exe")" != "/usr/libexec/$1" ] || echo "${process#/proc/}"
    done
}
# The path of the picture in the last answer.
picture() { sed -n 's/^0 file:\/\///p' /tmp/answer; }
kept() { find "$XDG_RUNTIME_DIR"/mgem-screenshot-portal.* -name '*.png' 2> /dev/null | wc -l; }
size() { file "$1" | grep -o '[0-9]* x [0-9]*'; }
allow() { # allow ID yes|no|ask
    gdbus call --session --dest org.freedesktop.impl.portal.PermissionStore \
        --object-path /org/freedesktop/impl/portal/PermissionStore \
        --method org.freedesktop.impl.portal.PermissionStore.SetPermission screenshot true screenshot "$1" "['$2']" \
        > /dev/null
}
dialog() { windows xdg-desktop-portal-gtk; }
# The part begins anew, without the pause after what has come to nothing.
anew() { kill "$(running mgem-screenshot-portal)" 2> /dev/null; wait_for "" running mgem-screenshot-portal; sleep 0.3; }
# Waits until a choice for a program takes keys and buttons, which were still since then.
ready() { choosing; sleep 1.4; }
nothing() { # nothing WHEN
    check "nothing is left $1" "$(capture) $(layer mgem-capture) $(kept) $(ls "$XDG_RUNTIME_DIR" | grep -c '^mgem-capture$')" \
        "0 0 0 0"
}

one
point 1270 710; sleep 0.5
grim /tmp/all.png
printf before | wl-copy
case "${1:-}" in
choose)
    ask Screenshot interactive=true app=org.mgem.MadeUp.One; choosing
    grim /mgem/.project/tools/check/tmp-portal-waiting.png 2> /dev/null
    ready
    grim /mgem/.project/tools/check/tmp-portal-picture.png 2> /dev/null
    lead 180 130; drag 180 130 480 330
    check "a part that is drawn is the answer" "$(answer | sed 's/mgem-screenshot-portal.*/.../')" \
        "0 file://$XDG_RUNTIME_DIR/..."
    check "with the very pixels" "$(size "$(picture)") $(colour "$(picture)" 50 50) $(colour "$(picture)" 5 5)" \
        "300 x 200 204060 $(colour /tmp/all.png 185 135)"
    check "only the person can read it" "$(stat -c %a "$(picture)" "$(dirname "$(picture)")" | paste -sd ' ')" "600 700"
    sleep 0.5
    check "it is not among their pictures, nor copied, nor told of" \
        "$(ls ~/Pictures/Screenshots 2> /dev/null | wc -l) $(wl-paste --no-newline) $(notices)" "0 before 0"
    # Without an ID.
    ask PickColor; ready
    grim /mgem/.project/tools/check/tmp-portal-colour.png 2> /dev/null
    lead 400 300; click
    check "a colour is three numbers from 0 to 1" "$(answer)" "0 0.1255 0.2510 0.3765"
    check "and is not copied" "$(wl-paste --no-newline)" before
    ask Screenshot interactive=true; ready; lead 400 300; click
    check "a window that is clicked" "$(answer > /dev/null; colour "$(picture)" 250 150)" 204060
    check "both pictures are there" "$(kept)" 2
    ask Screenshot interactive=true; choosing; type -k Escape
    check "Escape is the answer that it was not wanted" "$(answer)" 1
    sleep 1.2
    ask PickColor; choosing; type -k Escape
    check "for a colour too" "$(answer)" 1
    anew
    nothing "after the part of the portal has ended" ;;
allowed)
    ask Screenshot app=org.mgem.MadeUp.One
    wait_for 1 dialog; sleep 1
    check "the portal asks the person first" "$(dialog) $(capture)" "1 0"
    grim /mgem/.project/tools/check/tmp-portal-dialog.png 2> /dev/null
    point 780 450; click
    check "and is not in the picture itself" "$(answer > /dev/null; colour "$(picture)" 640 420) $(size "$(picture)")" \
        "204060 1280 x 720"
    ask Screenshot app=org.mgem.MadeUp.One
    check "one that was allowed gets the whole screen" "$(answer > /dev/null; size "$(picture)")" "1280 x 720"
    check "without a choice, and as it is" "$(colour "$(picture)" 400 300) $(colour "$(picture)" 1000 650)" \
        "204060 $(colour /tmp/all.png 1000 650)"
    hyprctl eval 'hl.dispatch(hl.dsp.focus({ window = "title:^one$" }))' > /dev/null
    ask Screenshot app=org.mgem.MadeUp.One target=8
    check "or the window in use" "$(answer > /dev/null; colour "$(picture)" 250 150) $(size "$(picture)" | cut -d' ' -f1)" \
        "204060 502"
    ask Screenshot app=org.mgem.MadeUp.One target=2; choosing
    check "but one that wants a choice gets that" "$(capture)" 1
    type -k Escape; check "which can be left" "$(answer)" 1
    before="$(kept)"
    allow org.mgem.MadeUp.Two no
    ask Screenshot app=org.mgem.MadeUp.Two; answer > /dev/null
    check "one that is refused gets nothing, and nobody is asked" "$(cat /tmp/answer) $(kept) $(dialog)" "2 $before 0"
    # The portal knows no version of a part that does not run, and then asks nobody and says so.
    anew
    ask Screenshot app=org.mgem.MadeUp.One; choosing
    check "where the portal has not asked, one that is allowed has the person choose" "$(capture) $(kept)" "1 0"
    type -k Escape; answer > /dev/null
    # What is allowed to one without an ID is allowed to all of those.
    anew; ask Screenshot interactive=true; ready; type -k Right; sleep 1; type -k Return; answer > /dev/null
    before="$(kept)"; allow "" yes
    ask Screenshot; ready
    check "one without an ID has the person choose" "$(capture) $(kept)" "1 $before"
    type -k Right; sleep 1; type -k Return
    check "and it gets what they choose" "$(answer > /dev/null; size "$(picture)")" "640 x 360" ;;
typing)
    # A hand that types, and one that clicks.
    (while :; do wtype -d 90 "one two "; wtype -k Return; done) & typist=$!
    for what in "Screenshot interactive=true" PickColor; do
        ask $what; choosing; sleep 4
        check "who types gives nothing away for $what" "$(cat /tmp/answer) $(layer mgem-capture)" " 1"
        type -k Escape; answer > /dev/null; anew
    done
    kill "$typist"; wait "$typist" 2> /dev/null
    (while :; do click; sleep 0.3; done) & clicker=$!
    for what in "Screenshot interactive=true" PickColor; do
        ask $what; choosing; lead 400 300; sleep 4
        check "nor does who clicks" "$(cat /tmp/answer) $(layer mgem-capture)" " 1"
        type -k Escape; answer > /dev/null; anew
    done
    kill "$clicker"; wait "$clicker" 2> /dev/null; sleep 0.5
    # Held from before the choice came up until it would listen, and pressed again.
    wtype -P space -s 3000 -p space -s 200 -k space & holding=$!
    sleep 0.5; ask PickColor; choosing; wait "$holding"; sleep 0.5
    check "nor a key that was held all the while" "$(cat /tmp/answer) $(layer mgem-capture)" " 1"
    type -k Escape; answer > /dev/null; anew
    ask Screenshot interactive=true; ready; type -k Return; type -k space; sleep 0.5
    check "Return and Space with nothing drawn give nothing" "$(cat /tmp/answer) $(layer mgem-capture)" " 1"
    wtype -k Right; wtype x; wtype -k Return; sleep 0.5
    check "and a letter begins the second anew" "$(cat /tmp/answer) $(layer mgem-capture)" " 1"
    sleep 1.4; wtype -k Up -s 200 -k Return; sleep 0.5
    check "nor does Return right after an arrow, as one repeats a command" "$(cat /tmp/answer) $(layer mgem-capture)" " 1"
    sleep 1.2; type -k Return
    check "after that Return gives what is marked" "$(answer > /dev/null; size "$(picture)")" "640 x 360"
    ask PickColor; ready; type -k Return
    check "and a colour" "$(answer)" "0 0.1255 0.2510 0.3765"
    # A hand on the keyboard of the one and a hand on the mouse of the other.
    hyprctl output create headless TWO > /dev/null; sleep 1
    hyprctl eval 'hl.dispatch(hl.dsp.cursor.move({ x = 1700, y = 300 }))' > /dev/null; sleep 0.3
    (while :; do wtype -d 90 "one two "; done) & typist=$!
    ask PickColor; wait_for 2 layer mgem-capture; sleep 2
    lead 400 300; sleep 0.3
    click; sleep 0.3
    check "one who types on one screen gives nothing away on another" "$(cat /tmp/answer) $(layer mgem-capture)" " 2"
    # The last words are typed to their end.
    kill "$typist"; wait "$typist" 2> /dev/null; sleep 2.4
    click
    check "until the hands are still" "$(answer | cut -d' ' -f1)" 0
    hyprctl output remove TWO > /dev/null; sleep 1
    ask Screenshot interactive=true; choosing; click right
    check "the right button leaves it at once" "$(answer)" 1
    mgem-screenshot part & choosing; type -k Return; sleep 1
    check "a picture of one's own waits for nothing, and Return takes the screen" \
        "$(size ~/Pictures/Screenshots/*.png)" "1280 x 720" ;;
closed)
    ask Screenshot interactive=true close=2; choosing
    check "there is a choice" "$(layer mgem-capture)" 1
    sleep 1.5; wait_for 0 layer mgem-capture
    check "which ends when it is taken back, without an answer" "$(answer) $(layer mgem-capture)" "closed 0"
    sleep 0.5; nothing "then"
    ask PickColor leave=2; choosing; sleep 1.5; wait_for 0 layer mgem-capture
    check "and when the program ends" "$(answer) $(layer mgem-capture)" " 0"
    sleep 0.5; nothing "of that"
    anew
    ask Screenshot interactive=true; choosing
    kill -KILL "$(running xdg-desktop-portal)"; sleep 0.5; wait_for 0 layer mgem-capture
    check "and when the portal does" "$(layer mgem-capture)" 0
    sleep 0.5; nothing "of that either"
    kill "$asking"; anew
    ask Screenshot interactive=true; choosing
    kill -KILL "$(running mgem-screenshot-portal)"; sleep 0.5; wait_for 0 layer mgem-capture
    check "when its part is killed the answer is that it has failed" "$(answer) $(layer mgem-capture)" "2 0"
    ask Screenshot interactive=true; choosing
    kill -KILL "$(processes apps/capture.qml)"
    check "so it is when the choice is killed" "$(answer)" 2
    anew
    ask Screenshot interactive=true; choosing
    kill -STOP "$(processes apps/capture.qml)"
    check "and when it hangs" "$(answer)" 2
    sleep 0.5; nothing "of what hung" ;;
busy)
    ask Screenshot interactive=true; ready
    first=$asking; mv /tmp/answer /tmp/first
    ask PickColor; check "a second program is refused" "$(answer)" 2
    sleep 2.5
    ask Screenshot interactive=true; check "also later" "$(answer)" 2
    check "and the first goes on" "$(capture) $(layer mgem-capture)" "1 1"
    lead 180 130; drag 180 130 480 330; wait "$first"
    check "to its picture" "$(size "$(sed -n 's/^0 file:\/\///p' /tmp/first)")" "300 x 200"
    mgem-screenshot part & choosing; sleep 2.5
    ask Screenshot interactive=true
    check "while the person takes one, a program is refused" "$(answer)" 2
    sleep 1.5
    ask PickColor; answer > /dev/null; sleep 0.5
    check "and does not end theirs" "$(cat /tmp/answer) $(capture) $(layer mgem-capture)" "2 1 1"
    lead 180 130; drag 180 130 480 330; sleep 1.5
    check "which is saved" "$(ls ~/Pictures/Screenshots | wc -l) $(kept)" "1 1"
    anew
    # The key is the person's own.
    ask Screenshot interactive=true; choosing; sleep 2; type -k Print
    check "Print leaves the choice of a program" "$(answer) $(ls ~/Pictures/Screenshots | wc -l)" "1 1" ;;
flood)
    end=$((SECONDS + 24)) choices=0
    while [ "$SECONDS" -lt "$end" ]; do
        ask Screenshot interactive=true
        for _ in $(seq 20); do
            kill -0 "$asking" 2> /dev/null || break
            if [ "$(layer mgem-capture)" = 1 ]; then choices=$((choices + 1)); sleep 0.4; type -k Escape; break; fi
            sleep 0.1
        done
        wait "$asking"
    done
    check "one that asks all the time gets a few choices" "$([ "$choices" -ge 2 ] && [ "$choices" -le 4 ] && echo few)" few
    type -k Print; choosing
    check "and the person's own are as ever" "$(layer mgem-capture)" 1
    type -k Escape ;;
print)
    allow org.mgem.MadeUp.One yes
    # The portal knows the version of the part once it runs, and then that it is allowed.
    ask PickColor; choosing; type -k Escape; answer > /dev/null
    (while :; do timeout 20 python3 -I "$asker" Screenshot app=org.mgem.MadeUp.One >> /tmp/flood 2>&1; done) &
    flood=$!
    sleep 2
    for _ in 1 2 3 4; do type -M logo -k Print -m logo; sleep 2.2; done
    check "no Print is lost" "$(ls ~/Pictures/Screenshots | wc -l)" 4
    mkdir /tmp/held
    check "nor what the Screenshot window wants" \
        "$(MGEM_HOLD=/tmp/held mgem-screenshot screen | sed 1q | grep -c /tmp/held/)" 1
    kill "$flood"
    check "and the program had its own" "$([ "$(grep -c '^0 file' /tmp/flood)" -gt 8 ] && echo many)" many
    sleep 3; rm ~/Pictures/Screenshots/*
    # One that hangs is ended after some five seconds.
    MGEM_HOLD=/tmp/held MGEM_FOR=org.mgem.MadeUp.One mgem-screenshot screen > /dev/null &
    hanging=; until [ -n "$hanging" ]; do hanging=$(processes apps/capture.qml); done
    until [ -s "$XDG_RUNTIME_DIR/mgem-capture/alive" ]; do :; done
    kill -STOP "$hanging"; sleep 0.3
    check "a program's picture hangs" "$(capture)" 1
    type -M logo -k Print -m logo; sleep 9
    check "the person's own comes after it" "$(ls ~/Pictures/Screenshots | wc -l)" 1
    # As one does that takes so many seconds.
    taking() { flock "$1" sh -c 'echo soon > "$0"; exec sleep "$1"' "$1" "$2"; }
    taking "$XDG_RUNTIME_DIR/mgem-capture.lock" 7 &
    sleep 0.3; type -M logo -k Print -m logo; sleep 9
    check "also when that took seven seconds" "$(ls ~/Pictures/Screenshots | wc -l)" 2
    before=$(notices)
    taking "$XDG_RUNTIME_DIR/mgem-capture.lock" 11 &
    sleep 0.3; type -M logo -k Print -m logo; sleep 9
    check "and one that waited for nothing is told of" "$(($(notices) - before)) $(ls ~/Pictures/Screenshots | wc -l)" \
        "1 2" ;;
locked)
    allow org.mgem.MadeUp.One yes
    question
    ask Screenshot interactive=true
    check "none while a password is asked for" "$(answer)" 2
    ask Screenshot app=org.mgem.MadeUp.One
    check "nor for one that is allowed" "$(answer)" 2
    kill "$question"; wait_for 0 layer mgem-password
    anew
    ask Screenshot interactive=true; choosing
    mgem-lock wait; sleep 1
    check "the lock ends a choice" "$(answer) $(capture) $(hyprctl -j locked | jq .locked)" "2 0 true"
    anew
    ask PickColor; check "and there is none under it" "$(answer)" 2
    ask Screenshot app=org.mgem.MadeUp.One
    check "also where it is allowed" "$(answer) $(kept)" "2 0"
    type "open sesame" -k Return; sleep 2
    check "nothing comes up after it" "$(hyprctl -j locked | jq .locked) $(capture) $(layer mgem-capture) $(kept)" \
        "false 0 0 0" ;;
direct)
    # It has to run.
    ask Screenshot interactive=true; choosing; type -k Escape; answer > /dev/null
    sleep 1.2
    for method in Screenshot PickColor; do
        ask "$method" "direct=$part" app=org.mgem.MadeUp.One
        check "$method is refused to all but the portal" "$(answer)" org.freedesktop.DBus.Error.AccessDenied
    done
    nothing "of it" ;;
*) sed -n '4,/^set/s/^# \{0,1\}//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
