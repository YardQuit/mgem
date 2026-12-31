#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks the Keys window and the reminder in a real MGEM session, with keys, a pinentry and a key server that are made
# up. The parts:
#   own_keys_window.sh renew      renewing, a wrong password, and a window for one that nobody answers
#   own_keys_window.sh send       sending and looking up keys, and what is asked before
#   own_keys_window.sh delete     deleting
#   own_keys_window.sh make       making a key, with what is offered then
#   own_keys_window.sh files      files that are there already, and taking in keys
#   own_keys_window.sh secret     a file with the secret part of somebody's key
#   own_keys_window.sh saved      that the key chosen before something is saved is the one chosen after it
#   own_keys_window.sh ours       asking at once whether keys that came with a secret part are one's own
#   own_keys_window.sh looks      pictures of that question and of the list, light and dark
#   own_keys_window.sh moved      a key whose file is moved while the window is open
#   own_keys_window.sh sshname    taking in and making under a name and into a folder that are chosen
#   own_keys_window.sh hasty      a double click and a held Return on the way to the name of a key's file
#   own_keys_window.sh folders    many folders below ~/.ssh, and where the name's box and button then are
#   own_keys_window.sh looking    what a look that is under way does to what is open, with a made-up ssh-agent
#   own_keys_window.sh ssh        making, copying, renewing and deleting an SSH key
#   own_keys_window.sh sshtake    taking in one, and what is shown when gpg cannot be asked
#   own_keys_window.sh close      closing the window while something is being done
#   own_keys_window.sh keeper     what is asked after something was stopped
#   own_keys_window.sh reminder   what the session tells of
# Runs inside a session on a screen of 1280 x 720 at scale 1, started by "dev session", which gives it "point", "click"
# and "type".
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
. /mgem/tests/made_up_keys.sh
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
# Waits up to five seconds for what a command prints to become this.
soon() { # what is checked, what is expected, command
    local found
    for _ in $(seq 50); do found="$("${@:3}" 2> /dev/null)"; [ "$found" = "$2" ] && break; sleep 0.1; done
    check "$1" "$found" "$2"
}
picture() { grim "/mgem/.project/tools/check/tmp-$1.png" 2> /dev/null; }
titles() { hyprctl -j clients | jq -r '.[].title' | sort | paste -sd,; }
days() { quietly --with-colons --list-keys -- "$1" | awk -F: -v now="$(date +%s)" \
    '/^pub/ { print int(($7 - now) / 86400 + 0.5) }'; }
names() { quietly --with-colons --list-keys | awk -F: '/^uid/ { sub(/ <.*/, "", $10); print $10 }' | \
    sort | paste -sd,; }
secrets() { quietly --with-colons --list-secret-keys | grep -c ^sec; }
at() { point $((x + $1)) $((y + $2)); click; }  # a place in the window, from its corner
row() { at 100 $((top + 30 * $1)); }            # a row of the keys, from 0
deed() { at 100 $((92 + 30 * $1)); }            # a row of what can be done with one
main() { at 590 613; sleep 0.4; }               # the button at the right
open_window() {
    mgem-keys > "$HOME/window" 2>&1 &
    sleep 2.2
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-keys") | .at | join(" ")')
}
# With a line on keys that end soon the list begins lower.
top=145
mkdir -p "$HOME/.config/mgem"
echo "{ \"keyServer\": \"$address\" }" > "$HOME/.config/mgem/settings.json"
words "one word"

case "$1" in
renew)
    new_key "Anna Lind <anna@example.org>" 2y; new_key "Zoe <zoe@example.org>" 1y 350
    zoe="$(print_of zoe@)" top=172
    bo="$HOME/bo"; ( . /mgem/tests/made_up_keys.sh; words "one word"; new_key "Bo <bo@example.org>" 1y
        quietly --export > "$bo" )
    hyprctl eval "hl.exec_cmd('echo \$PINENTRY_BINARY > $HOME/asks')" > /dev/null
    soon "the session has a window for passwords" /usr/bin/pinentry-qt cat "$HOME/asks"
    words "another word"; open_window
    row 0; main; deed 0; picture renew-chosen; main
    sleep 1; picture renew-wrong
    check "a wrong password renews nothing" "$(days "$zoe")" 15
    words "one word"; main
    soon "the key that ends soon stands first and is renewed" 730 days "$zoe"
    sleep 0.6; picture renew-done
    words wait; top=145; row 1; main; deed 3; main
    soon "the password is asked for" 1 asked
    picture renew-asking; quietly --import "$HOME/bo"
    type -k Escape; sleep 1
    check "Escape gives it up, and not the window" \
        "$(cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ' | grep -c "$HOME/[p]inentry") $(titles)" "0 Keys"
    picture renew-stopped
    # What came here since the keys were read is in the list, so they were read again.
    row 2; main; deed 2; main; sleep 0.4; type "Bo" -k Return
    soon "what was done until then is shown" "Anna Lind,Zoe" names ;;
send)
    new_key "Anna Lind <anna@example.org>" 2y; new_key "Bo <bo@example.org>" 2y; bo="$(print_of bo@)"
    quietly --armor --export -- "$bo" > "$server/$bo.asc"; quietly --yes --delete-secret-and-public-key -- "$bo"
    printf 'info:1:1\npub:%s:22:255:1::\n' "$bo" > "$server/index"
    serve; open_window
    row 0; main; deed 1; main; sleep 0.8; picture send-asked
    check "sending asks first" "$(titles) $(told)" "Keys,Keys "
    type -k Escape; sleep 1
    check "without a yes nothing is sent" "$(titles) $(told)" "Keys "
    main; sleep 0.8; type -k Return
    soon "with one it is" sent told
    sleep 0.6; picture send-done; : > "$server/log"
    row 6; sleep 0.4; type "bo@example.org"; picture send-find
    check "nothing is looked for while one types" "$(told)" ""
    type -k Return
    soon "it is then" "index bo@example.org,get 0x$bo" told
    sleep 0.6; picture send-found
    check "a found key is not taken in" "$(names)" "Anna Lind"
    type -k Escape; sleep 0.4
    check "nor by going back" "$(names) $(titles)" "Anna Lind Keys"
    row 6; sleep 0.4; type "bo@example.org" -k Return; sleep 1; main
    soon "it is when that is said" "Anna Lind,Bo" names ;;
delete)
    new_key "Anna Lind <anna@example.org>" 2y; new_key "Bo <bo@example.org>" 2y; new_key "Cecilia <c@example.org>" 2y
    open_window; row 1; main; deed 6; main; sleep 0.4; picture delete-asked
    type -k Return; sleep 0.8
    check "Return alone deletes nothing" "$(names) $(titles)" "Anna Lind,Bo,Cecilia Delete a key,Keys"
    type "Cecilia" -k Return; sleep 1; picture delete-wrong
    check "nor does another name" "$(names) $(titles)" "Anna Lind,Bo,Cecilia Keys"
    main; sleep 0.4; type "Bo"; type -k Escape; sleep 0.6
    check "nor the right one without a yes" "$(names)" "Anna Lind,Bo,Cecilia"
    main; sleep 0.4; type "Bo" -k Return
    soon "the chosen key goes when its name is typed" "Anna Lind,Cecilia" names ;;
make)
    open_window; row 2; sleep 0.4; type "Dora Ek" -k Return; type "nowhere" -k Return; sleep 0.6; picture make-address
    check "without an address no key is made" "$(names)" ""
    type -M ctrl -k a -m ctrl "dora@example.org" -k Return
    soon "a key is made" "Dora Ek" names
    sleep 1.2; picture make-offer; type -k Return; sleep 1; picture make-place; type -k Return
    saved() { stat -c '%a %n' "$HOME"/*.asc 2> /dev/null | sed "s|$HOME/||" | paste -sd,; }
    soon "a backup is offered and saved" "600 dora-ek-secret.asc" saved
    sleep 1.2; picture make-certificate; type -k Return; sleep 1; type -k Return
    soon "so is the certificate that takes it back" "600 dora-ek-revocation.asc,600 dora-ek-secret.asc" saved
    sleep 0.6; picture make-done
    check "and then no more" "$(titles)" Keys
    grep -v "Wayland\|INFO" "$HOME/window" ;;
files)
    new_key "Anna Lind <anna@example.org>" 2y; new_key "Bo <bo@example.org>" 2y
    quietly --armor --export -- bo@ > "$HOME/zz.asc"; quietly --yes --delete-secret-and-public-key -- "$(print_of bo@)"
    echo mine > "$HOME/anna-lind.asc"
    open_window; row 0; main; deed 2; main; sleep 1; type -k Return; sleep 1; picture files-there
    check "a file that is there is asked about" "$(titles) $(cat "$HOME/anna-lind.asc")" "Keys,Keys mine"
    type -k Escape; sleep 0.6
    check "and stays without a yes" "$(titles) $(cat "$HOME/anna-lind.asc")" "Keys mine"
    main; sleep 1; type -k Return; sleep 1; type -k Return
    first() { head -c 26 "$HOME/anna-lind.asc"; }
    soon "it is replaced with one" "-----BEGIN PGP PUBLIC KEY " first
    sleep 0.6; row 5; main; sleep 1; type "zz" -k Return; sleep 1.2; picture files-shown
    check "what is in a file is shown, and not taken in" "$(names)" "Anna Lind"
    main
    soon "it is when that is said" "Anna Lind,Bo" names ;;
secret)
    new_key "Anna Lind <anna@example.org>" 2y
    # A key of somebody with its secret part, where the public one is here.
    ( . /mgem/tests/made_up_keys.sh; words "one word"; new_key "Eva <e@example.org>" 1y
        quietly --armor --export > /tmp/eva; quietly --armor --export-secret-keys > /tmp/eva.key )
    quietly --import /tmp/eva; mv /tmp/eva.key "$HOME/zzz.asc"; open_window
    row 6; main; sleep 1; type "zzz" -k Return; sleep 1.2; main; sleep 0.6; picture files-secret
    check "a secret part is asked about" "$(titles) $(secrets)" "Keys,Keys 1"
    type -k Escape; sleep 0.4
    check "and not taken in without a yes" "$(titles) $(secrets)" "Keys 1"
    main; sleep 0.8
    # Back in the window behind it, and then Return in the question.
    question="$(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-keys" and .size[0] < 500) | .address')"
    at 510 613; sleep 0.4; picture secret-behind
    hyprctl eval "hl.dispatch(hl.dsp.focus({ window = 'address:$question' }))" > /dev/null; sleep 0.4; type -k Return
    soon "it is with one, whatever the window shows by then" 2 secrets
    soon "and then it is asked whether the key is one's own" "Keys,Keys" titles ;;
saved)
    new_ssh_key kim Kim; new_ssh_key zed Zed; open_window
    # Into the folder of the keys, under another name than the key has.
    row 1; main; deed 4; main; sleep 1; type -M ctrl -k a -m ctrl "$HOME/.ssh/other.pub" -k Return; sleep 1.2
    picture saved-ssh
    check "the public part is saved" "$(cat "$HOME/.ssh/other.pub")" "$(cat "$HOME/.ssh/zed.pub")"
    main; deed 3; main; sleep 0.8
    check "and the key that was chosen still is" "$(timeout 3 wl-paste -n)" "$(cat "$HOME/.ssh/zed.pub")"
    hyprctl eval "hl.dispatch(hl.dsp.window.close({ window = 'class:mgem-keys' }))" > /dev/null; sleep 1
    rm -r "${HOME:?}/.ssh"; new_key "Anna Lind <anna@example.org>" 2y; new_key "Bo <bo@example.org>" 2y
    open_window; row 1; main; deed 2; main; sleep 1; type -k Return; sleep 1.2; picture saved-gpg
    main; deed 6; main; sleep 0.6; type "Bo" -k Return
    soon "so is a GPG key, which the name typed then deletes" "Anna Lind" names
    # A second backup is proposed under a name that no file has.
    backups() { ls "$HOME" | grep -- -secret | paste -sd,; }
    for _ in 1 2; do row 0; main; deed 4; main; sleep 0.8; type -k Return; sleep 1.2; type -k Return; sleep 1.5; done
    check "an older backup stays, and the next one gets a name of its own" "$(backups)" \
        "anna-lind-secret-2.asc,anna-lind-secret.asc" ;;
ours|looks)
    # One's own, two of one's own from another computer, and one of somebody else without a secret part, in one file.
    # Their names give the order in which they are asked about.
    new_key "Anna Lind <anna@example.org>" 2y; quietly --export-secret-keys > "$HOME/zzz.gpg"
    ( . /mgem/tests/made_up_keys.sh; words "one word"; new_key "Bo <bo@example.org>" 2y
        new_key "Eva <eva@example.org>" 2y; quietly --export-secret-keys > /tmp/two )
    ( . /mgem/tests/made_up_keys.sh; new_key "Cecilia <c@example.org>" 2y; quietly --export > /tmp/public )
    cat /tmp/two /tmp/public >> "$HOME/zzz.gpg"
    mine() { quietly --with-colons --list-keys | awk -F: '/^pub/ { trust = $9 } /^uid/ && trust == "u" \
        { sub(/ <.*/, "", $10); print $10; trust = "" }' | sort | paste -sd,; }
    question() { hyprctl -j clients | jq -r '.[] | select(.class == "mgem-keys" and .size[0] < 500) | '"$1"; }
    asking() { question .title | wc -l; }
    # The button that agrees, at the right below.
    agree() { local qx qy wide high
        read -r qx qy wide high < <(question '"\(.at[0]) \(.at[1]) \(.size[0]) \(.size[1])"')
        point $((qx + wide - 60)) $((qy + high - 34)); click; }
    take_in() {
        open_window; row 5; main; sleep 1; type "zzz" -k Return; sleep 1.5; main; sleep 0.8; type -k Return; sleep 1.8
    }
    if [ "$1" = looks ]; then
        for look in light dark; do
            [ "$look" = light ] || jq -c '.dark = true' "$HOME/.config/mgem/settings.json" > "$HOME/s"
            [ "$look" = light ] || mv "$HOME/s" "$HOME/.config/mgem/settings.json"
            take_in; picture "$look-question"
            type -k Escape; sleep 0.8; type -k Escape; sleep 0.8; picture "$look-list"
            row 1; sleep 0.6; picture "$look-chosen"
            check "$look: both questions were left, and nothing is one's own but Anna" "$(asking) $(mine)" "0 Anna Lind"
            hyprctl eval "hl.dispatch(hl.dsp.window.close({ window = 'class:mgem-keys' }))" > /dev/null; sleep 1
            for one in bo@ eva@ c@; do quietly --yes --delete-secret-and-public-key -- "$(print_of "$one")"; done
        done
        exit "$failed"
    fi
    take_in ours
    soon "after taking in it is asked whether a key is one's own" 1 asking
    check "which all that came with a secret part are not yet" "$(secrets) $(mine)" "3 Anna Lind"
    sleep 0.7; type -k Return; sleep 1
    check "a Return that was not meant for it says nothing" "$(asking) $(mine)" "1 Anna Lind"
    agree
    soon "yes does what \"This key is mine\" does" "Anna Lind,Bo" mine
    sleep 1.5
    soon "and the next one is asked about" 1 asking
    type -k Escape; sleep 1.5
    check "no leaves it, and there is no question for the public key or for one's own" "$(asking) $(mine)" \
        "0 Anna Lind,Bo"
    # The list: Anna, Bo, then Eva who is still to be said.
    row 2; sleep 0.4; picture ours-chosen
    main; sleep 0.8
    check "the first button of such a key asks the same" "$(asking)" 1
    type -k Return
    soon "and there Return answers, as before" "Anna Lind,Bo,Eva" mine ;;
moved)
    new_ssh_key kim Kim; new_ssh_key zed Zed; mkdir "$HOME/.ssh/keys"; open_window
    copied() { timeout 3 wl-paste -n 2> /dev/null; }
    row 1
    mv "$HOME/.ssh/zed" "$HOME/.ssh/zed.pub" "$HOME/.ssh/keys/"
    main; deed 3; main; sleep 1.8; picture moved-gone
    check "nothing is done from a list that is out of date" "$(copied)" ""
    main; deed 3; main; sleep 0.8
    check "which is read again, with the same key chosen" "$(copied)" "$(cat "$HOME/.ssh/keys/zed.pub")"
    wl-copy --clear
    mkdir "$HOME/.ssh/later"; mv "$HOME/.ssh/keys/zed" "$HOME/.ssh/keys/zed.pub" "$HOME/.ssh/later/"
    # Away to another window and back.
    hyprctl eval "hl.exec_cmd('mgem-files $HOME')" > /dev/null; sleep 2.5
    hyprctl eval "hl.dispatch(hl.dsp.window.close({ window = 'class:mgem-files' }))" > /dev/null; sleep 2
    picture moved-back
    main; deed 3; main; sleep 0.8
    check "coming back to the window reads it, with the same key chosen" "$(copied)" \
        "$(cat "$HOME/.ssh/later/zed.pub")" ;;
hasty)
    new_ssh_key zzz Open ""; mv "$HOME/.ssh/zzz" "$HOME/zzz.key"; rm -r "${HOME:?}/.ssh"
    there() { ls -A "$HOME/.ssh" 2> /dev/null | paste -sd,; }
    found() { open_window; row 3; main; sleep 1; type "zzz" -k Return; sleep 1.5; }
    found; point $((x + 590)) $((y + 613)); click; sleep 0.1; click; sleep 1.5
    check "a double click on \"Take in\" takes nothing in" "$(there)" ""
    picture hasty-step
    type -k Escape; sleep 0.8; row 3; main; sleep 1; type "zzz" -k Return; sleep 1.5
    # Sooner than "type" would, which waits first.
    point $((x + 590)) $((y + 613)); WAYLAND_DISPLAY=wayland-0 wlrctl pointer click left
    wtype -s 100 -k Return; sleep 1.5
    check "nor does a Return right after it" "$(there)" ""
    type -k Return
    soon "a Return after the pause does" id_ed25519,id_ed25519.pub there
    sleep 0.8; rm -r "${HOME:?}/.ssh"
    hyprctl eval "hl.dispatch(hl.dsp.window.close({ window = 'class:mgem-keys' }))" > /dev/null; sleep 1
    open_window; row 1; sleep 0.4; type "Zed" -P Return -s 2000 -p Return; sleep 1.5
    check "a Return that is held makes no key" "$(there)" ""
    picture hasty-held
    type -k Return
    soon "and the next one does" id_ed25519,id_ed25519.pub there ;;
folders)
    for n in {01..12}; do mkdir -p "$HOME/.ssh/a-folder-with-a-long-name-$n"; done
    there() { (cd "$HOME/.ssh" && find . -type f | sort | paste -sd,); }
    open_window; row 1; sleep 0.4; type "Zed" -k Return; sleep 1.5; picture folders
    main
    soon "with many folders the button stays where it is" "./id_ed25519,./id_ed25519.pub" there
    sleep 1.2; type -k Escape; sleep 0.8
    hyprctl eval "hl.dispatch(hl.dsp.window.close({ window = 'class:mgem-keys' }))" > /dev/null; sleep 1
    new_ssh_key zzz Open ""; mv "$HOME/.ssh/zzz" "$HOME/zzz.key"; rm "$HOME/.ssh/zzz.pub" "${HOME:?}"/.ssh/id_*
    # With no key left, the row to take one in is the fifth.
    open_window; row 3; main; sleep 1; type "zzz" -k Return; sleep 1.5; main; sleep 0.8; picture folders-take
    main
    soon "and so it does where a key is taken in" "./id_ed25519,./id_ed25519.pub" there ;;
looking)
    # An agent that has no keys, and says so after as many seconds as the file "delay" tells.
    cat > "$HOME/agent.py" <<'AGENT'
import os, socket, threading, time
home = os.environ["HOME"]
def serve(one):
    while one.recv(65536):
        with open(home + "/delay") as file:
            delay = float(file.read())
        with open(home + "/agent-asked", "a") as file:
            file.write("asked\n")
        time.sleep(delay)
        one.sendall(bytes([0, 0, 0, 1 + 4, 12, 0, 0, 0, 0]))
with socket.socket(socket.AF_UNIX) as server:
    server.bind(home + "/agent.sock")
    server.listen()
    while True:
        threading.Thread(target=serve, args=(server.accept()[0],), daemon=True).start()
AGENT
    echo 0 > "$HOME/delay"; : > "$HOME/agent-asked"; python3 "$HOME/agent.py" & serving=$!
    export SSH_AUTH_SOCK="$HOME/agent.sock"; sleep 0.5
    new_ssh_key kim Kim; new_ssh_key zed Zed
    mkdir "$HOME/.ssh/old"; cp "$HOME/.ssh/kim" "$HOME/.ssh/kim.pub" "$HOME/.ssh/old/"
    asked_agent() { grep -c asked "$HOME/agent-asked"; }
    # Away to another window and back.
    back() {
        hyprctl eval "hl.exec_cmd('mgem-files $HOME')" > /dev/null; sleep 2
        hyprctl eval "hl.dispatch(hl.dsp.window.close({ window = 'class:mgem-files' }))" > /dev/null; sleep 0.3
        hyprctl eval "hl.dispatch(hl.dsp.focus({ window = 'title:^Keys$' }))" > /dev/null; sleep 0.7
    }
    # The left edge of the list, which no question covers.
    strip() { grim -g "$((x + 10)),$((y + 110)) 100x330" - | md5sum; }
    # Whether the list of keys is shown, which alone has the buttons for the reminder.
    listed() { at 246 60; sleep 0.5; jq -r .keyReminder "$HOME/.config/mgem/settings.json"; at 189 60; sleep 0.5; }
    open_window
    # "Delete" for Zed, the seventh thing that can be done with it.
    row 2; main; deed 9; main; sleep 0.8
    check "the question before deleting is open" "$(titles)" "Delete a key,Keys"
    before="$(asked_agent)"; back
    check "with a question open, coming back looks at nothing" "$(asked_agent)" "$before"
    hyprctl eval "hl.dispatch(hl.dsp.focus({ window = 'title:^Delete a key$' }))" > /dev/null; sleep 0.3
    # Closing the question is a way back to the window too.
    type -k Escape; sleep 0.8; before="$(asked_agent)"; back
    check "without one it looks" "$(asked_agent)" "$((before + 1))"
    rm "${HOME:?}/.ssh/zed" "${HOME:?}/.ssh/zed.pub"; echo 5 > "$HOME/delay"; back
    main; sleep 0.8; shown="$(strip)"; sleep 5
    check "what is found while a question is open changes nothing under it" "$(titles) $(strip)" \
        "Delete a key,Keys $shown"
    echo 0 > "$HOME/delay"; type -k Escape; sleep 0.8; back
    check "coming back to what can be done with a key that is gone closes it" "$(listed)" false
    # The rows: Kim in ~/.ssh, then in old.
    row 0; main; chmod 644 "$HOME/.ssh/kim"; back; deed 5; main; sleep 0.8
    check "what can be done is about the key as it is now" "$(titles)" "Keys,Keys"
    type -k Escape; sleep 0.8; type -k Escape; sleep 0.8; chmod 600 "$HOME/.ssh/kim"; back
    row 0; main; rm "${HOME:?}/.ssh/kim" "${HOME:?}/.ssh/kim.pub"; back; picture looking-closed
    check "it never goes over to the same key in another file" "$(listed)" false
    # A look that was begun before something was done, and ends after it.
    new_ssh_key zed Zed; back
    echo 8 > "$HOME/delay"; before="$(asked_agent)"; back
    check "a look is under way" "$(asked_agent)" "$((before + 1))"
    echo 0 > "$HOME/delay"; row 1; main; deed 9; main; sleep 0.8; type "Zed" -k Return; sleep 1.5
    check "a key is deleted meanwhile" "$(ls "$HOME/.ssh")" old
    shown="$(strip)"; sleep 6
    check "and what was looked at before does not bring it back" "$(strip)" "$shown" ;;
ssh)
    there() { ls -A "$HOME/.ssh" 2> /dev/null | paste -sd,; }
    saved() { stat -c '%a %n' "$HOME"/*.key 2> /dev/null | sed "s|$HOME/||" | paste -sd,; }
    open_window; row 1; sleep 0.4; picture ssh-name; type "Kim at home" -k Return
    sleep 1.2; picture ssh-file
    check "the name of the file is asked before a key is made" "$(there)" ""
    type -k Return
    soon "an SSH key is made" id_ed25519,id_ed25519.pub there
    sleep 1.2; picture ssh-offer; type -k Return; sleep 1; type -k Return
    soon "a backup is offered and saved" "600 kim-at-home-secret.key" saved
    sleep 0.8; picture ssh-list
    check "and then no more" "$(titles)" Keys
    row 0; sleep 0.3; picture ssh-chosen; main; deed 3; main; sleep 0.8; picture ssh-copied
    check "the public part is on the clipboard" "$(timeout 3 wl-paste -n)" "$(cat "$HOME/.ssh/id_ed25519.pub")"
    main; deed 6; main; sleep 0.8; picture ssh-renew
    check "renewing asks first" "$(titles) $(there)" "Keys,Keys id_ed25519,id_ed25519.pub"
    type -k Return
    count() { ls "$HOME/.ssh" | wc -l; }
    soon "a new key is made beside the old one" 4 count
    sleep 1.2; type -k Escape; sleep 0.5; picture ssh-renewed
    row 0; main; deed 8; main; sleep 0.4; picture ssh-delete; type "Kim at home" -k Return
    soon "the chosen key goes when its name is typed" 2 count
    check "and the other stays" "$(cut -d' ' -f3- "$HOME"/.ssh/*.pub)" "Kim at home $(date +%F)" ;;
sshname)
    new_ssh_key zzz Kim; mv "$HOME/.ssh/zzz" "$HOME/zzz.key"; rm -r "${HOME:?}/.ssh"; mkdir -p "$HOME/.ssh/work"
    there() { (cd "$HOME/.ssh" && find . -type f | sort | paste -sd,); }
    rename() { type -M ctrl -k a -m ctrl "$1" -k Return; sleep 1.2; }
    folder() { at 131 419; sleep 0.3; }         # the button of the folder work, above the words
    open_window; row 3; main; sleep 1; type "zzz" -k Return; sleep 1.5; main; sleep 0.8
    rename config; picture sshname-refused
    check "a name that ssh needs is refused, and nothing written" "$(there)" ""
    folder; picture sshname-folder
    rename mine
    check "the key is taken in under the chosen name and into the chosen folder" "$(there)" \
        "./work/mine,./work/mine.pub"
    sleep 0.6; picture sshname-taken
    # With one key there, the row to make one is the fifth.
    row 2; type "Zed" -k Return; sleep 1.5; picture sshname-make
    folder; rename made
    soon "a key is made under the chosen name and into the chosen folder" \
        "./work/made,./work/made.pub,./work/mine,./work/mine.pub" there
    sleep 1.2; picture sshname-offer; type -k Escape; sleep 0.8; picture sshname-made ;;
sshtake)
    new_ssh_key zzz Kim; new_ssh_key yyy Open ""
    mv "$HOME/.ssh/zzz" "$HOME/zzz.key"; mv "$HOME/.ssh/yyy" "$HOME/yyy.key"; rm -r "${HOME:?}/.ssh"
    there() { ls -A "$HOME/.ssh" 2> /dev/null | paste -sd,; }
    open_window; row 3; main; sleep 1; type "zzz" -k Return; sleep 1.5; picture ssh-found
    check "what is in a file is shown, and not taken in" "$(titles) $(there)" "Keys "
    main; sleep 0.8; picture ssh-taking
    check "the name of the copy is asked first" "$(titles) $(there)" "Keys "
    type -k Return
    soon "with a yes and its password it is taken in" id_ed25519,id_ed25519.pub there
    sleep 0.6; picture ssh-taken
    row 4; main; sleep 1; type "yyy" -k Return; sleep 1.5; main; sleep 0.8; type -k Return; sleep 1.5
    picture ssh-open; check "one without a password can be given one at once" "$(titles) $(there | tr , '\n' | wc -l)" \
        "Keys,Keys 4"
    type -k Return; opens() { ssh-keygen -y -P "one word" -f "$HOME/.ssh/id_ed25519_open" | cut -d' ' -f3
        ssh-keygen -y -P "" -f "$HOME/.ssh/id_ed25519_open" 2> /dev/null; }
    soon "and then it is locked" Open opens; sleep 0.5
    type -k Escape; sleep 0.5
    # A folder that gpg cannot use.
    new_key "Anna Lind <anna@example.org>" 2y; gpgconf --kill all; echo "keyring" > "$GNUPGHOME/gpg.conf"
    chmod 000 "$GNUPGHOME"; open_window; picture ssh-alone; row 0; main; deed 3; main; sleep 0.8
    check "the SSH keys are there when those of gpg cannot be read" "$(timeout 3 wl-paste -n | cut -d' ' -f1,3-)" \
        "ssh-ed25519 Kim"
    chmod 700 "$GNUPGHOME" ;;
close)
    new_ssh_key k Kim; before="$(md5sum < "$HOME/.ssh/k")"
    copies() { find "$XDG_RUNTIME_DIR" -path '*mgem-*' -name key | wc -l; }
    folders() { find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'mgem-keys-*' | wc -l; }
    at_work() { cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ' | grep -c -e "$HOME/[p]inentry" -e '/Keys/[a-z]*[.]py'; }
    close() { hyprctl eval "hl.dispatch(hl.dsp.window.close({ window = 'class:mgem-keys' }))" > /dev/null; }
    words wait; open_window; row 0; main; deed 5; main
    soon "the password is asked for" 1 asked
    check "with no copy of the key" "$(copies)" 0
    close; soon "closing the window ends it all" "0 " eval 'echo "$(at_work) $(titles)"'
    check "and the key is as it was" "$(copies) $(md5sum < "$HOME/.ssh/k")" "0 $before"
    # A key that gpg is making.
    words wait; open_window; row 3; sleep 0.4; type "Dora Ek" -k Return; type "dora@example.org" -k Return
    soon "a password for a new key is asked for" 1 asked
    close; soon "closing the window gives that up" "0 " eval 'echo "$(at_work) $(titles)"'
    check "and no part of the key is left" "$(names) $(ls "$GNUPGHOME/private-keys-v1.d" 2> /dev/null | wc -l)" " 0"
    # A server that takes the question and says nothing.
    python3 -c 'import socket, time
with socket.create_server(("127.0.0.1", 11371)) as server:
    time.sleep(60)' & serving=$!
    open_window; row 6; sleep 0.4; type "bo@example.org" -k Return
    soon "a server is asked, by a gpg with a folder of its own" 1 folders
    close; sleep 0.3; check "the window is gone at once" "$(titles)" ""
    soon "and the folder when gpg has ended" "0 0" eval 'echo "$(folders) $(at_work)"' ;;
keeper)
    # A script that still answers when it is told to end, and one more question before it has.
    cat > "$HOME/slow.py" <<'PY'
import json, signal, sys, time
def end(*_):
    print(json.dumps({"from": "first"}), flush=True)
    time.sleep(0.5)
    sys.exit()
signal.signal(signal.SIGTERM, end)
for line in sys.stdin:
    if json.loads(line)["do"] == "wait":
        time.sleep(10)
    print(json.dumps({"from": json.loads(line)["do"]}), flush=True)
PY
    cat > "$HOME/keeper.qml" <<QML
import QtQuick
import Quickshell
ShellRoot {
    id: root
    property var keeper: Qt.createComponent("file:///usr/share/mgem/qml/Mgem/Keys/Keeper.qml")
        .createObject(root, { script: "$HOME/slow.py" })
    Component.onCompleted: keeper.ask({ do: "wait" }, answer => console.info("first got", JSON.stringify(answer)))
    Timer { interval: 1000; running: true; onTriggered: {
        root.keeper.stop();
        root.keeper.ask({ do: "second" }, answer => {
            console.info("second got", JSON.stringify(answer));
            Qt.quit();
        });
    } }
}
QML
    QML_IMPORT_PATH=/usr/share/mgem/qml timeout 8 qs -p "$HOME/keeper.qml" --no-color > "$HOME/told" 2>&1
    check "an answer to what was stopped is not one to the next question" \
        "$(grep -o '[a-z]* got .*' "$HOME/told" | paste -sd,)" \
        'first got {"problem":"stopped"},second got {"from":"second"}' ;;
reminder)
    new_key "Anna Lind <anna@example.org>" 2y; new_key "Zoe <zoe@example.org>" 1y 350
    new_key "Bo <bo@example.org>" 1y 350
    quietly --armor --export -- bo@ > "$HOME/bo"; quietly --yes --delete-secret-and-public-key -- "$(print_of bo@)"
    quietly --import "$HOME/bo"
    end_shell() {
        for process in /proc/[0-9]*; do
            tr '\0' ' ' < "$process/cmdline" | grep -q 'apps/shell.qml' && kill "${process#/proc/}"
        done 2> /dev/null
        sleep 0.5
    }
    shell() {
        end_shell
        hyprctl eval "hl.exec_cmd('env HOME=$HOME GNUPGHOME=$GNUPGHOME PATH=$PATH MGEM_MINUTE=1 mgem-shell > /tmp/shell.log 2>&1')" > /dev/null
        sleep 3.5
    }
    record="$HOME/.local/state/mgem/keys.json"
    zoe="$(print_of zoe@)"
    echo '{ "keyReminder": false }' > "$HOME/.config/mgem/settings.json"
    shell
    check "switched off it says nothing" "$(titles) $(ls "$record" 2> /dev/null)" " "
    echo '{}' > "$HOME/.config/mgem/settings.json"
    shell; picture reminder
    check "it tells of a key that ends soon" "$(titles) $(jq -c .keys "$record")" "Keys [\"$zoe\"]"
    type -k Escape; sleep 0.4
    check "and is closed by Escape" "$(titles)" ""
    shell
    check "it says so once a day, whatever happens to the session" "$(titles)" ""
    jq -c '.day = "2020-01-01"' "$record" > "$HOME/r" && mv "$HOME/r" "$record"
    shell
    check "and again on another day" "$(titles)" Keys
    type -k Return; sleep 2.5; picture reminder-window
    check "from there the window is opened" "$(hyprctl -j clients | jq -r '.[].class')" mgem-keys
    read -r x y < <(hyprctl -j clients | jq -r '.[] | select(.class == "mgem-keys") | .at | join(" ")')
    at 247 61; sleep 0.6; picture reminder-off
    check "where it can be switched off" "$(jq -c . "$HOME/.config/mgem/settings.json")" '{"keyReminder":false}'
    end_shell ;;
esac
exit "$failed"
