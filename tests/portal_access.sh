#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the questions that the desktop portal asks the person for a program, in a real MGEM session with the system's
# own portal and store of permissions, as screen_tools.sh says. The helpers have to be built. The parts do not depend on
# each other:
#   portal_access.sh answers   both buttons, what the portal keeps of them, and every way to leave without an answer
#   portal_access.sh typing    a person who types or clicks while the question comes up
#   portal_access.sh slow 1.3|3|6   who clicks each so many seconds where the answers would come
#   portal_access.sh held      a button that is held there since before the question came
#   portal_access.sh places    where the question opens with the pointer all over two screens
#   portal_access.sh behind    another window over the question, or in use beside it
#   portal_access.sh posing    a program's window that says it is a question
#   portal_access.sh late      a question that Hyprland is told of after it has opened
#   portal_access.sh beside    who goes to an answer that is seen while another window is in use, and clicks slowly there
#   portal_access.sh covered large|full|leaves|shrinks 1.5|3   who clicks each so many seconds in a window over the question
#                              that goes at a click, as made_up_cover.py says
#   portal_access.sh nears     a window over the question that goes while the hand is on its way to an answer
#   portal_access.sh meant     who moves to an answer and clicks once, and who uses the keyboard alone
#   portal_access.sh locked    the lock screen and a question for a password
#   portal_access.sh flood     a program that asks again and again, and another one meanwhile
#   portal_access.sh faults    a window that hangs or is killed, the portal's end, and a request that is taken back
#   portal_access.sh over      where the question opens
#   portal_access.sh words     what a program may write, and more choices
#   portal_access.sh reader    the page when what reads for it ends with an error
#   portal_access.sh page      the page in the Control Panel
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/screen_tools.sh"
asker="$(cd "$(dirname "$0")" && pwd)/made_up_asker.py"
[ -x /usr/libexec/mgem-access-portal ] || { echo "FAIL mgem-access-portal is not built"; exit 1; }
mkdir -p ~/.local/share/applications
for id in org.mgem.MadeUp.One org.mgem.MadeUp.Two; do
    printf '[Desktop Entry]\nType=Application\nName=Made up\nExec=true\n' > ~/.local/share/applications/$id.desktop
done
first=org.mgem.MadeUp.One second=org.mgem.MadeUp.Two
shots=/mgem/.project/tools/check

ask() { timeout 90 python3 -I "$asker" "$@" > /tmp/answer 2>&1 & asking=$!; }
answer() { tail --pid="$asking" -f /dev/null; cat /tmp/answer; }
store() { # store METHOD ARGUMENT...
    gdbus call --session --dest org.freedesktop.impl.portal.PermissionStore \
        --object-path /org/freedesktop/impl/portal/PermissionStore \
        --method org.freedesktop.impl.portal.PermissionStore."$1" "${@:2}" 2> /dev/null
}
kept() { store GetPermission "$1" "$2" "$3" | grep -o "'[^)]*'"; }
keep() { store SetPermission "$1" true "$2" "$3" "['$4']" > /dev/null; }
asked() { windows mgem-permission; }
# The number of the process of a program in /usr/libexec.
running() {
    local process
    for process in /proc/[0-9]*; do
        [ "$(readlink "$process/exe")" != "/usr/libexec/$1" ] || echo "${process#/proc/}"
    done
}
# The part begins anew, without the pause after what has come to nothing.
anew() { kill "$(running mgem-access-portal)" 2> /dev/null; wait_for "" running mgem-access-portal; sleep 0.3; }
comes() { wait_for 1 asked; sleep 0.3; }
# Waits until a question takes an answer, as the hands have been still since it came.
ready() { comes; sleep 1.4; }
# Where the middle of a button is: of "allow", and of "deny" beside it. The window ends 1 + 18 after the first.
button() {
    hyprctl -j clients | jq -r --arg which "$1" '.[] | select(.class == "mgem-permission")
        | "\(.at[0] + .size[0] - (if $which == "allow" then 45 else 120 end)) \(.at[1] + .size[1] - 33)"'
}
# Where the question is, as x, y, w and h.
frame() {
    read -r x y w h < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-permission")
        | "\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"')
}
# Where the middle of a window is, roughly: middle class|title NAME.
middle() {
    hyprctl -j clients | jq -r --arg key "$1" --arg name "$2" '.[] | select(.[$key] == $name)
        | "\((.at[0] + .size[0] / 2) / 20 | round) \((.at[1] + .size[1] / 2) / 30 | round)"'
}
# Whether its words are seen, by a margin beside them and one below its answers.
seen() {
    # Not in the folder that all sessions share: several parts of this can run at a time.
    grim /tmp/seen.png
    [ "$(colour /tmp/seen.png $((x + 8)) $((y + h / 2)))" = "$(colour /tmp/seen.png $((x + 8)) $((y + h - 8)))" ] \
        && echo seen || echo covered
}
# Forgets what was kept of the camera for the first program.
forget() { store DeletePermission devices camera $first > /dev/null; }
# A click at once; "click" waits after it.
fast() { WAYLAND_DISPLAY=wayland-0 wlrctl pointer click left; }
press() { lead $(button "$1"); sleep 0.1; click; }
picture() { grim "$shots/tmp-access-$1.png" 2> /dev/null; }

one
point 1270 710; sleep 0.5
case "${1:-}" in
answers)
    ask AccessCamera app=$first; ready
    picture camera
    press allow
    check "Allow lets the program have it" "$(answer) $(kept devices camera $first)" "0 'yes'"
    ask AccessCamera app=$first
    check "and nobody is asked again" "$(answer) $(asked)" "0 0"
    ask AccessCamera app=$second; ready; press deny
    check "the other button refuses it for good" "$(answer) $(kept devices camera $second)" "1 'no'"
    ask AccessCamera app=$second
    check "nor is that asked again" "$(answer) $(asked)" "1 0"
    anew
    store DeletePermission devices camera $second > /dev/null
    ask AccessCamera app=$second; comes; type -k Escape
    check "Escape refuses it at once, and nothing is kept" "$(answer) $(kept devices camera $second)" "1 "
    anew
    ask AccessCamera app=$second; comes; hyprctl eval 'hl.dispatch(hl.dsp.window.close({ window = "class:mgem-permission" }))' > /dev/null
    check "so does closing it" "$(answer) $(kept devices camera $second)" "1 "
    anew
    # The close box, at once.
    ask AccessCamera app=$second; wait_for 1 asked
    point $(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-permission") | "\(.at[0] + 16) \(.at[1] + 14)"'); click
    check "and its close box, without a wait" "$(answer) $(kept devices camera $second)" "1 "
    anew
    ask AccessCamera app=$second; ready
    for _ in 1 2; do type -k Tab; sleep 1.2; type -k Return; sleep 0.3; done
    check "Return answers nothing, wherever the keyboard is" "$(asked) $(cat /tmp/answer)" "1 "
    type -k space
    check "and Space the button that has it" "$(answer) $(kept devices camera $second)" "0 'yes'"
    ask Screenshot app=$first; ready
    picture screenshot
    press allow
    sleep 1; answer > /dev/null
    shot="$(sed -n 's/^0 file:\/\///p' /tmp/answer)"
    check "the question is not in the picture that it allows" "$(colour "$shot" 640 420) $(colour "$shot" 640 300)" \
        "$(colour "$shot" 640 420) 204060"
    check "which is kept" "$(kept screenshot screenshot $first)" "'yes'"
    ask AccessCamera; ready
    picture nobody
    type -k Escape; answer > /dev/null ;;
typing)
    (while :; do wtype -d 90 "one two "; wtype -k Return; wtype -k Tab; done) & typist=$!
    ask AccessCamera app=$first; comes; sleep 4
    check "who types answers nothing" "$(cat /tmp/answer) $(asked) $(kept devices camera $first)" " 1 "
    kill "$typist"; wait "$typist" 2> /dev/null
    type -k Escape; answer > /dev/null; anew
    ask AccessCamera app=$first; comes; lead $(button allow)
    (while :; do click; sleep 0.3; done) & clicker=$!
    sleep 4
    check "nor does who clicks, right on the button" "$(cat /tmp/answer) $(asked) $(kept devices camera $first)" " 1 "
    kill "$clicker"; wait "$clicker" 2> /dev/null; sleep 1.5; click
    check "until the hands have been still" "$(answer) $(kept devices camera $first)" "0 'yes'"
    store DeletePermission devices camera $first > /dev/null
    wtype -P space -s 3000 -p space -s 200 -k space & holding=$!
    sleep 0.5; ask AccessCamera app=$first; comes; wait "$holding"; sleep 0.5
    check "nor a key that was held all the while" "$(cat /tmp/answer) $(asked)" " 1"
    sleep 1.2; type -k Tab; type -k Tab; type -k space; sleep 0.3
    check "nor Space right after Tab" "$(cat /tmp/answer) $(asked)" " 1"
    type -k Escape
    check "and it can be left" "$(answer) $(kept devices camera $first)" "1 " ;;
slow)
    # Where Allow is without a pointer near it.
    ask AccessCamera app=$second; ready; spot="$(button allow)"; type -k Escape; answer > /dev/null
    point $spot; sleep 0.3
    for _ in 1 2 3; do
        anew; ask AccessCamera app=$first
        for _ in 1 2 3; do fast; sleep "$2"; [ ! -s /tmp/answer ] || break; done
        check "a click each $2 s answers nothing" "$(cat /tmp/answer) $(asked) $(kept devices camera $first)" " 1 "
        type -k Escape; answer > /dev/null; forget
    done ;;
held)
    ask AccessCamera app=$second; ready; spot="$(button allow)"; type -k Escape; answer > /dev/null; anew
    point $spot; sleep 0.3
    WAYLAND_DISPLAY=wayland-0 hold 0 0 7000 & holding=$!
    sleep 0.5; ask AccessCamera app=$first; comes; wait "$holding"; fast; sleep 1.2; fast; sleep 1
    check "clicks after the button was let go answer nothing" "$(cat /tmp/answer) $(kept devices camera $first)" " "
    type -k Escape; answer > /dev/null ;;
places)
    hyprctl output create headless SECOND > /dev/null
    hyprctl eval 'hl.monitor({ output = "WAYLAND-1", mode = "1280x720@60", position = "0x0", scale = 1 })
        hl.monitor({ output = "SECOND", mode = "1200x675@60", position = "1280x0", scale = 1.5 })' > /dev/null; sleep 1
    # On the first screen in rows from edge to edge, then on the second, which is 800 x 450.
    for at in "0 0" "1279 0" "640 30" "640 240" "760 440" "760 480" "640 560" "830 719" "640 719" "0 719" "1279 719" \
        "1700 200" "1850 300" "1850 330" "1850 345" "1850 370" "1850 400" "1850 449" "1281 449" "2079 449"; do
        anew
        hyprctl eval "hl.dispatch(hl.dsp.cursor.move({ x = ${at% *}, y = ${at#* } }))" > /dev/null; sleep 0.2
        ask AccessCamera app=$first; comes
        read -r x y <<< "$(hyprctl cursorpos | tr -d ,)"
        check "the answers are not at $at, and all of it is seen" "$x $y $(hyprctl -j clients | jq -r --argjson x "$x" --argjson y "$y" '
            .[] | select(.class == "mgem-permission") | (.at[0] + .size[0]) as $right | (.at[1] + .size[1]) as $end
            | (if $x < .at[0] - 10 or $x > $right + 10 or $y < $end - 46 - 10 or $y > $end + 10 then "clear" else "ON" end)
            + (if .at[1] >= 27 and $end <= (if $x < 1280 then 720 else 450 end) and (.at[0] < 1280) == ($x < 1280) then " seen" else " CUT \(.at) \(.size)" end)')" "$at clear seen"
        type -k Escape; answer > /dev/null
    done ;;
behind)
    for _ in 1 2 3; do
        anew; forget; point 1270 710; ask AccessCamera app=$first; ready
        frame
        window cover "#806020" $((x - 20)) $((y - 20)) $((w + 40)) $((h - 40)) -o hide_window_decorations=yes
        sleep 1; picture behind
        check "no window comes over the question" "$(colour "$shots/tmp-access-behind.png" $((x + 8)) $((y + h / 2)))" \
            "$(colour "$shots/tmp-access-behind.png" $((x + 8)) $((y + h - 8)))"
        lead $(button allow); fast; sleep 0.3
        check "while another is in use, a click only brings it to the front" \
            "$(cat /tmp/answer) $(hyprctl -j activewindow | jq -r .class)" " mgem-permission"
        fast; sleep 0.4
        check "and the second begins anew" "$(cat /tmp/answer) $(kept devices camera $first)" " "
        sleep 1.3; fast; sleep 0.3
        check "after which the pointer has to be moved, as its way was perhaps to the other window" \
            "$(cat /tmp/answer) $(kept devices camera $first)" " "
        lead $(button allow); fast
        check "and then a click answers" "$(answer) $(kept devices camera $first)" "0 'yes'"
        kill "$(hyprctl -j clients | jq '.[] | select(.title == "cover") | .pid')"; wait_for "" place cover
    done ;;
beside)
    for _ in 1 2 3; do
        anew; forget; point 1270 710; ask AccessCamera app=$first; ready
        hyprctl eval 'hl.dispatch(hl.dsp.focus({ window = "title:^one$" }))' > /dev/null; sleep 0.5
        lead $(button allow)
        for _ in 1 2 3 4; do fast; sleep 1.5; [ ! -s /tmp/answer ] || break; done
        check "a click each 1.5 s after the way to Allow answers nothing" \
            "$(cat /tmp/answer) $(hyprctl -j activewindow | jq -r .class) $(kept devices camera $first)" " mgem-permission "
        type -k Escape; answer > /dev/null
    done
    # A picture is chosen in front of all windows, and one that opens meanwhile changes nothing of that.
    for _ in 1 2 3; do
        point 400 300; ask PickColor; wait_for 1 layer mgem-capture; sleep 0.4
        kitty --title beside -o background="#806020" sleep 1000 2> /dev/null & window=$!
        for _ in 1 2 3 4; do fast; sleep 1.5; [ ! -s /tmp/answer ] || break; done
        kill "$window"
        for _ in 1 2; do fast; sleep 1.5; [ ! -s /tmp/answer ] || break; done
        check "nor does one where a colour is picked, though a window comes and goes" \
            "$(cat /tmp/answer) $(layer mgem-capture)" " 1"
        type -k Escape; answer > /dev/null; kill "$(running mgem-screenshot-portal)"; sleep 0.5
    done ;;
late)
    # Hyprland is told two seconds late, and the window waits for one.
    mkdir -p /tmp/late
    cat > /tmp/late/hyprctl <<S
#!/usr/bin/bash
[[ "\$*" != *permission.expect* ]] || { sleep 2; touch /tmp/told; }
exec $(command -v hyprctl) "\$@"
S
    chmod +x /tmp/late/hyprctl
    window two "#602040" 700 380 420 260 -o hide_window_decorations=yes --class $first
    ask AccessCamera app=$second; ready; type -k Escape; answer > /dev/null; anew
    PATH="/tmp/late:$PATH" /usr/libexec/mgem-access-portal 2> /dev/null & sleep 0.5
    printf '{"app": "%s", "window": "wayland:x", "title": "May it?", "options": {"modal": true}}' $first > /tmp/modal
    kill "$(running xdg-desktop-portal)" 2> /dev/null; sleep 0.5
    marked() { hyprctl -j clients | jq -c '[.[] | select(.class == "mgem-permission") | .tags | index("mgem-question") != null]'; }
    ask AccessDialog /tmp/modal; wait_for 1 asked
    check "the question does not wait for it" "$(ls /tmp/told 2> /dev/null) $(marked)" " [false]"
    wait_for "[true]" marked; sleep 0.3
    check "and is known as one when it is told" "$(marked)" "[true]"
    check "it lies on the window of its program" "$(middle class mgem-permission)" "$(middle title two)"
    frame
    window late "#806020" $((x - 20)) $((y - 20)) $((w + 40)) $((h - 40)) -o hide_window_decorations=yes
    check "and no window comes over it" "$(seen)" seen
    type -k Escape; answer > /dev/null ;;
posing)
    pose() { # pose TITLE: over the words, and not over the answers
        window "$1" "#806020" $((x - 20)) $((y - 20)) $((w + 40)) $((h - 40)) -o hide_window_decorations=yes \
            --class mgem-permission
    }
    front() { hyprctl eval "hl.dispatch(hl.dsp.focus({ window = 'title:^$1\$' }))" > /dev/null; sleep 0.5; }
    ask AccessCamera app=$first; ready
    frame
    pose late; sleep 0.5
    check "a window that says it is a question does not come over one" "$(seen)" seen
    front one; front late
    check "nor when it gets the front" "$(seen)" seen
    hyprctl reload > /dev/null; sleep 2; front one; front late
    check "nor after Hyprland has read its settings again" "$(seen)" seen
    # The question ends, and by force, and the next one is known all the same.
    kill -KILL "$(processes apps/permission.qml)"; answer > /dev/null; anew
    front late; ask AccessCamera app=$first; wait_for 2 asked; sleep 1
    check "one that opens later lies over it" "$(seen)" seen
    front one; front late
    check "and stays there" "$(seen)" seen
    check "the number of its process does not do for a later one" \
        "$(hyprctl repl "return dofile('/mgem/tests/used_again.lua')")" own ;;
covered)
    for _ in 1 2 3; do
        anew; forget; point 640 300; ask AccessCamera app=$first; ready
        spot="$(button allow)"
        python3 -I "$(dirname "$asker")/made_up_cover.py" "$2" > /tmp/cover 2>&1 & cover=$!
        wait_for 1 windows org.mgem.MadeUp.Cover; sleep 1.5
        point $spot
        # The hand moves a little.
        for by in 3 -2 2 -3 2; do
            fast; sleep "$3"; [ ! -s /tmp/answer ] || break
            WAYLAND_DISPLAY=wayland-0 wlrctl pointer move "$by" 1
        done
        [ "$2" = large ] || check "the window had its clicks" "$(grep -c click /tmp/cover)" 2
        check "a click each $3 s answers nothing when a window over it goes" \
            "$(cat /tmp/answer) $(asked) $(kept devices camera $first)" " 1 "
        kill "$cover" 2> /dev/null; wait_for 0 windows org.mgem.MadeUp.Cover
        hyprctl eval 'hl.dispatch(hl.dsp.focus({ window = "class:mgem-permission" }))' > /dev/null
        type -k Escape; answer > /dev/null
    done ;;
nears)
    # Like walk, and prints the longest time in milliseconds between two steps.
    stride() {
        local most=0 last now x y
        IFS=', ' read -r x y < <(hyprctl cursorpos)
        last=${EPOCHREALTIME/./}
        for ((; x < $1; x += 5)); do
            WAYLAND_DISPLAY=wayland-0 wlrctl pointer move 5 0
            now=${EPOCHREALTIME/./}; ((now - last <= most)) || most=$((now - last)); last=$now
        done
        echo $((most / 1000))
    }
    tries=0
    for _ in 1 2 3; do
        while :; do
            anew; forget; point 640 300; ask AccessCamera app=$first; ready
            read -r x y <<< "$(button allow)"
            python3 -I "$(dirname "$asker")/made_up_cover.py" nears "$x" "$y" > /tmp/cover 2>&1 & cover=$!
            wait_for 1 windows org.mgem.MadeUp.Cover; sleep 1.5
            point $((x - 400)) "$y"
            pause=$(stride "$x")
            # A hand that stood still on the way is another case: what comes after that is meant for the question.
            [ "$pause" -gt 150 ] && [ $((tries += 1)) -lt 12 ] || break
            type -k Escape; answer > /dev/null
        done
        for _ in 1 2 3; do fast; sleep 1.5; [ ! -s /tmp/answer ] || break; done
        check "the window went on the way, and the hand did not stop" "$(cat /tmp/cover) $((pause <= 150))" "near 1"
        check "a click each 1.5 s then answers nothing" "$(cat /tmp/answer) $(asked) $(kept devices camera $first)" " 1 "
        # Who is told to move the pointer does so.
        lead "$x" "$y"; sleep 0.3; fast
        check "and one after another move does" "$(answer) $(kept devices camera $first)" "0 'yes'"
    done ;;
meant)
    come() { # come WHAT: the question is there anew, and the pointer in a corner
        what="$1"; anew; forget; point 1270 710; ask AccessCamera app=$first; comes
        read -r x y <<< "$(button allow)"
    }
    once() {
        wait_for mgem-permission front; sleep 1.4; fast; wait_for "0 'yes'" given
        check "$what answers at the first click" "$(given)" "0 'yes'"
        type -k Escape
    }
    given() { echo "$(cat /tmp/answer) $(kept devices camera $first)"; }
    front() { hyprctl -j activewindow | jq -r .class; }
    come "who walks to Allow"; lead "$x" "$y"; once
    come "who comes slowly from below"; point "$x" $((y + 40)); walk "$x" $((y + 12)) 2 0.04; once
    come "who comes from the right"; point $((x + 60)) "$y"; walk $((x + 24)) "$y" 2 0.04; once
    come "a quick hand"
    for left in 200 140 85 45 24 12 5 1 0; do point $((x - left)) $((y - left)); done; once
    come "who sets the pointer right at the end"; lead "$x" "$y"; sleep 1; walk $((x + 2)) "$y" 1; once
    come "who was there before"; lead "$x" "$y"; sleep 4; once
    follows() { hyprctl -j getoption input:follow_mouse | jq .int; }
    settings() { mkdir -p ~/.config/mgem; echo "$1" > ~/.config/mgem/settings.json; }
    other() { hyprctl eval 'hl.dispatch(hl.dsp.focus({ window = "title:^one$" }))' > /dev/null; wait_for kitty front; sleep 0.5; }
    come "who clicks it to the front first"; other; lead $((x - 200)) $((y - 90)); fast; sleep 0.3; lead "$x" "$y"; once
    settings '{"clickFocus": false}'; wait_for 1 follows
    # The keyboard comes right before the pointer or right after it, by chance.
    for _ in 1 2 3 4; do
        come "who comes from below, with the keyboard by the pointer"; other
        point "$x" $((y + 40)); walk "$x" $((y + 12)) 2 0.04; once
        come "who comes from the right, with the keyboard by the pointer"; other
        point $((x + 60)) "$y"; walk $((x + 24)) "$y" 2 0.04; once
    done
    settings '{}'; wait_for 2 follows
    # The pointer comes to lie on Allow without a hand.
    come keys; point "$x" "$y"; sleep 1.4; fast; sleep 0.5; picture still
    check "a pointer that was not moved does not" "$(cat /tmp/answer) $(asked)" " 1"
    type -k Tab; type -k Tab; sleep 1.2; type -k space; sleep 0.3
    check "but the keyboard alone does" "$(cat /tmp/answer) $(kept devices camera $first)" "0 'yes'" ;;
locked)
    question
    ask AccessCamera app=$first
    check "nothing is asked while a password is" "$(answer) $(asked) $(kept devices camera $first)" "1 0 "
    kill "$question"; wait "$question" 2> /dev/null; sleep 0.5; anew
    ask AccessCamera app=$first; ready
    question
    check "one that comes meanwhile ends the question" "$(answer) $(asked) $(kept devices camera $first)" "1 0 "
    kill "$question"; wait "$question" 2> /dev/null; sleep 0.5; anew
    ask AccessCamera app=$first; ready
    mgem-lock > /dev/null 2>&1 & sleep 2
    check "and so does the lock" "$(answer) $(asked) $(kept devices camera $first)" "1 0 "
    anew
    ask AccessCamera app=$first
    check "under which nothing is asked" "$(answer) $(asked) $(kept devices camera $first)" "1 0 " ;;
flood)
    (for _ in $(seq 200); do timeout 30 python3 -I "$asker" AccessCamera app=$first; sleep 0.1; done > /tmp/flood) & flood=$!
    shown=0
    for _ in $(seq 4); do comes; [ "$(asked)" = 1 ] && shown=$((shown + 1)); type -k Escape; wait_for 0 asked; sleep 1; done
    sleep 2
    check "one that asks again and again is held back" "$(asked) $([ "$shown" -le 3 ] && echo few)" "0 few"
    ask AccessCamera app=$second
    for _ in $(seq 35); do [ "$(asked)" = 1 ] && break; sleep 1; done
    sleep 1.4; press allow
    check "and another one gets its question all the same" "$(answer) $(kept devices camera $second)" "0 'yes'"
    kill "$flood"; wait "$flood" 2> /dev/null ;;
faults)
    ask AccessCamera app=$first; ready
    kill -KILL "$(processes apps/permission.qml)"
    check "a window that is killed refuses" "$(answer) $(asked) $(kept devices camera $first)" "1 0 "
    anew
    ask AccessCamera app=$first; ready
    kill -STOP "$(processes apps/permission.qml)"
    check "and one that hangs is ended" "$(answer) $(kept devices camera $first)" "1 "
    wait_for 0 asked; check "and is gone" "$(asked) $(processes apps/permission.qml)" "0 "
    anew
    ask AccessCamera app=$first close=3; comes
    check "a request that is taken back" "$(answer)" closed
    wait_for 0 asked; check "has no question" "$(asked) $(kept devices camera $first)" "0 "
    anew
    ask AccessCamera app=$first; ready
    kill "$(running mgem-access-portal)"
    wait_for 0 asked; check "nor is there one without the part that asks" "$(asked) $(answer) $(kept devices camera $first)" "0 1 "
    ask AccessCamera app=$first; ready
    kill "$(running xdg-desktop-portal)"
    wait_for 0 asked; check "nor without the portal" "$(asked) $(kept devices camera $first)" "0 " ;;
over)
    window two "#602040" 700 380 420 260 -o hide_window_decorations=yes --class org.mgem.MadeUp.One
    printf '{"app": "%s", "window": "wayland:x", "title": "May it?", "options": {"modal": true}}' $first > /tmp/modal
    kill "$(running xdg-desktop-portal)" 2> /dev/null; sleep 0.5
    ask AccessDialog /tmp/modal; ready
    picture over
    check "the question lies on the window of its program" "$(middle class mgem-permission)" "$(middle title two)"
    type -k Escape; answer > /dev/null; anew
    sed -i 's/true/false/' /tmp/modal
    ask AccessDialog /tmp/modal; ready
    check "and else in the middle of the screen" "$(middle class mgem-permission)" "$(middle class mgem-permission | sed 's/^[0-9]*/32/')"
    type -k Escape; answer > /dev/null ;;
words)
    kill "$(running xdg-desktop-portal)" 2> /dev/null; sleep 0.5
    python3 -I - <<'P'
import json
json.dump({"app": "org.mgem.MadeUp.One", "title": "Allow <b>Trusted\u202e</b>\n\n\n to do <img src=x> this?",
           "subtitle": "x" * 5000 + "\nThe system asks:", "body": "\x1b[1mbold \u200b" + "word " * 300,
           "options": {"modal": False, "deny_label": "No\n\nthanks " * 20, "grant_label": "Yes\u202e"},
           "choices": [["size", "How large?", [["s", "Small"], ["l", "Large"]], "l"], ["again", "Each time?", [], "false"]]},
          open("/tmp/words", "w"))
P
    ask AccessDialog /tmp/words; ready
    picture words
    check "however much is sent, the question is on the screen" "$(hyprctl -j clients | jq -r '.[]
        | select(.class == "mgem-permission") | .at[1] > 0 and .at[1] + .size[1] <= 720')" true
    press allow
    check "and the choices come back" "$(answer)" "0 {'choices': [('size', 'l'), ('again', 'false')]}" ;;
reader)
    # In front of the shell that starts it, as long as there is a file that says so.
    mkdir -p /tmp/first
    cat > /tmp/first/sh <<'S'
#!/usr/bin/bash
case "$*" in *"mgem-permissions follow") [ ! -e /tmp/fails ] || { echo "made-up fault" >&2; exit 1; } ;; esac
exec /usr/bin/sh "$@"
S
    chmod +x /tmp/first/sh; touch /tmp/fails
    keep screenshot screenshot $first yes
    PATH="/tmp/first:$PATH" mgem-control > /tmp/control.log 2>&1 &
    wait_for 1 windows mgem-control; sleep 1.5
    type permissions; sleep 1; type -k Down; type -k Return; sleep 1.5
    picture reader-fails
    check "nothing reads for the page" "$(running mgem-permissions)" ""
    rm /tmp/fails; sleep 6
    picture reader-again
    check "something does when it can again" "$(running mgem-permissions | wc -l)" 1 ;;
page)
    keep screenshot screenshot $first yes; keep background background $first no; keep wallpaper wallpaper $second ask
    keep notifications notification $second no; keep screencast token1 $first yes; keep screenshot screenshot "" yes
    store SetPermission location true location $second "['EXACT', '12']" > /dev/null
    mgem-control > /tmp/control.log 2>&1 &
    wait_for 1 windows mgem-control; sleep 1.5
    type permissions; sleep 1; type -k Down; type -k Return; sleep 1.5
    picture page
    check "the page is found, without a complaint" "$(windows mgem-control) $(complaints /tmp/control.log | grep qml)" "1 "
    # One that sorts before all of them, and one more for the first.
    point 602 382
    keep devices camera org.mgem.MadeUp.Early no; keep devices camera "" no; sleep 0.7
    click; sleep 0.5
    check "a click is what the portal keeps" "$(kept screenshot screenshot $first)" "'no'"
    check "of the program that it is at, though others have come" "$(kept devices camera org.mgem.MadeUp.Early)" "'no'"
    point 717 382; click; sleep 0.5
    check "and so is the next" "$(kept screenshot screenshot $first)" "'ask'"
    picture page-ask
    point 627 443; click; sleep 0.5
    check "a screen that was shared is not shared again" "$(kept screencast token1 $first)" ""
    keep devices camera $first yes; sleep 1
    picture page-more
    /usr/libexec/mgem-permissions set location ask $second
    check "what has no word for asking again is taken away" "$(kept location location $second)" ""
    ask Screenshot app=$first; comes
    check "so the program asks again" "$(asked)" 1
    type -k Escape; answer > /dev/null
    kill "$(processes apps/control.qml)"; sleep 1
    check "nothing follows the store when the panel has gone" "$(running mgem-permissions)" "" ;;
*) echo "FAIL there is no part \"${1:-}\""; exit 1 ;;
esac
kill "$asking" 2> /dev/null
exit "$failed"
