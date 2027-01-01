#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how a program shares the screen by way of the desktop portal, in a real MGEM session with PipeWire, the
# system's own portal and Hyprland's, as screen_tools.sh says. made_up_sharer.py is the program. The helpers have to be
# built. The parts do not depend on each other:
#   portal_share.sh looks [dark]  the window with its tabs and the menu, for pictures of them
#   portal_share.sh choose     a screen and windows, and every way to leave without sharing
#   portal_share.sh part 1|1.6 a part of a screen, with so many pixels to a unit
#   portal_share.sh typing     a person who types or clicks while the window comes up
#   portal_share.sh next       the next time without a question, and taking that back
#   portal_share.sh locked     the lock, a question for a password, and another person at the computer
#   portal_share.sh stuck      the lock while the part or Hyprland's portal hangs
#   portal_share.sh bar        what the menu bar shows and ends
#   portal_share.sh goes       a window that is closed while it is shared, or before
#   portal_share.sh screens    two screens, and one that goes while it is shared
#   portal_share.sh files      a file that is chosen for a program while the screen is shared, and the lock
#   portal_share.sh strip      the same in Strip, with windows beyond the edge of the screen
#   portal_share.sh faults     what is killed or hangs
#   portal_share.sh beside     a program that goes round MGEM's part, and a setting of the person's own
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/screen_tools.sh"
sharer="$(cd "$(dirname "$0")" && pwd)/made_up_sharer.py"
[ -x /usr/libexec/mgem-share-portal ] || { echo "FAIL mgem-share-portal is not built"; exit 1; }
mkdir -p ~/.local/share/applications
for id in org.mgem.MadeUp.One org.mgem.MadeUp.Two org.mgem.MadeUp.Three; do
    printf '[Desktop Entry]\nType=Application\nName=Made up\nExec=true\n' > ~/.local/share/applications/$id.desktop
done
first=org.mgem.MadeUp.One second=org.mgem.MadeUp.Two
shots=/mgem/.project/tools/check/tmp-share
hyprlands=/usr/lib64/mgem/hyprland/libexec/xdg-desktop-portal-hyprland

# The numbers of the processes of a program, by its file.
running() {
    local process
    for process in /proc/[0-9]*; do
        [ "$(readlink "$process/exe")" != "$1" ] || echo "${process#/proc/}"
    done
}
bus() { gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus --method org.freedesktop.DBus."$@"; }
# Without systemd the bus starts Hyprland's portal itself, here with what MGEM's package adds to its unit.
mkdir -p ~/.local/share/dbus-1/services
cat > ~/.local/share/dbus-1/services/org.freedesktop.impl.portal.desktop.mgem.service <<S
[D-BUS Service]
Name=org.freedesktop.impl.portal.desktop.mgem
Exec=/usr/bin/sh -c "XDG_CONFIG_HOME=/usr/share/mgem/portal exec $hyprlands >> /tmp/hyprlands.log 2>&1"
S
bus ReloadConfig > /dev/null
ends_hyprlands() {
    kill $(running $hyprlands) 2> /dev/null; wait_for "" running $hyprlands
    kill -KILL $(running $hyprlands) 2> /dev/null; wait_for "" running $hyprlands
}
# Starts it anew. MGEM's part does so too with one that it finds when it begins.
hyprlands_portal() { ends_hyprlands; bus StartServiceByName org.freedesktop.impl.portal.desktop.mgem 0 > /dev/null; }
share() { # share NAME [OPTION=VALUE...]: what it says goes to /tmp/NAME.log
    timeout 120 python3 -I "$sharer" "$@" 2>&1 | grep --line-buffered -v Deprecat > "/tmp/$1.log" &
}
# The number of the process of the program with a name.
program() {
    local process
    for process in $(running "$(readlink -f /usr/bin/python3)"); do
        tr '\0' ' ' < "/proc/$process/cmdline" | grep -q "made_up_sharer.py $1 " && echo "$process"
    done
}
says() { # says NAME TEXT [TENTHS]: waits until the program has said that
    for _ in $(seq "${3:-60}"); do grep -q "$2" "/tmp/$1.log" 2> /dev/null && { echo yes; return; }; sleep 0.1; done
    echo no
}
# Prints what the program sees in a place now: one and two for the colours of these windows, also where they are paler as
# another is in use, black, or another colour.
sees() { # sees NAME X Y
    rm -f "/tmp/$1.png"; kill -USR1 "$(program "$1")"
    for _ in $(seq 30); do [ -s "/tmp/$1.png" ] && break; sleep 0.1; done
    sleep 0.2
    python3 -I - "$(colour "/tmp/$1.png" "$2" "$3" 2> /dev/null || echo nothing)" <<'P'
import sys
seen = sys.argv[1]
for name, colour in (("one", "204060"), ("two", "604020"), ("black", "000000")):
    if len(seen) == 6 and all(abs(a - b) <= 12 for a, b in zip(bytes.fromhex(seen), bytes.fromhex(colour))):
        seen = name
print(seen)
P
}
asked() { windows mgem-share; }
# After some that came to nothing the next has to wait for up to half a minute.
comes() { for _ in $(seq 35); do wait_for 1 asked; [ "$(asked)" = 1 ] && break; done; sleep 0.3; }
# Waits until the window takes a choice, as the hands have been still since it came.
ready() { comes; sleep 1.5; }
# Where the window is, as x, y, w and h.
frame() {
    read -r x y w h < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-share")
        | "\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"')
}
# Turns units of the screen into pixels.
tenths=10
pixels() { local all=() one; for one in "$@"; do all+=($((one * tenths / 10))); done; echo "${all[@]}"; }
button() { # button share|cancel|screen|window|part|again|tile NUMBER: where its middle is
    local lower=0
    frame
    # What is said of a program without an ID takes a line more.
    [ "$(question_file | jq .named)" = true ] || lower=17
    case "$1" in
    share) pixels $((x + w - 51)) $((y + h - 33)) ;;
    cancel) pixels $((x + w - 136)) $((y + h - 33)) ;;
    screen) pixels $((x + 50)) $((y + 107 + lower)) ;;
    window) pixels $((x + 130)) $((y + 107 + lower)) ;;
    part) pixels $((x + 260)) $((y + 107 + lower)) ;;
    again) pixels $((x + 27)) $((y + h - 115)) ;;
    tile) pixels $((x + 12 + (w - 24) * (2 * $2 + 1) / (2 * ${3:-4}))) $((y + 180)) ;;
    esac
}
# The place of a window in the list, by its title.
tile() { question_file | jq -r ".windows | map(.title) | index(\"$1\")"; }
# What the window was given to ask, in JSON.
question_file() { cat "/proc/$(processes apps/share.qml)/fd/4"; }
# The classes of the windows that are offered.
offered() { question_file | jq -r '.windows[].class'; }
# What the program sees has ended where Hyprland's portal has no stream any longer.
streams() { sleep 0.5; pw-dump | jq '[.[] | select(.info.props["media.name"] // "" | startswith("xdph-streaming"))] | length'; }
# Whether the portal keeps something that the first program can share without a question. An entry stays without programs.
leaves() {
    python3 -I - $first <<'P'
import sys
from gi.repository import Gio, GLib
store = Gio.DBusProxy.new_for_bus_sync(Gio.BusType.SESSION, 0, None, "org.freedesktop.impl.portal.PermissionStore",
                                       "/org/freedesktop/impl/portal/PermissionStore",
                                       "org.freedesktop.impl.portal.PermissionStore", None)
for entry in store.List("(s)", "screencast"):
    if sys.argv[1] in store.Lookup("(ss)", "screencast", entry)[0]:
        print("yes")
        break
P
}
# The part begins anew, without the pause after what has come to nothing. It ends what is shared.
anew() {
    wait_for 0 asked; sleep "${1:-0}"
    if [ "$(streams)" = 0 ]; then
        kill "$(running /usr/libexec/mgem-share-portal)" 2> /dev/null
        wait_for "" running /usr/libexec/mgem-share-portal; sleep 0.3
    else
        sleep 5
    fi
}
# Where "Stop sharing" is in the bar, or none: where the bar differs from what it was before, left of the bell. That one
# can come late at a start.
sign() {
    grim -g "0,0 960x28" /tmp/bar.png
    python3 -I - <<'P'
import cairo
one, other = (cairo.ImageSurface.create_from_png(f"/tmp/{name}.png") for name in ("bar0", "bar"))
rows = [(a := bytes(picture.get_data()))[14 * picture.get_stride():15 * picture.get_stride()] for picture in (one, other)]
changed = [x for x in range(one.get_width()) if rows[0][x * 4:x * 4 + 3] != rows[1][x * 4:x * 4 + 3]]
print(changed[0] + 20 if changed else "none")
P
}
right() { point "$1" "$2"; WAYLAND_DISPLAY=wayland-0 wlrctl pointer click right; }
# As the other one, with a pause after each step: a busy window takes several as one.
lead() { point $(($1 - 50)) $(($2 - 50)); walk "$1" "$2" 7 0.02; }
draw() { # draw X Y X Y: from one place to the other, in units
    local places; places=($(pixels "$@"))
    lead "${places[@]:0:2}"; drag "${places[@]}"; sleep 0.3
}
place_window() { # place_window TITLE X Y WIDTH HEIGHT
    hyprctl eval "local w = 'title:^$1\$'; hl.dispatch(hl.dsp.window.resize({ window = w, x = $4, y = $5 }))
        hl.dispatch(hl.dsp.window.move({ window = w, x = $2, y = $3 }))" > /dev/null; sleep 0.5
}
# Connects to the menu bar as MGEM's part does, says that nothing is shared, and stays.
stranger() {
    timeout 60 python3 -I -c 'import os, socket, time
bar = socket.socket(socket.AF_UNIX)
bar.connect(os.environ["XDG_RUNTIME_DIR"] + "/mgem-sharing-" + os.environ["WAYLAND_DISPLAY"])
bar.sendall(b"[]\n")
time.sleep(60)' &
    sleep 1
}
press() { lead $(button "$@"); sleep 0.1; click; sleep 0.3; }
picture() { grim "$shots-$1.png" 2> /dev/null; }

pipewire > /tmp/pipewire.log 2>&1 &
sleep 0.5; wireplumber > /tmp/wireplumber.log 2>&1 &
sleep 0.7
window one "#204060" 200 150 500 300 -o hide_window_decorations=yes
window two "#604020" 720 150 300 300 -o hide_window_decorations=yes
hyprlands_portal
grim -g "0,0 960x28" /tmp/bar0.png
point 1270 710; sleep 0.5
case "${1:-}" in
looks)
    [ -z "${2:-}" ] || { echo '{"dark": true}' > "$settings"; shots+=-dark; sleep 1; grim -g "0,0 960x28" /tmp/bar0.png; }
    share a app=$first persist=2; comes; picture waits; ready; picture screen
    press tile 0 1; picture screen-marked; press again; picture screen-ticked
    press window; picture windows; press tile 1; picture windows-marked
    press part; sleep 1; picture part-waits; sleep 1.5
    draw 210 160 460 300; ready; picture part-drawn
    press share; says a "pictures of"; sleep 0.5; picture bar
    share b; ready; press window; press tile 0; press share; says b "pictures of"
    right "$(sign)" 14; sleep 0.5; picture menu ;;
choose)
    share a app=$first; ready
    press share
    check "nothing is chosen at first, and Share does nothing" "$(asked) $(cat /tmp/a.log | paste -sd ' ')" \
        "1 CreateSession 0 SelectSources 0"
    press tile 0 1; press share
    check "the screen is shared" "$(says a 'pictures of 1280 720') $(asked)" "yes 0"
    sleep 0.5; check "as it is seen" "$(sees a 400 400) $(sees a 900 400)" "one two"
    share b; ready; press window; press tile "$(tile one)"; press share
    check "a window is, for a program without an ID" "$(says b 'pictures of')" yes
    sleep 0.5; check "the one that was clicked" "$(sees b 200 250)" one
    share c app=$second types=2; ready; press tile "$(tile two)"; press share; says c "pictures of" > /dev/null; sleep 0.5
    check "and the other one" "$(sees c 200 250)" two
    check "while the others go on" "$(sees a 400 400) $(sees b 200 250)" "one one"
    kill "$(program b)"; sleep 1
    check "a program that ends it ends only its own" "$(grep -c closed /tmp/a.log) $(sees c 200 250)" "0 two"
    share d app=org.mgem.MadeUp.Three; comes; type -k Escape
    check "Escape leaves at once" "$(says d 'Start 1') $(asked)" "yes 0"; anew
    share e app=$first; ready; press cancel
    check "so does Cancel" "$(says e 'Start 1') $(asked)" "yes 0"; anew
    share f app=$first; ready; press tile 0 1; type -k Return; sleep 0.5
    check "Return shares nothing" "$(asked) $(grep -c Start /tmp/f.log)" "1 0"
    for _ in 1 2 3; do type -k Tab; sleep 1.1; type -k Return; done; sleep 0.3
    check "wherever the keyboard is" "$(asked) $(grep -c Start /tmp/f.log)" "1 0"
    double $(button tile 0 1); sleep 0.5
    check "nor does a double click" "$(asked) $(grep -c Start /tmp/f.log)" "1 0"
    type -k Escape; says f "Start 1" > /dev/null; anew
    share g app=$first types=2; ready
    # The list, then "Share": the first arrow marks the first window.
    type -k Tab; type -k Tab; type -k Tab; sleep 1.6; type -k Right; sleep 1.6; type -k Tab; type -k Tab; sleep 1.6
    picture keyboard; type -k space
    check "the keyboard alone can share" "$(says g 'pictures of')" yes
    window secret "#a0a0a0" 100 400 300 200 --class pinentry-made-up
    share h types=2; ready; picture secret
    check "a window that asks for a password is not offered" "$(offered | grep -c pinentry)" 0
    type -k Escape ;;
part)
    # In the settings, as another reload would else undo it. "point" and "walk" count in pixels.
    hyprctl() {
        local x y
        [ "$1" = cursorpos ] || { command hyprctl "$@"; return; }
        IFS=', ' read -r x y < <(command hyprctl cursorpos); echo "$((x * tenths / 10)), $((y * tenths / 10))"
    }
    [ "$2" = 1 ] || { tenths=16; sed -i "s/scale = 1 /scale = $2 /" ~/.config/mgem/hyprland.lua; hyprctl reload > /dev/null
        sleep 2; place_window one 200 150 300 200; place_window two 520 150 200 200; }
    share a app=$first; ready; press part; sleep 2.5; picture "drawing-$2"
    draw 210 160 410 260
    ready
    check "what is drawn is not shared yet" "$(asked) $(grep -c Start /tmp/a.log)" "1 0"
    picture "part-$2"
    press share; says a "pictures of" > /dev/null; sleep 0.5
    size="$(sed -n 's/pictures of //p' /tmp/a.log)"
    echo "the pictures are $size"
    # Hyprland's portal counts in units, so a side can be a pixel longer.
    check "only the part is shared, in all its pixels" \
        "$(python3 -I -c 'import sys; w, h, s = map(float, sys.argv[1:]); print(abs(w - 200 * s) <= 2 and abs(h - 100 * s) <= 2)' $size "$2")" True
    read -r wide high <<< "$size"
    check "from one corner to the other" "$(sees a 2 2) $(sees a $((wide - 3)) $((high - 3)))" "one one"
    hyprctl eval "hl.dispatch(hl.dsp.window.move({ window = 'title:^two\$', x = 210, y = 160 }))
        hl.dispatch(hl.dsp.focus({ window = 'title:^two\$' }))" > /dev/null; sleep 1
    check "and what comes into it is seen" "$(sees a 20 20)" two
    share b app=$second; ready; picture "screen-$2"; press window; press tile 0; picture "windows-$2"
    press part; sleep 2.5; type -k Escape; ready
    check "who leaves the drawing is asked again" "$(asked) $(grep -c Start /tmp/b.log)" "1 0"
    press share
    check "and nothing was chosen by it" "$(asked) $(grep -c Start /tmp/b.log)" "1 0"
    type -k Escape ;;
typing)
    # These are the keys that mark the screen, go to "Share" and press it.
    keys=(); for key in Tab Tab Tab Tab Right Tab Tab Tab space Return; do keys+=(-k $key -s 90); done
    (while :; do wtype "${keys[@]}"; done) & typist=$!
    share a app=$first persist=2; comes; sleep 5
    check "who types shares nothing" "$(asked) $(grep -c Start /tmp/a.log)" "1 0"
    kill "$typist"; wait "$typist" 2> /dev/null
    type -k Escape; says a "Start 1" > /dev/null; anew
    share b app=$first; comes
    for where in "tile 0 1" share "tile 0 1" share "tile 0 1" share; do point $(button $where); click; sleep 0.4; done
    check "nor does who clicks on, in the very places" "$(asked) $(grep -c Start /tmp/b.log)" "1 0"
    type -k Escape; says b "Start 1" > /dev/null; anew
    point 1200 600
    (while :; do WAYLAND_DISPLAY=wayland-0 wlrctl pointer click left; sleep 0.3; done) & clicker=$!
    share b app=$first; comes
    for where in "tile 0 1" share "tile 0 1" share; do walk $(button $where) 15 0.02; sleep 1; done
    kill "$clicker"; wait "$clicker" 2> /dev/null
    check "nor who clicks all the time, and moves the pointer there" "$(asked) $(grep -c Start /tmp/b.log)" "1 0"
    sleep 1.3
    check "and nothing was marked by it" "$(point $(button share); click; sleep 0.5; asked)" 1
    type -k Escape; says b "Start 1" > /dev/null; anew
    share c app=$first types=2; ready; press tile 0
    hyprctl eval "hl.dispatch(hl.dsp.focus({ window = 'title:^one\$' }))" > /dev/null; sleep 0.3
    point $(button share); click; sleep 0.4
    check "nor a click while another window is in use" "$(asked) $(grep -c Start /tmp/c.log)" "1 0"
    type -k Escape; says c "Start 1" > /dev/null; anew
    # The pointer lies where the buttons would be.
    share d app=$first; comes; frame; type -k Escape; says d "Start 1" > /dev/null; anew
    point $((x + w - 51)) $((y + h - 33)); share e app=$first; comes; read -r px py < <(hyprctl cursorpos | tr -d ,); frame
    check "it opens away from the pointer" "$([ "$py" -lt $((y + h - 54)) ] || [ "$py" -gt $((y + h)) ] && echo away)" away
    type -k Escape ;;
next)
    share a app=$first persist=2 token=/tmp/token; ready; press tile 0 1; press share; says a "pictures of" > /dev/null
    check "without the tick nothing is kept" "$(ls /tmp/token 2> /dev/null)" ""
    kill "$(program a)"; sleep 1
    share b app=$first persist=2 token=/tmp/token; ready; press tile 0 1; press again; press share
    check "with it the program gets a token" "$(says b 'pictures of') $([ -s /tmp/token ] && echo token)" "yes token"
    kill "$(program b)"; sleep 1.5
    check "which the portal keeps" "$(leaves)" yes
    cp /tmp/token /tmp/others
    share c app=$first persist=2 token=/tmp/token
    check "the next time nobody is asked" "$(says c 'pictures of') $(asked)" "yes 0"
    check "and the bar says so" "$([ "$(sign)" != none ] && echo shown)" shown
    # Taken back while it is shared.
    # The portal writes what it keeps when a sharing ends, and is made to come late with that.
    desktop="$(running /usr/libexec/xdg-desktop-portal)"; kill -STOP "$desktop"; (sleep 1; kill -CONT "$desktop") &
    /usr/libexec/mgem-permissions set sharing ask $first
    check "who takes that back ends what is shared" "$(says c closed)" yes
    sleep 1; check "and nothing is kept" "$(leaves)" ""
    share d app=$first persist=2 token=/tmp/token; ready
    check "so the next time there is a question" "$(asked)" 1
    press tile 0 1; press again; press share; says d "pictures of" > /dev/null; kill "$(program d)"; sleep 1.5
    cp /tmp/token /tmp/others; share e app=$second persist=2 token=/tmp/others; ready
    check "another program gets nothing by the token" "$(asked)" 1
    type -k Escape; says e "Start 1" > /dev/null; anew
    share f persist=2 token=/tmp/others; ready
    check "nor does one without an ID" "$(asked)" 1
    type -k Escape; says f "Start 1" > /dev/null; anew
    share g app=$first types=2 persist=2 token=/tmp/tokeng; ready; press tile 0; press share; says g "pictures of" > /dev/null
    check "a window is never kept" "$(ls /tmp/tokeng 2> /dev/null)" ""
    share h app=$first persist=1 token=/tmp/tokenh; ready
    check "nothing is offered for as long as the program runs" "$(question_file | jq .again)" false
    press tile 0 1; press share; says h "pictures of" > /dev/null
    check "nor kept" "$(ls /tmp/tokenh 2> /dev/null)" "" ;;
locked)
    share a app=$first persist=2 token=/tmp/token; ready; press tile 0 1; press again; press share; says a "pictures of" > /dev/null
    share b; ready; press window; press tile "$(tile one)"; press share; says b "pictures of" > /dev/null
    kill "$(program a)"; sleep 1.5
    share c app=$first persist=2 token=/tmp/token; says c "pictures of" > /dev/null
    share d app=$second; ready; press tile 0 1
    began=$(date +%s%N); mgem-lock wait; code=$?
    echo "the lock took $((($(date +%s%N) - began) / 1000000)) ms"
    check "it locks" "$code $(hyprctl -j locked | jq .locked)" "0 true"
    check "what was shared has ended" "$(says b closed 5) $(says c closed 5) $(streams)" "yes yes 0"
    check "and so has the question" "$(says d 'Start 2' 5) $(asked)" "yes 0"
    share e app=$first persist=2 token=/tmp/token; share f app=org.mgem.MadeUp.Three
    check "under it nothing begins without a question" "$(says e 'Start 2') $(streams)" "yes 0"
    check "nor with one" "$(says f 'Start 2') $(asked)" "yes 0"
    had="$(notices)"
    sleep 1; type "open sesame" -k Return; wait_for false eval 'hyprctl -j locked | jq .locked'; sleep 1.5
    check "a notice says so once it is open" "$(hyprctl -j locked | jq .locked) $(($(notices) - had)) $(told | paste -sd ' ' | grep -c 'no longer shared.*Window: one')" "false 1 1"
    sleep 3
    check "nothing is kept for who was stopped" "$(leaves)" ""
    share g app=$first persist=2 token=/tmp/token; ready; press tile 0 1; press again; press share
    check "and it can be shared again" "$(says g 'pictures of')" yes
    question
    check "a question for a password ends nothing" "$(grep -c closed /tmp/g.log) $(sees g 640 360)" "0 black"
    kill "$(program g)"; sleep 1.5
    share h app=$first persist=2 token=/tmp/token; share i
    check "but nothing begins under it" "$(says h 'Start 2') $(says i 'Start 2') $(streams)" "yes yes 0"
    kill "$question"; wait "$question" 2> /dev/null; sleep 5
    # Another person gets the screen, as a made-up logind tells it.
    mkdir -p /tmp/first
    cat > /tmp/first/gdbus <<'S'
#!/usr/bin/sh
case "$*" in *login1*) ;; *) exec /usr/bin/gdbus "$@" ;; esac
echo "The name org.freedesktop.login1 is owned by :1.1"
exec tail -f /tmp/login
S
    chmod +x /tmp/first/gdbus; touch /tmp/login
    kill "$(processes apps/shell.qml)"; sleep 1
    hyprctl eval "hl.exec_cmd('env XDG_SESSION_ID=7 PATH=/tmp/first:$PATH mgem-shell > /tmp/shell.log 2>&1')" > /dev/null; sleep 3
    share j app=$first persist=2 token=/tmp/token; says j "pictures of" > /dev/null
    tell_login() { echo "/org/freedesktop/login1/session/$1: org.freedesktop.DBus.Properties.PropertiesChanged ('org.freedesktop.login1.Session', {'Active': <$2>}, @as [])" >> /tmp/login; sleep 1; }
    tell_login _38 false; tell_login _37 true
    check "the session of somebody else says nothing" "$(grep -c closed /tmp/j.log)" 0
    tell_login _37 false
    check "another person at the computer ends it" "$(says j closed)" yes ;;
stuck)
    share a app=$first; ready; press tile 0 1; press share; says a "pictures of" > /dev/null
    kill -STOP "$(running $hyprlands)"
    began=$(date +%s%N); /usr/libexec/mgem-share-portal end; took=$((($(date +%s%N) - began) / 1000000))
    check "a portal of Hyprland's that hangs is ended" "$(running $hyprlands | wc -l) $([ $took -lt 1000 ] && echo soon)" "0 soon"
    check "and the program is told" "$(says a closed)" yes
    hyprlands_portal
    share b app=$first; ready; press tile 0 1; press share; says b "pictures of" > /dev/null
    kill -STOP "$(running /usr/libexec/mgem-share-portal)"
    began=$(date +%s%N); mgem-lock wait; code=$?; took=$((($(date +%s%N) - began) / 1000000))
    echo "the lock took $took ms"
    check "the screen is locked though the part hangs" "$code $(hyprctl -j locked | jq .locked) $([ $took -lt 3500 ] && echo soon)" "0 true soon"
    check "and nothing is shared" "$(running $hyprlands | wc -l) $(streams)" "0 0" ;;
bar)
    share a app=$first; ready; press tile 0 1; press share; says a "pictures of" > /dev/null; sleep 0.5
    share b; ready; press window; press tile "$(tile one)"; press share; says b "pictures of" > /dev/null; sleep 0.5
    where="$(sign)"
    check "the bar shows it" "$([ "$where" != none ] && echo shown)" shown
    kill -KILL "$(processes apps/shell.qml)"; sleep 4
    check "and does when it has started again" "$([ "$(sign)" != none ] && echo shown)" shown
    right "$(sign)" 14; sleep 0.5; picture two
    # The second line of the menu, after its heading.
    point $(($(sign) + 20)) $((28 + 5 + 27 + 27 / 2)); sleep 0.2; click
    check "the menu ends the one that is clicked" "$(says a closed) $(grep -c closed /tmp/b.log) $([ "$(sign)" != none ] && echo shown)" "yes 0 shown"
    share c; ready; press tile 0 1; press share; says c "pictures of" > /dev/null; sleep 0.5
    point "$(sign)" 14; click
    check "a press in the bar ends all" "$(says b closed) $(says c closed)" "yes yes"
    sleep 0.5; check "and then it shows nothing" "$(sign) $(streams)" "none 0"
    share d app=$second; ready; press tile 0 1; press share; says d "pictures of" > /dev/null; sleep 0.5
    # "Start a program", "Stay awake" and "Stop sharing" begin with the same letter.
    point 30 14; click; type s; type s; type s; picture desk; type -k Return
    check "the Desk menu ends it too" "$(says d closed)" yes
    share e app=$first persist=2 token=/tmp/token; ready; press tile 0 1; press again; press share; says e "pictures of" > /dev/null
    sleep 0.5; stranger
    check "another program that connects hides nothing" "$([ "$(sign)" != none ] && echo shown)" shown
    kill "$(program e)"; sleep 1.5
    share f app=$first persist=2 token=/tmp/token; says f "pictures of" > /dev/null; sleep 0.5
    check "what was allowed begins by itself" "$(asked) $([ "$(sign)" != none ] && echo shown)" "0 shown"
    point "$(sign)" 14; click; says f closed > /dev/null; sleep 1.5
    check "and is taken back by a press in the bar" "$(leaves)" ""
    share g app=$first persist=2 token=/tmp/token; ready
    check "so the program has to ask" "$(asked)" 1
    type -k Escape ;;
goes)
    share a app=$first types=2; ready; press tile "$(tile one)"; press share; says a "pictures of" > /dev/null
    share b app=$second types=2; ready; press tile "$(tile two)"; press share; says b "pictures of" > /dev/null
    kill "$(hyprctl -j clients | jq '.[] | select(.title == "one") | .pid')"
    check "a window that is closed ends its sharing" "$(says a closed) $(grep -c closed /tmp/b.log)" "yes 0"
    window one "#206040" 200 150 500 300 -o hide_window_decorations=yes
    check "and a new one with its name is not shared" "$(streams)" 1
    share c app=$first types=2; ready; press tile "$(tile one)"; had="$(notices)"
    kill "$(hyprctl -j clients | jq '.[] | select(.title == "one") | .pid')"; sleep 0.5
    window one "#206040" 200 150 500 300 -o hide_window_decorations=yes
    hyprctl eval "hl.dispatch(hl.dsp.focus({ window = 'class:^mgem-share\$' }))" > /dev/null; sleep 1.6; press share
    check "nor one that came during the question" "$(says c 'Start 2') $(streams)" "yes 1"
    check "and the person is told" "$(($(notices) - had)) $(told | paste -sd ' ' | grep -c 'did not begin.*not there')" "1 1" ;;
screens)
    hyprctl output create headless SECOND > /dev/null
    hyprctl eval 'hl.monitor({ output = "SECOND", mode = "1600x900@60", position = "1280x0", scale = 1.25 })
        hl.dispatch(hl.dsp.focus({ monitor = "WAYLAND-1" }))' > /dev/null; sleep 1.5
    share a app=$first; ready; picture screens; press tile 1 2; press share
    check "the one that is chosen is shared" "$(says a 'pictures of 1600 900')" yes
    share b app=$second; ready; press tile 0 2; press share
    check "and the other one" "$(says b 'pictures of 1280 720')" yes
    hyprctl output remove SECOND > /dev/null
    check "one that goes ends its sharing alone" "$(says a closed) $(grep -c closed /tmp/b.log) $(sees b 400 400)" "yes 0 one" ;;
files)
    chooser() { windows mgem-chooser; }
    # The number of the answer goes to /tmp/file: 1 when the person has left the window, and 2 when it ended otherwise.
    file() { rm -f /tmp/file; timeout 120 python3 -I /mgem/tests/made_up_chooser.py OpenFile app=$second > /tmp/file 2>&1 & }
    given() { for _ in $(seq 60); do [ -s /tmp/file ] && break; sleep 0.1; done; cut -d " " -f 1 /tmp/file; }
    share a app=$first; ready; press tile 0 1; press share; says a "pictures of" > /dev/null
    file; wait_for 1 chooser; sleep 1.5
    check "a file is chosen while the screen is shared" "$(chooser) $(grep -c closed /tmp/a.log)" "1 0"
    share b app=$second; ready; picture files
    check "and the same program can ask to share meanwhile" "$(asked) $(chooser)" "1 1"
    type -k Escape
    check "who leaves that leaves it alone" "$(says b 'Start 1') $(asked) $(chooser) $(cat /tmp/file)" "yes 0 1 "
    sleep 1.5; share b app=$second; ready; type -k Escape; says b "Start 1" > /dev/null
    began=$(date +%s%N); mgem-lock wait
    echo "the lock took $((($(date +%s%N) - began) / 1000000)) ms"
    check "the lock ends what is shared and the window for files" \
        "$(hyprctl -j locked | jq .locked) $(says a closed 5) $(streams) $(given) $(chooser)" "true yes 0 2 0"
    sleep 1; type "open sesame" -k Return; wait_for false eval 'hyprctl -j locked | jq .locked'; sleep 1.5
    file; wait_for 1 chooser; sleep 1.5; type -k Escape
    check "after it files can be chosen" "$(given)" 1
    share c app=$first; ready; press tile 0 1; press share
    check "and the screen shared" "$(says c 'pictures of')" yes ;;
strip)
    mgem mode strip; sleep 0.6
    window three "#206040" 0 0 400 300; window four "#a0a0a0" 0 0 400 300; window five "#a060a0" 0 0 400 300; sleep 0.5
    share a app=$first; ready; press window; sleep 0.5; picture strip
    check "the window floats" "$(hyprctl -j clients | jq '.[] | select(.class == "mgem-share") | .floating')" true
    check "and offers all, seen or not" "$(question_file | jq -r '.windows | map(.title) | sort | join(" ")')" "five four one three two"
    press tile "$(tile one)"; press share
    check "one beyond the edge can be shared" "$(says a 'Start 0') $(asked)" "yes 0"
    hyprctl eval "hl.dispatch(hl.dsp.focus({ window = 'title:^one\$' }))" > /dev/null; sleep 1
    check "and is seen once it is there" "$(says a 'pictures of') $(sees a 200 200)" "yes one"
    mgem mode desktop ;;
faults)
    share a app=$first; ready; kill -KILL "$(processes apps/share.qml)"
    check "a window that is killed shares nothing" "$(says a 'Start 2') $(asked)" "yes 0"; anew
    share b app=$first; ready; press tile 0 1; press share; says b "pictures of" > /dev/null
    share c; ready; kill -STOP "$(processes apps/share.qml)"; sleep 2
    check "one that hangs holds up nothing" "$(sees b 250 400) $(grep -c closed /tmp/b.log)" "one 0"
    check "and is ended" "$(says c 'Start 2' 250) $(processes apps/share.qml)" "yes "
    kill -KILL "$(running $hyprlands)"
    check "without Hyprland's portal the sharing ends" "$(says b closed) $(sleep 0.5; sign)" "yes none"
    hyprlands_portal; anew
    share d app=$first; ready; press tile 0 1; press share
    check "and the next question works" "$(says d 'pictures of')" yes
    kill -KILL "$(running /usr/libexec/mgem-share-portal)"; sleep 1
    check "without MGEM's part the bar shows nothing" "$(sign)" none
    # Its unit would end Hyprland's portal with it, which tests/portal_units.sh tries.
    check "and where that goes on alone" "$(streams)" 1
    /usr/libexec/mgem-share-portal end
    check "the lock ends it" "$(streams) $(running $hyprlands | wc -l)" "0 0"
    share e app=$first; ready; press tile 0 1; press share
    check "and the next question works too" "$(says e 'pictures of')" yes
    share f app=$second; ready; kill -KILL "$(program f)"; wait_for 0 asked
    check "a program that is killed takes its question along" "$(asked)" 0 ;;
beside)
    mkdir -p ~/.config/hypr
    printf 'screencopy {\n    custom_picker_binary = /tmp/own\n    allow_token_by_default = true\n}\n' > ~/.config/hypr/xdph.conf
    printf '#!/bin/sh\necho used >> /tmp/used\necho "[SELECTION]/screen:WAYLAND-1"\n' > /tmp/own; chmod +x /tmp/own
    hyprlands_portal
    share a app=$first; ready; press tile 0 1; press share
    check "a picker of the person's own is not started" "$(says a 'pictures of') $(cat /tmp/used 2> /dev/null)" "yes "
    call() { gdbus call --session --dest org.freedesktop.impl.portal.desktop.mgem --object-path /org/freedesktop/portal/desktop \
        --method org.freedesktop.impl.portal.ScreenCast."$1" "${@:2}" 2>&1 | head -1; }
    call CreateSession /r /s other '{}' > /dev/null
    check "a program that goes round MGEM's part gets nothing" \
        "$(call SelectSources /r /s other '{}'; call Start /r /s other '' '{}' | grep -c streams)" "(uint32 1, @a{sv} {})
0"
    check "and what is shared goes on" "$(sees a 400 400)" one
    # Hyprland's portal without MGEM's settings, as when somebody has started it by hand.
    ends_hyprlands; setsid $hyprlands >> /tmp/hyprlands.log 2>&1 &
    sleep 1; had="$(notices)"
    share b app=$second; ready; press tile 0 1; press share
    check "where the other picker is used nothing is shared" "$(says b 'Start 2') $(streams) $(paste -sd ' ' /tmp/used)" "yes 0 used"
    check "and the person is told" "$(($(notices) - had)) $(told | paste -sd ' ' | grep -c 'did not begin')" "1 1" ;;
*) echo "FAIL there is no part ${1:-}"; exit 1 ;;
esac
[ "$failed" = 0 ] || { tail -n 9 /tmp/?.log; grep "the question of\|haring" /tmp/hyprland.log; }
exit "$failed"
