#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the notice about mistakes in Hyprland's settings in a real MGEM session:
#   mistakes.sh login    a mistake that is there at login, and a command from outside then
#   mistakes.sh told     one that comes with a reload and is mended, many at once, strange ones, MGEM's own files
#   mistakes.sh files    files that are not there any more, and "Open the file"
#   mistakes.sh loops    files that the settings write as they are read
#   mistakes.sh shown    Not disturbed, the locked screen, the shell without applets, and a keeper of notices that ends
#   mistakes.sh anew     a new start of the shell while there is one, and reloads while a stack is kept
#   mistakes.sh slow     a reload while the list is being read, and a Hyprland that does not answer
#   mistakes.sh ends     a shell that ends each time it starts
# What the lines of Hyprland say is read by tst_mistakes.qml.
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives it "point" and
# "click". "shown" needs "helpers/build.sh dist/helpers" first, and "loops" LIMIT=100.
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
export XDG_CURRENT_DESKTOP=MGEM:Hyprland
# For the length of texts with letters beyond the first 128.
export LC_ALL=C.UTF-8
own=~/.config/mgem/hyprland.lua
more=~/.config/mgem/more.lua
good="$(cat $own)"

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
picture() { grim "/mgem/.project/tools/check/tmp-mistakes-$1.png" 2> /dev/null; }
shows() { hyprctl -j layers | grep -c '"namespace": "mgem-notices"'; }
# How far down the menu bar is. Hyprland's own bar with mistakes pushes it down.
bar_at() { hyprctl -j layers | jq '[.[].levels[][] | select(.namespace == "mgem-bar") | .y][0]'; }
# What the shell last said that the person was told.
told() {
    quickshell log --no-color --path /usr/share/mgem/apps/shell.qml 2> /dev/null | sed -n 's/^.*Told: //p' | tail -n 1
}
# Waits up to five seconds for the notice to be there, with 1, or not, with 0, and says which it is.
notice() {
    for _ in $(seq 25); do [ "$(shows)" != "$1" ] || break; sleep 0.2; done
    shows
}
# Writes the person's file, with the lines that are given after those that are right.
write() { printf '%s\n' "$good" "$@" > $own; }
reload() { hyprctl reload > /dev/null; sleep 0.8; }
running() {
    for process in /proc/[0-9]*; do
        if { tr '\0' ' ' < "$process/cmdline"; } 2> /dev/null | grep -q "$1"; then echo "${process#/proc/}"; fi
    done
}
shell() { running '^quickshell.*apps/shell.qml'; }
# Ends the shell with what started it, and takes on what it ran with.
end_shell() {
    local value
    while IFS= read -r -d '' value; do export "${value?}"; done < "/proc/$(shell)/environ"
    kill $(running '[/]mgem/bin/mgem-shell') $(shell)
    sleep 1
}
# Starts it again, with what is given in its surroundings.
start_shell() { env "$@" mgem-shell > /tmp/shell.log 2>&1 & sleep "${WAIT:-5}"; }
# A hyprctl in front of the real one, which writes down what it is asked. What /tmp/stand/does says is done first.
stand() {
    mkdir -p /tmp/stand
    cat > /tmp/stand/hyprctl <<'SH'
#!/bin/sh
echo "$*" >> /tmp/stand/asked
PATH="${PATH#/tmp/stand:}"
does="$(cat /tmp/stand/does 2> /dev/null)"
case "$does:$*" in
    late:--batch* | late:configerrors) sleep 1 ;;
    slow:configerrors) answer="$(hyprctl "$@")"; sleep 2; printf '%s\n' "$answer"; exit ;;
    hangs:--batch*) exec sleep 100 ;;
    gone:*"-j version") exec sleep 100 ;;
esac
exec hyprctl "$@"
SH
    chmod +x /tmp/stand/hyprctl
}
# Writes down Hyprland's events from now on.
listen() {
    python3 -I -c '
import os, socket, sys
events = socket.socket(socket.AF_UNIX)
events.connect("%s/hypr/%s/.socket2.sock" % (os.environ["XDG_RUNTIME_DIR"], os.environ["HYPRLAND_INSTANCE_SIGNATURE"]))
while data := events.recv(4096):
    sys.stdout.buffer.write(data)
    sys.stdout.flush()
' > /tmp/events & listener=$!
    sleep 0.5
}
heard() { grep -c "$1" /tmp/events; }
yours="Mistake in your settings of Hyprland"
here="~/.config/mgem/hyprland.lua, line 2"
nil="attempt to index a nil value (global 'nothing')"
# A command from outside as soon as the session starts, before the shell is there.
early='hl.on("hyprland.start", function() hl.exec_cmd("hyprctl eval '\''local a'\''") end)'

case "${1:-}" in
login)
    export HOME=/tmp/person XDG_RUNTIME_DIR=/tmp/person-run
    unset HYPRLAND_INSTANCE_SIGNATURE XDG_CURRENT_DESKTOP
    mkdir -p $HOME/.config/mgem; mkdir -m 700 $XDG_RUNTIME_DIR; ln -s /run/user/dev/wayland-0 $XDG_RUNTIME_DIR/wayland-0
    login() {
        WAYLAND_DISPLAY=wayland-0 mgem-session > /tmp/session.log 2>&1 &
        for _ in $(seq 60); do [ ! -S $XDG_RUNTIME_DIR/wayland-1 ] || break; sleep 0.2; done
        export WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE="$(ls -t $XDG_RUNTIME_DIR/hypr | head -n 1)"
        sleep 5
    }
    # The first login writes MGEM's files and has Hyprland read its settings again, which would hide a fault.
    printf '%s\n' "$good" > $HOME/.config/mgem/hyprland.lua
    login
    hyprctl dispatch 'hl.dsp.exit()' > /dev/null; sleep 3
    rm -rf $XDG_RUNTIME_DIR/hypr $XDG_RUNTIME_DIR/wayland-1*
    # The shell's reading is made to come after that command.
    stand; echo late > /tmp/stand/does
    printf '%s\n' "$good" 'hl.env("PATH", "/tmp/stand:" .. os.getenv("PATH"))' "$early" 'nothing.there()' \
        > $HOME/.config/mgem/hyprland.lua
    login
    export XDG_CURRENT_DESKTOP=MGEM:Hyprland
    check "a mistake at login is told of, also after a command from outside" "$(notice 1)" 1
    check "with its file, line and message" "$(told)" "$yours: ~/.config/mgem/hyprland.lua, line 4 | $nil"
    check "and Hyprland's own bar does not show it" "$(bar_at)" 0
    hyprctl eval "hl.exec_cmd('kitty')" > /dev/null; sleep 2
    check "it stays when a window opens and another command comes" "$(shows)" 1
    hyprctl dispatch 'hl.dsp.exit()' > /dev/null ;;
told)
    check "all is well: no notice" "$(shows)" 0
    write 'nothing.there()'; reload
    check "a mistake that comes with a reload" "$(notice 1)" 1
    check "is told" "$(told)" "$yours: $here | $nil"
    check "and not by Hyprland's own bar" "$(bar_at)" 0
    picture one
    hyprctl eval 'local a' > /dev/null; sleep 1
    check "it stays when Hyprland has forgotten" "$(shows) $(hyprctl configerrors | grep -c .)" "1 0"
    write; sleep 1.5
    check "saved without the mistake, it goes by itself" "$(notice 0)" 0
    write 'for i = 1, 20 do hl.config({ general = { ["nothing" .. i] = 1 } }) end'; reload
    check "twenty at once are one notice" "$(notice 1) $(told)" \
        "1 $yours: $here | unknown config key 'general.nothing1' | and 19 more"
    picture twenty
    write 'error("two\nlines \27[31m<b>bold</b>\t" .. ("long "):rep(2000))'; reload
    said="$(told)" said="${said##* | }"
    check "a long and strange one is plain and cut" "${said:0:31} ${said: -1} $((${#said} <= 68))" \
        "two lines <b>bold</b> long long … 1"
    picture strange
    write 'error({})'; reload
    check "one of which nothing is said" "$(told)" "$yours: Hyprland does not say what it is."
    write; reload
    check "and it goes with a reload" "$(notice 0)" 0
    chmod 000 $own; reload
    check "one's own file that cannot be read is told of" "$(notice 1) $(told | grep -c 'Permission denied')" "1 1"
    chmod 600 $own; reload
    check "until it can" "$(notice 0)" 0
    echo 'return { { output = "A", mode = {} } }' > ~/.local/state/mgem/hyprland-screens.lua; reload
    check "a mistake from a file that MGEM writes" "$(notice 1) $(told | cut -d: -f1)" \
        "1 Mistake in MGEM's settings of Hyprland"
    picture ours
    echo 'return {}' > ~/.local/state/mgem/hyprland-screens.lua; reload
    check "is mended too" "$(notice 0)" 0 ;;
files)
    write "dofile('$more')"; echo 'bad(' > $more; reload
    check "a mistake in a file that one's own reads" "$(notice 1) $(told | cut -d'|' -f1)" \
        "1 $yours: ~/.config/mgem/more.lua, line 2 "
    echo 'x = 1' > $more; sleep 1.5
    check "goes when that file is saved without it" "$(notice 0)" 0
    echo 'bad(' > $more; reload; notice 1 > /dev/null
    rm $more; sleep 1.5
    check "a file with a mistake that is taken away leaves what is wrong now" \
        "$(notice 1) $(told | grep -c 'cannot open')" "1 1"
    echo 'x = 1' > $more; sleep 1.5
    check "and one that is put back later is noticed" "$(notice 0)" 0
    rm $more; reload; notice 1 > /dev/null
    rm $own; sleep 1.5
    check "one's own file taken away: all is well" "$(notice 0)" 0
    write 'nothing.there()'; reload; notice 1 > /dev/null; sleep 1
    picture open
    editors() { hyprctl -j clients | jq -r '[.[] | select(.class == "mgem-text") | .title] | join(" ")'; }
    point 987 150; click; sleep 5
    check "\"Open the file\" opens the person's file in the editor" "$(editors)" hyprland.lua
    check "and the notice stays" "$(shows)" 1
    hyprctl eval "hl.exec_cmd('kitty')" > /dev/null; sleep 1.5
    point 987 150; click; sleep 2
    check "clicked again, no second editor opens" "$(editors)" hyprland.lua
    check "but the one that is there comes to use" "$(hyprctl -j activewindow | jq -r .class)" mgem-text
    point 1251 57; click; sleep 1
    check "the cross puts it away" "$(shows)" 0
    reload
    check "until the next reload" "$(notice 1)" 1 ;;
loops)
    listen
    # How many reloads come in the five seconds from now.
    reloads() {
        local before
        before=$(heard configreloaded); sleep 5; echo $(($(heard configreloaded) - before))
    }
    colours="$HOME/colours.lua"
    write "local f = io.open('$colours', 'w') f:write('bad(') f:close()" "dofile('$colours')"; reload; reload
    check "a file that is written as it is read does not go round" "$(notice 1) $(reloads)" "1 0"
    write "local n = io.open('/proc/uptime'):read('a')" \
        "local f = io.open('$colours', 'w') f:write('bad( --' .. n) f:close()" "dofile('$colours')"; reload; reload
    check "nor one that gets something new each time" "$(notice 1) $(reloads)" "1 0"
    # A program that the settings start writes it a moment later, each time anew.
    printf '#!/bin/sh\nsleep 0.6\necho "bad( --$(cat /proc/uptime)" > %s\n' "$colours" > /tmp/later
    chmod +x /tmp/later; echo 'bad(' > "$colours"
    write "hl.exec_cmd('/tmp/later')" "dofile('$colours')"
    before=$(heard configreloaded); reload; sleep 35
    rounds=$(($(heard configreloaded) - before))
    echo "reloads: $rounds"
    check "a program that writes it anew after each reading goes round, but not for ever" \
        "$((rounds > 5 && rounds <= 22)) $(reloads)" "1 0"
    sleep 8; write 'nothing.there()'; sleep 1.5
    check "after ten calm seconds a saved file is read again" "$(told)" "$yours: $here | $nil"
    kill $listener ;;
shown)
    [ -x /usr/libexec/mgem-keep-notices ] || { echo "FAIL there is no mgem-keep-notices"; exit 1; }
    echo '{"notDisturbed": true}' > ~/.config/mgem/settings.json; sleep 1.5
    write 'nothing.there()'; reload
    check "it is shown with Not disturbed" "$(notice 1)" 1
    # A lock screen that is made up, as the real one opens only for a password.
    mkdir /tmp/key; printf '#!/bin/bash\n[[ "$*" == *lock.qml ]] || exec /usr/bin/quickshell "$@"\nsleep 5\nexit 10\n' \
        > /tmp/key/quickshell
    chmod +x /tmp/key/quickshell; PATH="/tmp/key:$PATH" /mgem/bin/mgem-lock & lock=$!; sleep 1.5
    check "not on a locked screen" "$(shows)" 0
    wait $lock; sleep 1
    check "but after it" "$(notice 1)" 1
    write; reload; notice 0 > /dev/null
    PATH="/tmp/key:$PATH" /mgem/bin/mgem-lock & lock=$!; sleep 1
    write 'nothing.there()'; reload; wait $lock; sleep 1
    check "one that comes while it is locked too" "$(notice 1)" 1
    kill $(running '^/usr/libexec/mgem-keep-notices'); sleep 3
    check "it stays when the keeper of notices ends" "$(shows)" 1
    end_shell; start_shell MGEM_SHELL_PLAIN=1
    check "and the shell without applets shows it" \
        "$(notice 1) $(running '^/usr/libexec/mgem-keep-notices' | grep -c .)" "1 0" ;;
anew)
    write 'nothing.there()'; reload
    check "there is a mistake" "$(notice 1)" 1
    hyprctl eval 'local a' > /dev/null
    mgem reload > /dev/null; sleep 3
    check "after mgem reload it is told of again" "$(notice 1)" 1
    hyprctl eval 'local a' > /dev/null
    kill -9 "$(shell)"; sleep 5
    check "and after a crash of the shell" "$(notice 1) $(told | cut -d: -f1)" "1 $yours"
    write; reload; notice 0 > /dev/null
    # A stack that stays, whose windows have closed.
    echo '{"stacksStay": true}' > ~/.config/mgem/settings.json; sleep 1.5
    lua() { hyprctl eval "$1" > /dev/null; sleep 1; }
    lua "hl.exec_cmd('kitty --title a')"
    lua "mgem.stacks.toggle()"
    lua "hl.dispatch(hl.dsp.window.close({ window = 'title:^a$' }))"
    check "a stack is kept" "$(grep -c '\["' "$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/mgem-stacks.lua")" 1
    listen
    reload
    check "after a reload Hyprland's part tells of it by itself" "$(heard 'mgem-kept-stacks 1')" 1
    before=$(heard mgem-kept-stacks)
    mgem mode grid; sleep 1
    check "and after another mode" "$(($(heard mgem-kept-stacks) - before))" 1
    kill $listener
    write 'nothing.there()'; reload
    check "a reload with a mistake is still told of" "$(notice 1)" 1
    # KeptStacks used to ask after each reload, which came after the next one at about this distance and wiped it.
    left=""
    for gap in 0.04 0.045 0.05 0.045 0.04 0.05; do
        hyprctl reload > /dev/null; sleep $gap; hyprctl reload > /dev/null; sleep 1
        left="$left$(shows)"
    done
    check "and of two reloads close together" "$left" 111111 ;;
slow)
    busy='local t = os.clock() while os.clock() - t < 0.8 do end'
    write "$busy" 'nothing.there()'; reload; sleep 1.5
    write "$busy" 'nothing.other()'; sleep 0.6; write "$busy"; sleep 4
    check "a file that is saved while it is being read is read again" "$(shows)" 0
    write; reload
    stand
    end_shell; start_shell PATH="/tmp/stand:$PATH"
    echo slow > /tmp/stand/does
    write 'nothing.there()'; hyprctl reload > /dev/null; sleep 0.7
    write; hyprctl reload > /dev/null; sleep 6
    check "a reload while the list is being read is read after it" "$(shows)" 0
    write 'nothing.there()'; echo > /tmp/stand/does; reload
    end_shell; echo hangs > /tmp/stand/does
    WAIT=9 start_shell PATH="/tmp/stand:$PATH"
    check "a Hyprland that does not answer does not keep the shell away" "$(shell | grep -c .)" 1
    echo gone > /tmp/stand/does; kill -9 "$(shell)"; sleep 9
    check "nor is what started it left waiting" "$(running '[/]mgem/bin/mgem-shell' | grep -c .)" 0 ;;
ends)
    stand
    write 'nothing.there()'; reload
    end_shell; : > /tmp/stand/asked
    WAIT=12 start_shell PATH="/tmp/stand:$PATH" QT_QPA_PLATFORM=nonsense
    picture ends
    check "a shell that keeps ending has Hyprland say the mistake, once" "$(grep -c '^notify ' /tmp/stand/asked)" 1
    check "with its file and line" "$(grep -c '^notify 3 60000 0 MGEM: .*/hyprland.lua:2: ' /tmp/stand/asked)" 1
    check "and does not go on reading the settings again" "$(grep -c '^--batch' /tmp/stand/asked)" 5
    kill $(running '[/]mgem/bin/mgem-shell') ;;
*) sed -n '/^#   /s/^# *//p' "$0" >&2; exit 2 ;;
esac
exit "$failed"
