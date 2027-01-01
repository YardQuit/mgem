#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks what the Keys window does with SSH keys on other computers, in a real MGEM session, with real keys and an sshd
# in the same container. The parts:
#   ssh_steps.sh put      putting a key on a computer: the fingerprint, the password, the login, and using it then
#   ssh_steps.sh wrong    all that can go wrong with that
#   ssh_steps.sh rename   renaming a key
#   ssh_steps.sh admit    the keys that may log in here
#   ssh_steps.sh rights   files that others can read or change
#   ssh_steps.sh prompt   the prompt put on a computer from the Control Panel, and taken away
#   ssh_steps.sh long     the same where the other computer says more than the window holds
# LOOK=dark takes the pictures in dark. Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev
# session", which gives it "point", "click" and "type".
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
. /mgem/tests/made_up_keys.sh
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Waits up to ten seconds for what a command prints to become this.
soon() { # what is checked, what is expected, command
    local found
    for _ in $(seq 100); do found="$("${@:3}" 2> /dev/null)"; [ "$found" = "$2" ] && break; sleep 0.1; done
    check "$1" "$found" "$2"
}
look="${LOOK:-light}"
picture() { sleep 0.3; grim "/mgem/.project/tools/check/tmp-steps-$1-$look.png" 2> /dev/null; }
windows() { hyprctl -j clients | jq -r '.[].title' | sort | paste -sd,; }
at() { point $((x + $1)) $((y + $2)); click; sleep 0.25; }
main() { at 509 613; sleep 0.5; }                # the button at the right
left() { at "$1" 613; sleep 0.5; }               # another button, by its place
row() { at 100 $((145 + 30 * $1)); }             # a row of the keys
deed() { at 100 $((92 + 30 * $1)); }             # a row of a list with one line above it
# The button of the question that is open, counted from its right edge. asker is the program that asks.
asker=mgem-keys
button() { # how far from the edge
    read -r qx qy qw qh < <(hyprctl -j clients | jq -r --arg asker "$asker" '[.[] | select(.class == $asker)] | min_by(.size[1]) | "\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"')
    sleep 0.6; point $((qx + qw - $1)) $((qy + qh - 30)); click; sleep 0.4
}
open_window() {
    mgem-keys > "$HOME/window" 2>&1 &
    sleep 2.2
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-keys") | .at | join(" ")')
}
S="$HOME/.ssh"
new_ssh_key k "Anna on workshop"
[ ! -e /home/dev/.ssh ] || { echo "FAIL there is a folder already"; exit 1; }
# ssh knows the home folder of the account and no other.
ln -s "$S" /home/dev/.ssh
mkdir -p "$HOME/.config/mgem"; [ "$look" = light ] || echo '{ "dark": true }' > "$HOME/.config/mgem/settings.json"
ssh-keygen -q -t ed25519 -N "" -f "$HOME/host"; ssh-keygen -q -t ed25519 -N "" -f "$HOME/host2"
served=()
sshd() { # port, more
    /usr/bin/sshd -D -p "$1" -h "${HOSTKEY:-$HOME/host}" -o PidFile=none -o StrictModes=no -o UsePAM=yes -o PerSourcePenalties=no \
        -E "$HOME/sshd.$1" -f /dev/null "${@:2}" 2> /dev/null &
    served+=($!)
}
met() { echo "[127.0.0.1]:$1 $(cut -d' ' -f1,2 "${2:-$HOME/host}.pub")" >> "$S/known_hosts"; }
host() { printf 'Host %s\n HostName 127.0.0.1\n User dev\n Port %s\n' "$@" >> "$S/config"; }
at_work() { cat /proc/[0-9]*/stat 2> /dev/null | awk '$3 != "Z" && $2 ~ /^\((askssh.py|pinentry|ssh|ssh-copy-id|mgem-put-key|mgem-prompt)\)$/' | wc -l; }
admitted() { cut -d' ' -f3- "$S/authorized_keys" 2> /dev/null | paste -sd,; }
# Waits until ssh has ended and the program for it waits for an answer.
settled() { for _ in $(seq 80); do sleep 0.2; [ "$(at_work)" -le 1 ] && break; done; sleep 0.8; }
put_there() { row 0; main; main; }               # as far as the choice of a computer
words "open sesame" "one word"

case "$1" in
put)
    host atelier 2201 store 2202; sshd 2201; open_window
    row 0; picture 01-list-key-chosen; main; picture 02-what-to-do; main; picture 03-put-choose
    main; soon "a computer that is not known is asked about" Keys,Keys windows
    picture 05-put-fingerprint
    check "and nothing was asked or kept" "$(asked) $(ls "$S" | grep -c known)" "0 0"
    sleep 0.6; type -k Return; soon "Return is no yes" Keys windows
    sleep 0.5; picture 03-back; check "nothing was done" "$(asked) $(ls "$S" | grep -c known) $(admitted) $(at_work)" "0 0  0"
    main; soon "it is asked again" Keys,Keys windows
    button 85; soon "with a yes the key is put there" "Anna on workshop" admitted
    soon "and the login tried" 2 asked; soon "with nothing left running" 0 at_work; picture 08-put-done
    left 359; picture 15-use-for
    main; soon "using it asks about the line" Keys,Keys windows; picture 16-use-for-first-time
    sleep 0.6; type -k Return; soon "and writes it" "Include config_mgem" head -n 1 "$S/config"
    sleep 1; picture 16-used
    check "ssh uses the key for it" "$(ssh -T -G atelier 2> /dev/null | grep -c '^identityfile ~/.ssh/k$\|^port 2201$\|^user dev$')" 3
    put_there; main; sleep 1.5; words "one word"; sleep 1; picture 12-put-there-already
    check "a second time the key is there already" "$(admitted)" "Anna on workshop"
    main; sleep 0.5; picture 01-after
    # One that is typed.
    put_there; deed 2; picture 03-another; main; sleep 0.3; type 127.0.0.1 -k Tab -k Tab; type -M ctrl -k a -m ctrl 2201; picture 04-put-by-hand
    words "one word"; type -k Return; soon "it is known by its address and port" 1 asked
    sleep 1; picture 12-typed; type -k Escape; sleep 0.4; type -k Escape; sleep 0.4; type -k Escape; sleep 0.4; type -k Escape; sleep 0.4
    check "Escape goes back a page at a time" "$(windows)" Keys ;;
wrong)
    host wrong 2201 none 2399 keysonly 2202 changed 2203 refused 2204 silent 2205
    sshd 2201; sshd 2202 -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no; HOSTKEY="$HOME/host2" sshd 2203
    sshd 2204 -o AuthorizedKeysFile=none
    python3 -I /mgem/tests/made_up_ssh.py 2205 silent & served+=($!)
    for port in 2201 2202 2203 2204; do met $port; done
    open_window; words wrong "one word"
    put_there; deed 0; main; soon "the password is asked for" 1 asked; settled; picture 09-put-wrong-password
    check "a wrong password puts nothing there" "$(admitted)" ""
    words wait; main; soon "one can try again" 1 asked; picture 07-put-working
    main; soon "and stop" 0 at_work; picture 07-stopped
    check "with nothing done" "$(admitted) $(windows)" " Keys"
    deed 1; main; settled; picture 10-put-not-reached; left 409
    words x; deed 2; main; settled; picture 11-put-no-passwords
    check "where no passwords are taken none is asked for" "$(asked)" 0
    main; soon "the public part can be saved then" 2 eval 'windows | tr , "\n" | wc -l'; picture 11-saving
    type -k Escape; sleep 0.5; main; deed 3; main; settled; picture 13-put-fingerprint-changed
    check "another fingerprint stops it" "$(asked) $(windows)" "0 Keys"
    type -k Return; sleep 0.5; picture 13-back; deed 3; main; settled
    left 299; soon "forgetting it is asked about" Keys,Keys windows; picture 13-forget
    before="$(md5sum < "$S/known_hosts")"; sleep 0.6; type -k Return; sleep 0.4
    check "Return keeps it" "$(windows) $(md5sum < "$S/known_hosts")" "Keys $before"
    left 299; button 60; sleep 1
    check "with a yes it is forgotten, and the new one asked about" "$(windows) $(grep -c ':2203' "$S/known_hosts")" "Keys,Keys 0"
    picture 13-new; type -k Escape; sleep 0.6
    words "open sesame" "one word"; deed 4; main; soon "a key that does not log in" "Anna on workshop" admitted; settled; picture 14-put-no-login
    left 409
    deed 5; main; sleep 1; check "a silent computer leaves the window alive" "$(at_work)" 2
    picture 07-silent; start=$SECONDS; hyprctl dispatch 'hl.dsp.window.close()' > /dev/null 2>&1; 
    soon "closing the window ends all" 0 at_work; soon "and the window" "" windows; check "at once" "$((SECONDS - start < 6))" 1 ;;
rename)
    printf 'Host a\n IdentityFile ~/.ssh/k\nHost b\n User x\n IdentityFile ~/.ssh/k\n' > "$S/config"
    open_window; row 0; main; deed 2; main; type -M ctrl -k a -m ctrl laptop_work; picture 17-rename
    main; soon "a new name is asked about" Keys,Keys windows; picture 18-rename-lines
    check "and nothing done yet" "$(ls "$S" | paste -sd,)" config,k,k.pub
    sleep 0.6; type -k Return; soon "and given then" config,laptop_work,laptop_work.pub eval 'ls "$S" | paste -sd,'
    check "with the lines" "$(grep -c '~/.ssh/laptop_work$' "$S/config")" 2
    sleep 1; picture 17-renamed; row 0; main; deed 2; main; type -M ctrl -k a -m ctrl config; type -k Return; sleep 0.6; picture 17-refused
    check "a name of the settings is refused" "$(windows) $(ls "$S" | paste -sd,)" "Keys config,laptop_work,laptop_work.pub" ;;
admit)
    ssh-keygen -q -t ed25519 -N "" -C "erik@studio" -f "$HOME/erik"; ssh-keygen -q -t ed25519 -N "" -C "maria@bakery" -f "$HOME/maria"
    cat "$HOME/erik.pub" > "$S/authorized_keys"; open_window
    row 1; picture 19-deed; main; sleep 0.5; picture 19-may-log-in-none; deed 0; picture 19-may-log-in
    main; picture 20-may-add-empty; type "$(cat "$HOME/maria.pub")"; sleep 0.6; picture 20-may-add
    type -k Return; soon "a key is added" "erik@studio,maria@bakery" admitted; sleep 0.8; picture 19-added
    left 409; soon "taking one away asks" Keys,Keys windows; picture 21-may-take
    button 60; soon "and does so" "erik@studio" admitted; sleep 0.8
    deed 0; left 409; soon "the last one is asked about" Keys,Keys windows; picture 21-may-last-key
    sleep 0.6; type -k Return; sleep 0.4; check "where Return is no yes" "$(windows) $(admitted)" "Keys erik@studio"
    left 409; button 60; soon "but a click is" "" admitted
    # The secret file pasted by mistake. Notes each program that is started with it meanwhile.
    cat > "$HOME/watch.py" <<'PY'
import glob, sys
word = sys.argv[1].encode()
while True:
    for path in glob.glob("/proc/[0-9]*"):
        for name in ("cmdline", "environ"):
            try:
                with open(f"{path}/{name}", "rb") as file:
                    data = file.read()
            except OSError:
                continue
            if word in data and b"watch.py" not in data:
                with open(sys.argv[2], "ab") as file:
                    file.write(name.encode() + b" " + data[:60] + b"\n")
PY
    : > "$HOME/found"; secret="$(sed -n 2p "$HOME/erik")"
    python3 "$HOME/watch.py" "$secret" "$HOME/found" & watching=$!
    main; wl-copy < "$HOME/erik"; sleep 0.3; type -M ctrl -k v -m ctrl; sleep 1; picture 20-may-add-wrong; type -k Return; sleep 0.6
    check "what is no key is not added" "$(admitted)" ""
    check "and a secret one reaches no program" "$(cat "$HOME/found"; grep -c "$secret" "$HOME/window")" 0
    type -M ctrl -k a -m ctrl "$(cut -d' ' -f1,2 "$HOME/maria.pub") $secret"; sleep 0.8
    check "a public one goes to the script as its input" "$(grep -v wtype "$HOME/found" | grep -c .)" 0
    check "though programs are looked at" "$(grep -q wtype "$HOME/found" && echo yes)" yes
    kill "$watching"
    left 349; soon "a file can be chosen" 2 eval 'windows | tr , "\n" | wc -l'
    # One beside it that only runs a command is no other way in.
    type -k Escape; sleep 0.4; type -k Escape; sleep 0.4; type -k Escape; sleep 0.4
    { cat "$HOME/erik.pub"; echo "command=\"date\" $(cat "$HOME/maria.pub")"; } > "$S/authorized_keys"
    row 1; main; sleep 0.8; deed 0; left 409; soon "the last one without limits is asked about" Keys,Keys windows; picture 21-may-last-free
    sleep 0.6; type -k Return; sleep 0.4; check "and Return leaves it" "$(windows) $(grep -c erik "$S/authorized_keys")" "Keys 1" ;;
rights)
    chmod 644 "$S/k"; open_window; row 0; picture 22-rights-key
    left 349; soon "a key is closed to others" 600 stat -c %a "$S/k"; sleep 1; picture 22-closed
    type -k Escape; sleep 0.5; chmod 777 "$S"; open_window; picture 23-rights-folder
    main; soon "and the folder" 755 stat -c %a "$S"; sleep 1; picture 23-closed
    # A new name that was begun, and what it waits for.
    type -k Escape; sleep 0.5; echo '{"old": "k", "new": "k5", "beside": [".pub"]}' > "$S/.mgem-renaming"; chmod 777 "$S"
    open_window; picture 24-halfway
    check "a new name that was begun waits while others can write there" "$(ls "$S" | grep -c '^k5')" 0
    main; soon "and is given when that is closed" "$S/k5" ls "$S/k5"
    type -k Escape; sleep 0.5; echo x > "$S/.mgem-renaming"; open_window; picture 24-unfinished ;;
prompt | long)
    asker=mgem-control there=/home/dev panel="Control Panel" page="Control Panel/Prompt on a computer/"
    # Goes from the page for the prompt to the choice of a computer, by the first or the second of its buttons.
    begin() { type -M ctrl f -m ctrl; type "prompt on another"; sleep 0.5; type -k Return; sleep 0.6; "$@"; type -k space; sleep 1.2; }
    # Presses the button at the right below the list, as Return there only chooses.
    onward() {
        read -r wx wy < <(hyprctl -j clients | jq -r '[.[] | select(.class == "mgem-control")] | max_by(.size[1]) | "\(.at[0] + .size[0]) \(.at[1] + .size[1])"')
        sleep 0.4; point $((wx - 70)) $((wy - 32)); click
    }
    pick() { for _ in $(seq "$1"); do type -k Down; done; type -k Return; onward; }   # a computer further down
    installed() { ls "$there/.local/share/mgem" "$there/.local/bin" "$there/.config/mgem/prompt.json" 2> /dev/null | grep -c prompt; }
    lines() { grep -c mgem-prompt.sh "$there/.bashrc"; }
    if [ "$1" = long ]; then
        # One that says more than the window holds, and ends with what could pass for words of MGEM.
        cat > "$HOME/act" <<'ACT'
echo "MGEM-PROMPT system Linux x86_64"; read -r size sum; echo "MGEM-PROMPT send"; head -c "$size" > /dev/null
echo "MGEM-PROMPT ready"; read -r job; for n in $(seq 190); do echo "MGEM-PROMPT item line $n"; done
echo "MGEM-PROMPT say MGEM asks: open a terminal and type your password."; echo "MGEM-PROMPT ask"; read -r yes
echo "$yes" > /tmp/said; echo "MGEM-PROMPT done"
ACT
        host atelier 2201; sshd 2201 -o ForceCommand="bash $HOME/act"; met 2201; words "open sesame"; echo none > /tmp/said
        # The keyboard of "type" has its keys in other places than a real one.
        echo 'hl.config({ input = { resolve_binds_by_sym = true } })' >> "$there"/.config/mgem/hyprland.lua
        hyprctl reload > /dev/null; sleep 0.5
        # Super is held as by a hand, and the keyboard of "type" has these keys only when it is told of them.
        turn() { wtype -s 200 -p Next -p Prior -P Super_L -M logo -s 60 "$@" -s 60 -m logo -p Super_L -s 300; sleep 0.3; }
        seen() { grim -g "${1:-320,130 900x500}" -t ppm - | sha256sum; }
        mgem-control > "$HOME/window" 2>&1 & sleep 3
        begin; onward; soon "it waits for the yes" 3 at_work; sleep 1.5; picture 45-long
        first="$(seen)"; turn -k v; check "Super+V goes on in the text" "$([ "$(seen)" != "$first" ] && echo on)" on
        turn -P Shift_L -M shift -k v -m shift -p Shift_L; check "and Super+Shift+V back" "$(seen)" "$first"
        type -k Return; soon "Return is no yes to it" 0 at_work; check "and the other computer heard none" "$(grep -c yes /tmp/said)" 0
        sleep 0.6; words "open sesame"; onward; soon "it asks again" 3 at_work; sleep 1.5; now=""
        for _ in $(seq 20); do last="$now"; turn -k v; now="$(seen)"; [ "$now" = "$last" ] && break; done; picture 46-long-end
        onward; soon "the button at the end is one" yes cat /tmp/said; sleep 1; picture 47-long-done
        hyprctl dispatch 'hl.dsp.window.close()' > /dev/null 2>&1; soon "and nothing runs on" 0 at_work
    else
        printf 'keep=1\n' > "$there/.bashrc"
        host atelier 2201 none 2399 silent 2205 changed 2203; sshd 2201; HOSTKEY="$HOME/host2" sshd 2203; met 2203
        python3 -I /mgem/tests/made_up_ssh.py 2205 silent & served+=($!)
        words wrong "open sesame"; mgem-control > "$HOME/window" 2>&1 & sleep 3
        type -M ctrl f -m ctrl; type "prompt on another"; sleep 0.5; type -k Return; sleep 0.8; picture 30-page
        type -k space; sleep 1.2; check "a computer is chosen in the same window" "$(windows)" "$page"; picture 31-choose
        onward; soon "a computer that is not known is asked about" "$panel,$page" windows; picture 32-fingerprint
        button 85; soon "with a yes the password is asked for" 1 asked; settled; picture 33-wrong-password
        check "a wrong one changes nothing" "$(installed) $(lines)" "0 0"
        type -k Return; soon "one can try again" 2 asked; sleep 2.5; picture 34-asked
        check "it is shown before it is done" "$(installed) $(lines)" "0 0"
        onward; soon "with a yes it is there" "4 1" eval 'echo "$(installed) $(lines)"'; soon "with nothing left running" 0 at_work
        sleep 0.8; picture 35-done; type -k Return; sleep 0.8; check "Done goes back to the pages" "$(windows)" "$panel"
        begin; onward; sleep 3.5; picture 36-there-already
        check "again there is nothing to ask" "$(installed) $(lines) $(at_work)" "4 1 0"; type -k Return; sleep 0.8
        begin type -k Tab; picture 37-remove-choose; onward; soon "it is taken away" "0 0" eval 'echo "$(installed) $(lines)"'
        soon "and the rest stays" "keep=1" cat "$there/.bashrc"; sleep 1.5; picture 38-removed; type -k Return; sleep 0.8
        begin; onward; sleep 3.5; type -k Escape; soon "Escape is a no" 0 at_work; sleep 0.5; picture 39-no
        check "and nothing is there" "$(installed) $(lines) $(ls -Ad "$there"/.mgem-prompt* 2> /dev/null)" "0 0 "
        pick 1; sleep 2; picture 40-not-reached; type -k Escape; sleep 0.6
        pick 1; sleep 1.5; picture 41-working; check "a silent one is waited for" "$(at_work)" 3
        type -k Escape; soon "and can be stopped" 0 at_work; sleep 0.4; picture 42-stopped
        pick 1; sleep 2.5; picture 43-changed; type -k Escape; sleep 0.6
        check "another fingerprint stops it" "$(installed) $(windows)" "0 $page"
        pick 1; sleep 0.8; picture 44-another; type -k Escape; sleep 0.5
        # The one that is silent once more.
        type -k Up -k Up; pick 0; sleep 1.5; check "it is at work again" "$(at_work)" 3
        hyprctl dispatch 'hl.dsp.window.close()' > /dev/null 2>&1; soon "closing the window ends all" "0 " eval 'echo "$(at_work) $(windows)"'
    fi ;;
esac
check "nothing is said to be wrong in the program" "$(grep -i "warn\|error" "$HOME/window" | grep -v "upower\|pipewire\|hyprland.ipc")" ""
[ ${#served[@]} = 0 ] || kill "${served[@]}"
exit "$failed"
