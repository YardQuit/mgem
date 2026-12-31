#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the login screen as greeter/start shows it, in a window of a real MGEM session, with a made-up greetd:
#   greeter.sh names    a password is never typed where a login name is asked for
#   greeter.sh cancel   a check that is given up, and one whose window is gone, are left to end
#   greeter.sh slow     a check is given up by itself after thirty seconds
#   greeter.sh stop     the login screen is ended in the middle of a check
#   greeter.sh faces    the picture of whoever can be chosen, and a strange file in its place
#   greeter.sh window   a window that crashes, and what is left after a login
# Runs inside a session, started by "dev session" with LIMIT=110.
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
check() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi; }

work="$(mktemp -d)"
export GREETD_SOCK="$work/greetd"
# Takes the password "right" and refuses any other, at once or after the seconds in "slow". As the real one it does one
# thing at a time. It writes down each request, and "hung up" when nobody waits for an answer any longer.
cat > "$work/greetd.py" <<'EOF'
import json, os, socket, struct, threading, time
folder = os.path.dirname(os.environ["GREETD_SOCK"])
turn = threading.Lock()
def tell(line):
    with open(folder + "/asked", "a") as asked: asked.write(line + "\n")
def serve(link):
    while len(size := link.recv(4, socket.MSG_WAITALL)) == 4:
        request = json.loads(link.recv(struct.unpack("=I", size)[0], socket.MSG_WAITALL))
        with turn:
            kind, answer = request["type"], {"type": "success"}
            if kind == "create_session":
                tell("name " + request["username"])
                answer = {"type": "auth_message", "auth_message_type": "secret", "auth_message": "Password:"}
            elif kind == "post_auth_message_response":
                tell("password " + request["response"])
                time.sleep(float(open(folder + "/slow").read()))
                if request["response"] != "right":
                    answer = {"type": "error", "error_type": "auth_error", "description": "AUTH_ERR"}
                link.setblocking(False)
                try:
                    if link.recv(1, socket.MSG_PEEK) == b"": tell("hung up")
                except BlockingIOError: tell("answered")
                link.setblocking(True)
            elif kind == "start_session":
                tell("session")
            data = json.dumps(answer).encode()
            try: link.sendall(struct.pack("=I", len(data)) + data)
            except OSError: return
listener = socket.socket(socket.AF_UNIX)
listener.bind(os.environ["GREETD_SOCK"])
listener.listen()
while True: threading.Thread(target=serve, args=(listener.accept()[0],), daemon=True).start()
EOF
echo 0.2 > "$work/slow"
python3 -I "$work/greetd.py" & greetd=$!

# Prints the numbers of the processes whose command line has this in it.
running() {
    local process
    for process in /proc/[0-9]*; do
        { tr '\0' ' ' < "$process/cmdline"; } 2> /dev/null | grep -q -- "$1" && echo "${process#/proc/}"
    done
}
window() { running '^quickshell .*apps/greeter.qml'; }
is_there() { compgen -G "$XDG_RUNTIME_DIR/mgem-greeter.*/shown" > /dev/null; }
wait_for() { local _; for _ in $(seq "$1"); do "${@:2}" && return; sleep 0.2; done; echo "FAIL waited for: ${*:2}"; failed=1; return 1; }
begin() {
    : > "$work/asked"
    /usr/share/mgem/greeter/start & start=$!
    wait_for 100 is_there || exit 1
    inner="$(hyprctl instances -j | jq -r --arg own "$HYPRLAND_INSTANCE_SIGNATURE" '.[] | select(.instance != $own)')"
    display="$(jq -r .wl_socket <<< "$inner")" instance="$(jq -r .instance <<< "$inner")"
    sleep 1.5
}
# Types in the login screen itself, not in the session around it.
type_in() { WAYLAND_DISPLAY="$display" wtype -s 300 "$@" -s 300; sleep 0.3; }
is_locked() { hyprctl -i "$instance" -j locked | jq -r .locked; }
asked() { grep -v -x answered "$work/asked" | paste -sd ,; }
has() { grep -q -x -- "$1" "$work/asked"; }
picture() { WAYLAND_DISPLAY="$display" grim "/mgem/.project/tools/check/tmp-greeter-$1.png" 2> /dev/null; }

if [ "$1" = faces ]; then
    chfn -f "Anna Lind" <<< "open sesame" > /dev/null
    . "$(dirname "${BASH_SOURCE[0]}")/own_face.sh"
fi
begin
# Nobody else in the container has a full name, so the box for a login name is there at once.
case "$1" in
names)
    type_in "erik" -k Return
    type_in "wrong" -k Return
    sleep 5; picture refused
    type_in "again" -k Return
    sleep 5
    check "after a refusal a password is asked for again" "$(asked)" "name erik,password wrong,name erik,password again"
    type_in -k Escape
    type_in "anna" -k Return
    type_in "right" -k Return
    wait_for 40 has session
    check "Escape asks for another login name" "$(asked | cut -d , -f 5-)" "name anna,password right,session" ;;
faces)
    picture face
    # The screen is too low for it here. tests/tst_login.qml has a higher one.
    check "with the box for the password there is no room for the picture" "$(own_face /mgem/.project/tools/check/tmp-greeter-face.png)" no
    type_in -k Escape; sleep 0.5; picture face-list
    check "it is in the list" "$(own_face /mgem/.project/tools/check/tmp-greeter-face-list.png)" small
    type_in -k Down -k Return; sleep 0.5; type_in "dev" -k Return; sleep 0.5; picture face-typed
    check "a login name that was typed has none, though it is the same account" "$(own_face /mgem/.project/tools/check/tmp-greeter-face-typed.png)" no
    # What anyone can have put there: the login screen comes all the same.
    keep-face /usr/bin/bash dev
    kill -KILL $(window); sleep 1; wait_for 60 is_there; sleep 2; picture face-strange
    check "a strange file is left out" "$(own_face /mgem/.project/tools/check/tmp-greeter-face-strange.png)" no
    type_in "right" -k Return
    wait_for 40 has session
    check "and nobody is kept out by it" "$(tail -n 1 "$work/asked")" session ;;
cancel)
    echo 13 > "$work/slow"
    type_in "erik" -k Return
    type_in "wrong" -k Return
    sleep 7
    type_in -k Escape
    type_in "right" -k Return
    sleep 1; picture waiting
    check "nothing else begins before the check has ended" "$(asked)" "name erik,password wrong"
    echo 0.2 > "$work/slow"
    sleep 8
    check "greetd was heard to the end" "$(tail -n 1 "$work/asked")" answered
    echo 6 > "$work/slow"
    type_in -k Return
    sleep 1.5
    check "what was typed meanwhile was kept" "$(asked)" "name erik,password wrong,name erik,password right"
    kill -KILL $(window)
    wait_for 60 has answered
    sleep 6
    check "the window is gone, and greetd was heard to the end" "$(tail -n 1 "$work/asked")" answered
    check "nobody was logged in by that" "$(grep -c session "$work/asked")" 0
    echo 0.2 > "$work/slow"; wait_for 40 is_there; sleep 1.5
    type_in "anna" -k Return
    type_in "right" -k Return
    wait_for 40 has session
    check "the new window logs in" "$(tail -n 1 "$work/asked")" session ;;
slow)
    # Letters go nowhere during a check, and into the box once it is given up. So the box tells when that was.
    echo 38 > "$work/slow"
    type_in "erik" -k Return
    begun=$EPOCHSECONDS
    type_in "wrong" -k Return
    sleep $((begun + 27 - EPOCHSECONDS)); type_in "early"
    sleep $((begun + 33 - EPOCHSECONDS)); type_in "later"
    echo 0.2 > "$work/slow"
    sleep $((begun + 43 - EPOCHSECONDS)); type_in -k Return
    sleep 1
    check "it is given up after 27 seconds and before 33" "$(asked)" "name erik,password wrong,name erik,password later" ;;
stop)
    echo 5 > "$work/slow"
    type_in "erik" -k Return
    type_in "right" -k Return
    wait_for 20 has "password right"
    kill "$start"; wait "$start"
    check "the window ends at once" "$(window)$(has answered && echo late)" ""
    sleep 6
    check "greetd was heard to the end" "$(tail -n 1 "$work/asked")" answered
    sleep 4
    check "then nothing is left, and nobody was logged in" \
        "$(running '^/usr/libexec/mgem-greeter-login')$(grep session "$work/asked")" "" ;;
window)
    check "Hyprland has locked" "$(is_locked)" true
    for _ in 1 2 3; do
        before="$(window)"
        kill -KILL $before
        sleep 0.1
        type_in -M logo -k q -m logo -k Return
        sleep 2.5; wait_for 40 is_there; sleep 0.5
        check "a window that has crashed leaves the lock, and a new one takes over" \
            "$(is_locked) $(window | wc -w) $([ "$(window)" != "$before" ] && echo new)" "true 1 new"
    done
    check "no program was opened" "$(hyprctl -i "$instance" -j clients | jq length)" 0
    type_in "anna" -k Return
    type_in "right" -k Return
    wait_for 40 has session
    wait "$start"; code=$?
    sleep 0.5
    check "it ends with the login" "$code" 0
    check "nothing of it is left, that could speak with greetd" \
        "$(running '^/usr/libexec/mgem-greeter-login'; running /greeter/window; window; running greeter/greeter.lua)" ""
    check "nor its folder" "$(compgen -G "$XDG_RUNTIME_DIR/mgem-greeter.*")" ""
    begin
    kill "$start"; wait "$start"
    begin
    # Killed, it can end nothing of what it has started.
    kill -KILL "$start" "$(cat "$XDG_RUNTIME_DIR"/mgem-greeter.*/hyprland)"
    begin
    sleep 3
    check "one window alone after an end, a kill and new starts" "$(window | wc -w)" 1 ;;
esac
kill "$start" "$greetd" 2> /dev/null; wait "$start" 2> /dev/null
exit "$failed"
