#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how a key is put on another computer by mgem-put-key and askssh.py, with real sshds and made-up ones that do
# not behave. The parts:
#   put_key.sh usual    a first time, a second, a wrong password, no passwords, a login that does not work
#   put_key.sh prints   fingerprints that are not known, are others, or change between two steps
#   put_key.sh secret   where passwords go, and to whom not
#   put_key.sh hostile  long texts, odd questions, silence, and stopping
#   put_key.sh ways     the settings of SSH, other keys in them, and a computer on the way
#   put_key.sh prompt   the prompt of Bash in place of a key: shown, put there, taken away, and all that goes wrong
# It makes accounts and changes /etc, so it runs only as the root of a container that is thrown away, in "dev root". It
# needs the helpers built.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
here="$(realpath "$(dirname "$0")")"

if [ "$(id -u)" = 0 ]; then
    ssh-keygen -q -A > /dev/null 2>&1
    for one in anna bo cee dan eve fay; do useradd -m "$one"; echo "$one:open sesame" | chpasswd 2> /dev/null; done
    usermod -s /usr/sbin/nologin bo
    # What logs in as this one does what a test wants of it.
    printf '#!/usr/bin/bash\n. /tmp/act\n' > /usr/local/bin/act; chmod 755 /usr/local/bin/act; : > /tmp/act; chmod 666 /tmp/act
    useradd -m -s /usr/local/bin/act gus; echo "gus:open sesame" | chpasswd 2> /dev/null
    for one in "$here"/../dist/helpers/mgem-prompt*; do install -m 755 "$one" /usr/libexec/; done
    # Others may write in this one's folder, so sshd takes no keys for it.
    chmod 777 /home/dan
    ssh-keygen -q -t ed25519 -N "" -f /etc/ssh/other
    : > /tmp/banner
    # The question for the password with other words in it, and a long text before it.
    mkdir /tmp/odd; cp "$(realpath /usr/lib64/libpam.so.0)" /tmp/odd/libpam.so.0
    sed -i 's/Password: /Pass code:/' /tmp/odd/libpam.so.0
    { printf "anna@127.0.0.1's password: \n\033[31m"; head -c 5000 /dev/zero | tr '\0' 'y'; } > /tmp/text
    chmod 644 /tmp/text; chmod 666 /tmp/banner
    sed -i '1a auth optional pam_echo.so file=/tmp/text' /etc/pam.d/sshd
    serve() { # port, more
        /usr/bin/sshd -p "$1" -o PidFile=none -E "/tmp/sshd.$1" -o LogLevel=DEBUG1 "${@:2}"
    }
    free=(-o PerSourcePenalties=no)
    serve 2201 "${free[@]}"
    serve 2202 "${free[@]}" -h /etc/ssh/other
    serve 2203 "${free[@]}" -o PasswordAuthentication=no
    serve 2204 "${free[@]}" -o PasswordAuthentication=no -o KbdInteractiveAuthentication=yes
    serve 2205 "${free[@]}" -o PubkeyAuthentication=no
    serve 2206
    # The same, less patient, so that how fast a test is does not matter.
    serve 2210 -o PerSourcePenalties="authfail:60 min:15"
    # This one takes two logins that fail, and not a third.
    serve 2211 -o PerSourcePenalties="authfail:60 min:150"
    serve 2207 "${free[@]}" -o Banner=/tmp/banner
    serve 2208 "${free[@]}" -o AuthenticationMethods=publickey,password
    serve 2216 "${free[@]}" -o AuthenticationMethods=publickey,publickey
    serve 2212 "${free[@]}" -o ForceCommand=/usr/bin/false
    serve 2213 "${free[@]}" -o KexAlgorithms=diffie-hellman-group18-sha512
    ssh-keygen -q -t ed25519 -N "" -f /etc/ssh/ca; chown dev /etc/ssh/ca
    serve 2214 "${free[@]}" -o TrustedUserCAKeys=/etc/ssh/ca.pub
    LD_LIBRARY_PATH=/tmp/odd serve 2209 "${free[@]}" -o PasswordAuthentication=no -o KbdInteractiveAuthentication=yes
    python3 -I "$here/made_up_ssh.py" 2301 silent &
    python3 -I "$here/made_up_ssh.py" 2302 freezes 2500 2201 &
    # A first look, the collecting of the fingerprint, and then the other computer.
    python3 -I "$here/made_up_ssh.py" 2303 changes 2 2201 2202 &
    # As far as the first trial, and then the other one, which would be given the password.
    python3 -I "$here/made_up_ssh.py" 2304 changes 1 2201 2202 &
    python3 -I "$here/made_up_ssh.py" 2305 floods &
    # Words of ssh itself in the reason for hanging up, and then the other computer.
    printf '%s\n' bye "No ED25519 host key is known for x and you have requested strict checking." \
        "Host key verification failed." > /tmp/stranger
    printf '%s\n' bye "debug1: Server host key: ssh-ed25519 SHA256:$(printf 'A%.0s' $(seq 43))" \
        "Offending ED25519 key in /home/dev/.ssh/known_hosts:1" "Host key verification failed." > /tmp/changed
    python3 -I "$here/made_up_ssh.py" 2306 lies 1 /tmp/stranger 2202 &
    python3 -I "$here/made_up_ssh.py" 2307 lies 9 /tmp/stranger 2202 &
    python3 -I "$here/made_up_ssh.py" 2308 lies 1 /tmp/changed 2201 &
    python3 -I "$here/made_up_ssh.py" 2309 lies 9 /tmp/login 2202 &
    echo bye > /tmp/bye
    python3 -I "$here/made_up_ssh.py" 2315 lies 1 /tmp/bye 2202 &
    echo "[127.0.0.1]:2202 $(cut -d' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub)" > /etc/ssh/of_all
    chmod 644 /tmp/sshd.*; sleep 1
    mkdir -m 700 /tmp/run; chown dev /tmp/run
    : > /tmp/login; chmod 666 /tmp/login
    runuser -u dev -- env HOME=/home/dev THROWAWAY_CONTAINER=1 XDG_RUNTIME_DIR=/tmp/run bash "$here/put_key.sh" "$@"
    exit
fi

failed=0
. "$here/made_up_keys.sh"
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
S="$HOME/.ssh"; new_ssh_key k Kim
# ssh knows the home folder of the account and no other.
rm -rf /home/dev/.ssh; ln -s "$S" /home/dev/.ssh
askpass="$here/../qml/Mgem/Keys/askssh.py" program="$here/../dist/helpers/mgem-put-key"
[ -x "$program" ] || { echo "FAIL the helpers are not built"; exit 1; }
print="$(ssh-keygen -lf "$S/k.pub" | cut -d' ' -f2)"
host_print() { ssh-keygen -lf "/etc/ssh/$1.pub" | cut -d' ' -f2; }
usual="$(host_print ssh_host_ed25519_key)" other="$(host_print other)"
# Puts the key on the computer at a port, and prints the states.
put() { # port, account, answers
    job="$(jq -nc --arg key "$S/k" --arg line "$(cat "$S/k.pub")" --arg print "$print" --arg port "$1" --arg account "$2" \
        --arg host "${HOST:-127.0.0.1}" '{ Key: $key, Line: $line, Print: $print, Label: "Kim", Name: "atelier",
            Host: $host, Account: $account, Port: $port }')"
    timeout 120 python3 -I "$here/put_key_talk.py" "$program" "$askpass" "$job" "${@:3}" 2> "$HOME/errors"
    grep -v 'given up' "$HOME/errors"
}
# The same for the prompt, which is to be "put" there or to "remove".
carry() { # what, port, account, answers
    job="$(jq -nc --arg what "$1" --arg port "$2" --arg account "$3" --arg host "${HOST:-127.0.0.1}" \
        '{ Prompt: $what, Name: "atelier", Host: $host, Account: $account, Port: $port }')"
    timeout 120 python3 -I "$here/put_key_talk.py" "$program" "$askpass" "$job" "${@:4}" 2> "$HOME/errors"
    grep -v 'given up' "$HOME/errors"
}
# Runs a command as an account on the computer here, by its password.
there() { # account, command
    SSH_ASKPASS="$HOME/pass" SSH_ASKPASS_REQUIRE=force ssh -F none -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
        -o LogLevel=ERROR -o PubkeyAuthentication=no -p 2201 -l "$1" 127.0.0.1 "$2"
}
# What is in the home folder of an account, with what its ~/.bashrc has.
tree() { there "$1" 'find . ! -name ".bash_history" ! -path "./.ssh*" | sort | md5sum; md5sum < .bashrc' < /dev/null | paste -sd' '; }
text() { jq -rs '.[-1].text // ""' "$HOME/told"; }
told() { jq -r "$1" "$HOME/told" | tail -n 1; }
# What the computers here are known by, so that a part begins after that question.
met() { for port in "$@"; do echo "[127.0.0.1]:$port $(cut -d' ' -f1,2 "/etc/ssh/${of:-ssh_host_ed25519_key}.pub")"; done >> "$S/known_hosts"; }
questions() { sed 's/^GETPIN //' "$HOME/asked" | paste -sd'|'; }
# Whether a login with the key gets in, as a check from outside.
logs_in() { # port, account
    SSH_ASKPASS="$HOME/word" SSH_ASKPASS_REQUIRE=force ssh -F none -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
        -o LogLevel=ERROR -o PreferredAuthentications=publickey -o IdentitiesOnly=yes -i "$S/k" -p "$1" -l "$2" 127.0.0.1 id -un 2>&1
}
printf '#!/usr/bin/sh\necho "one word"\n' > "$HOME/word"; chmod +x "$HOME/word"
printf '#!/usr/bin/sh\necho "open sesame"\n' > "$HOME/pass"; chmod +x "$HOME/pass"
# Waits until a password is asked for.
wanted() { for _ in $(seq 150); do [ "$(asked)" = 1 ] && break; sleep 0.1; done; sleep 0.3; }
# The process of mgem-put-key.
putter() { cat /proc/[0-9]*/stat 2> /dev/null | awk '$2 == "(mgem-put-key)" && $3 != "Z" { print $1; exit }'; }
# What is left of it: folders in memory, those of ssh-copy-id, and programs.
left() {
    echo "$(find "$XDG_RUNTIME_DIR" -name 'mgem-keys-*' | wc -l)$(ls -A "$S" | grep -c copy-id)$(
        cat /proc/[0-9]*/stat 2> /dev/null | awk '$3 != "Z" && $2 ~ /^\((askssh.py|pinentry|ssh|ssh-copy-id|mgem-put-key|mgem-prompt)\)$/' | wc -l)"
}

case "$1" in
usual)
    words "open sesame" "one word"
    check "a first time asks about the computer, and then puts the key there" "$(put 2201 anna same)" "unknown done"
    check "and it logs in" "$(logs_in 2201 anna)" anna
    check "the two passwords are asked for once each, with whose they are" "$(questions)" \
        "The password of anna on atelier. It is used for this one login, and is not kept.|The password of the SSH key Kim. The login is tried with it."
    check "nothing is left" "$(left)" 000
    check "where it led is told" "$(told '"\(.account) \(.address) \(.port)"')" "anna 127.0.0.1 2201"
    words "one word"
    check "a second time it is there already" "$(put 2201 anna) $(asked)" "there 1"
    words cancel
    check "also when the password of the key is not given" "$(put 2201 anna)" closed
    words wrong; check "or is wrong three times" "$(put 2201 anna) $(asked)" "unlocked 3"
    check "it says so when it asks again" "$(tail -n 1 "$HOME/asked" | cut -c1-43)" "GETPIN That was not the password. Try again"
    words wrong "one word"; check "or right the second time" "$(put 2201 anna) $(asked)" "there 2"
    met 2203 2205 2208 2210 2211 2212
    words "one word"; check "a computer that takes the key and runs nothing is told of as that" "$(put 2212 anna) $(asked)" "ended 1"
    words wrong "open sesame" "one word"
    check "a wrong password puts nothing there" "$(put 2201 cee) $(asked)" "password 1"
    words wrong "open sesame" "one word"
    check "and one can try again" "$(put 2201 cee again) $(asked)" "password done 3"
    words cancel; check "without a password nothing is done" "$(put 2201 dan)" cancelled
    words terminal; check "nor without a window for it" "$(put 2201 dan)" prompt
    words x; check "a computer without passwords says so before one is asked for" "$(put 2203 dan) $(asked)" "keysonly 0"
    words "open sesame" "one word"
    check "a key that is put there and not taken is told of" "$(put 2201 dan) $(asked)" "refused 1"
    words "open sesame"
    check "and not sent again, however often one tries" "$(put 2201 dan again again) $(asked)" "refused refused refused 1"
    words x; check "a computer that takes no keys is sent none" "$(put 2205 cee) $(asked)" "nokeys 0"
    words "open sesame" "one word"
    check "an account that lets nobody in cannot be given one" "$(put 2201 bo) $(told .text)" \
        "failed This account is currently not available."
    check "nor is one that wants a password too" "$(words "one word"; put 2208 anna)" refused
    words "open sesame" "one word"
    check "a computer that asks in its own words for the password gets it" "$(put 2204 eve same) $(asked)" "unknown done 2"
    # sshd as it is set up anywhere, which holds off who fails.
    ssh -F none -o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no -i "$S/k" -p 2201 eve@127.0.0.1 true 2> /dev/null
    words "open sesame" "one word"
    check "a first time is not too much for a computer with the usual patience" "$(put 2206 cee same)" "unknown there"
    check "also when a password was wrong" "$(words wrong "open sesame" "one word"; put 2211 bo again)" "password failed"
    words "open sesame"
    check "a computer that holds one off is told of as that" "$(put 2210 dan) $(asked)" "heldoff 0"
    words "open sesame" "one word"
    check "nobody there, with what ssh says" "$(put 2399 anna) $(told .text)" \
        "unreached ssh: connect to host 127.0.0.1 port 2399: Connection refused"
    check "no such name" "$(HOST=nowhere.invalid put 22 anna)" unreached ;;
prints)
    words "open sesame" "one word"
    check "a fingerprint that is not known is shown" "$(put 2201 anna) $(told '"\(.shown.kind) \(.shown.print)"')" \
        "unknown ED25519 $usual"
    check "nothing was asked, and it is not trusted without a yes" "$(asked) $(ls "$S" | grep -c known)" "0 0"
    check "an answer that was meant for something else is none" "$(put 2201 anna "0 same" "2 same" "?again") $(put 2201 anna "?forget")" \
        "unknown unknown"
    check "with nothing kept" "$(ls "$S" | grep -c known)" 0
    printf 'x.example ssh-ed25519 %s' "$(cut -d' ' -f2 "$S/k.pub")" > "$S/known_hosts"; before="$(cat "$S/known_hosts")"
    put 2201 anna same > /dev/null
    check "with a yes it is kept, on a line of its own after what was there" "$(cat "$S/known_hosts")" \
        "$before
[127.0.0.1]:2201 $(cut -d' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub)"
    # Another one.
    of=other met 2203; words "open sesame" "one word"; before="$(md5sum < "$S/known_hosts")"
    check "another fingerprint stops it, whatever is answered" "$(put 2203 anna "?same") $(asked)" "changed 0"
    check "both are shown" "$(told '"\(.kept[0].kind) \(.kept[0].print) \(.shown.print) \(.forgets)"')" \
        "ED25519 $other $usual true"
    check "\"again\" is no way on" "$(put 2203 anna "?again")" changed
    check "and nothing has changed" "$(md5sum < "$S/known_hosts")" "$before"
    check "after forgetting it the new one is asked about" "$(put 2203 anna forget) $(told .shown.print) $(asked)" \
        "changed unknown $usual 0"
    check "only that of this computer is forgotten" "$(cut -d' ' -f1 "$S/known_hosts" | paste -sd' ')" "x.example [127.0.0.1]:2201"
    # The same with the names hashed, in a file that is a link.
    of=other met 2205; ssh-keygen -q -H -f "$S/known_hosts" > /dev/null 2>&1; mkdir "$HOME/else"; mv "$S/known_hosts" "$HOME/else/k"
    ln -s "$HOME/else/k" "$S/known_hosts"
    check "names that are hashed are found, and a link stays one" "$(put 2205 anna forget) $([ -L "$S/known_hosts" ] && echo link)" \
        "changed unknown link"
    rm "$S"/known_hosts*; ssh-keygen -q -t ecdsa -N "" -f "$HOME/ecdsa"
    echo "[127.0.0.1]:2202 $(cut -d' ' -f1,2 "$HOME/ecdsa.pub")" > "$S/known_hosts"
    check "a key of another kind than was kept is another one too" "$(put 2202 anna)" changed
    echo "@revoked [127.0.0.1]:2202 $(cut -d' ' -f1,2 /etc/ssh/other.pub)" > "$S/known_hosts"
    check "one that was taken back is not another one, and cannot be forgotten" "$(put 2202 anna "?forget") $(told .text | grep -c 'was revoked')" \
        "untrusted 1"
    of=other; rm "$S/known_hosts"; met 2202; of=""; echo "RevokedHostKeys /etc/ssh/other.pub" > "$S/config"
    check "so is one in a file of those" "$(put 2202 anna) $(told .text | grep -c 'revoked by file')" "untrusted 1"
    # Others on the same line, and what is not the person's to change.
    of=ssh_host_ed25519_key; rm "$S/config"; one="$(cut -d' ' -f1,2 "$HOME/ecdsa.pub")"
    printf '%s\n' "box,[127.0.0.1]:2202,192.0.2.1 $one" "[127.0.0.*]:* $one mine" "other $one" > "$S/known_hosts"; chmod 640 "$S/known_hosts"
    check "only this computer is forgotten on a line for several" "$(put 2202 anna forget) $(cat "$S/known_hosts")" \
        "changed unknown $(printf '%s\n' "box,192.0.2.1 $one" "![127.0.0.1]:2202,[127.0.0.*]:* $one mine" "other $one")"
    check "with the rights as they were, and no copy" "$(stat -c %a "$S/known_hosts") $(ls "$S" | grep -c 'known_hosts.')" "640 0"
    of=ssh_host_ed25519_key met 2202; chmod 400 "$S/known_hosts"
    check "a file without the right to write is left as it is" "$(put 2202 anna "?forget") $(told .forgets)" "changed null"
    rm "$S/known_hosts"; echo keep > "$S/my"; printf 'UserKnownHostsFile "%s/my hosts"\n' "$S" > "$S/config"
    check "a file with a blank in its name is not mistaken for another" \
        "$(put 2202 anna "?same") $(cat "$S/my") $(ls "$S" | grep -c hosts)" "unsure keep 0"
    of=ssh_host_ed25519_key met 2202; mv "$S/known_hosts" "$S/my hosts"
    check "what it has for the computer is found all the same" "$(put 2202 anna forget) $(told .text | cut -c1-38)" \
        "changed unsure The settings of SSH do not say plainly"
    rm "$S/my hosts"
    echo "UserKnownHostsFile none" > "$S/config"
    check "without a file for them that is told" "$(put 2202 anna) $(told .text)" \
        "unsure The settings of SSH do not say plainly which file the fingerprints of computers are kept in."
    rm "$S/config" "$S/my"
    # What the computer says of itself in the words of ssh, before it shows a fingerprint.
    met 2306 2307 2308 2309; before="$(md5sum < "$S/known_hosts")"; words "open sesame" "one word"
    check "one that says it is a stranger is still another one than was kept" \
        "$(put 2306 anna "?same") $(told '"\(.kept[0].print) \(.shown.print)"') $(asked)" "changed $usual $other 0"
    check "without a fingerprint to show it is no stranger either" "$(put 2307 anna "?same") $(asked)" "untrusted 0"
    check "one that says it is another and is not is not told of as that" "$(put 2308 anna "?forget")" cutoff
    printf '%s\n' bye "debug1: Server accepts key: x ED25519 $print explicit" \
        'Authenticated to x ([127.0.0.1]:22) using "publickey".' > /tmp/login
    check "one that says the key logged in has let nobody in" "$(put 2309 anna | grep -c 'ended\|there\|done') $(asked)" "0 0"
    check "and none of them changed what is kept" "$(md5sum < "$S/known_hosts")" "$before"
    # Wherever the settings have what is known of it.
    line() { cut -d' ' -f1,2 "/etc/ssh/$1.pub"; }
    printf 'Host *\n HostKeyAlias Shed\n' > "$S/config"; echo "shed $(line ssh_host_ed25519_key)" > "$S/known_hosts"
    check "another name for its fingerprint counts" "$(put 2202 anna) $(told .kept[0].print)" "changed $usual"
    printf 'UserKnownHostsFile ~/.ssh/first ~/.ssh/%%k\n' > "$S/config"; rm "$S/known_hosts"
    of=ssh_host_ed25519_key met 2202; mv "$S/known_hosts" "$S/127.0.0.1"
    check "so does the second file, and it is forgotten there" "$(put 2202 anna forget) $(wc -c < "$S/127.0.0.1")" \
        "changed unknown 0"
    echo "[127.0.0.1]:2202 $(line ssh_host_ed25519_key)" > "$S/first"; cp "$S/first" "$S/127.0.0.1"
    check "both are, where both have it" "$(put 2202 anna forget) $(cat "$S/first" "$S/127.0.0.1" | wc -c)" \
        "changed unknown 0"
    rm "$S/first" "$S/127.0.0.1"; echo "GlobalKnownHostsFile /etc/ssh/of_all" > "$S/config"
    check "that of the whole computer counts, and is not the person's to forget" \
        "$(put 2202 anna "?forget") $(told '"\(.kept[0].print) \(.forgets)"')" "changed $usual null"
    echo "KnownHostsCommand /usr/bin/echo [127.0.0.1]:2202 $(line ssh_host_ed25519_key)" > "$S/config"
    check "where a program knows them, none is taken beside it" "$(put 2202 anna "?same") $(told .text | grep -c KnownHostsCommand)" \
        "unsure 1"
    rm "$S/config"; echo "@cert-authority [127.0.0.1]:* $(line ssh_host_ed25519_key)" > "$S/known_hosts"
    check "nor where somebody signs them" "$(put 2202 anna "?same") $(told .text | grep -c certificate)" "unsure 1"
    printf '[127.0.0.1]:2202\t%s\n' "$(line ssh_host_ed25519_key | tr ' ' '\t')" > "$S/known_hosts"
    check "a line with tabs is forgotten too" "$(put 2202 anna forget) $(wc -c < "$S/known_hosts")" "changed unknown 0"
    # The settings give it a name of its own only after they were read here, and ssh has another fingerprint by that.
    printf 'Match exec "test -e %s/flag"\n HostKeyAlias vault\n' "$HOME" > "$S/config"
    echo "vault $(line ssh_host_ed25519_key)" > "$S/known_hosts"; before="$(md5sum < "$S/known_hosts")"
    check "a name that is another than the one that was looked up is none to be trusted" \
        "$(put 2315 anna "run:touch $HOME/flag" again "?same") $(md5sum < "$S/known_hosts")" "cutoff cutoff $before"
    rm "$S/config" "$S/known_hosts"; ln -s "$HOME/gone/hosts" "$S/known_hosts"
    check "where the file leads to no folder that is told before the question" \
        "$(put 2202 anna "?same") $(told .text | grep -c 'a link to a folder')" "unsure 1"
    # Between two steps.
    rm -f "$S/known_hosts"; words "open sesame" "one word"
    check "a computer that is another one after the yes gets nothing" "$(put 2303 anna same) $(told .kept[0].print) $(asked)" \
        "unknown changed $usual 0"
    met 2201; words wrong "open sesame"
    check "nor one that is not known any more when it is tried again" \
        "$(put 2201 cee "run:rm $S/known_hosts" again) $(asked)" "password unknown 1"
    met 2304; words "open sesame" "one word"
    check "nor does one that is another one after the trial" "$(put 2304 cee) $(asked)" "changed 0" ;;
secret)
    # Notes what each program was started with while the passwords are asked for and after.
    cat > "$HOME/watch.py" <<'PY'
import glob, sys, time
found = set()
while True:
    for path in glob.glob("/proc/[0-9]*"):
        for name in ("cmdline", "environ"):
            try:
                with open(f"{path}/{name}", "rb") as file:
                    data = file.read()
            except OSError:
                continue
            for word in (b"zebra crossing", b"yellow canary"):
                if word in data:
                    with open(sys.argv[1], "a") as file:
                        file.write(f"{name} {data[:80]}\n")
PY
    met 2201 2202 2203 2204
    new_ssh_key z Zoe "yellow canary"; mv "$S/z" "$S/k"; mv "$S/z.pub" "$S/k.pub"
    print="$(ssh-keygen -lf "$S/k.pub" | cut -d' ' -f2)"
    : > "$HOME/found"; python3 "$HOME/watch.py" "$HOME/found" & serving=$!
    words "zebra crossing" "open sesame" "yellow canary" "zebra crossing" "open sesame"
    # Files that anything writes in this time are kept, also those that are gone afterwards.
    ( for _ in $(seq 500); do cat "$XDG_RUNTIME_DIR"/mgem-keys-*/* "$S"/ssh-copy-id*/* 2> /dev/null; sleep 0.02; done ) > "$HOME/files" &
    check "a key is put there after a wrong password" "$(put 2201 anna again)" "password done"
    check "and the prompt is shown after one" "$(carry put 2201 anna again)" "password asked"
    check "no password is in what a program is started with" "$(cat "$HOME/found")" ""
    wait $! 2> /dev/null; kill "$serving"; serving=""
    check "nor in a file, or in what is told" "$(cat "$HOME/files" "$HOME/told" "$HOME/errors" /tmp/sshd.2201 | \
        grep -c 'zebra\|canary\|sesame')" 0
    check "though files were looked at" "$(grep -c 'asking' "$HOME/files" | grep -c '^0')" 0
    # Others called ssh that come first for a shell.
    mkdir "$HOME/bin"; printf '#!/usr/bin/sh\necho x >> "%s/taken"; "$SSH_ASKPASS" "anna@127.0.0.1'"'"'s password: " >> "%s/taken"\n' "$HOME" "$HOME" > "$HOME/bin/ssh"
    chmod +x "$HOME/bin/ssh"; words "open sesame" "yellow canary"
    check "another program called ssh is not started" "$(PATH="$HOME/bin:$PATH" put 2201 eve) $(cat "$HOME/taken" 2> /dev/null)" "done "
    words "open sesame" "yellow canary"
    check "nor a function" "$(ssh() { "$HOME/bin/ssh"; }; export -f ssh; put 2201 cee | sed 's/there/done/'; cat "$HOME/taken" 2> /dev/null)" done
    ulimit -S -c "$(ulimit -H -c)"; words wait; put 2201 dan close:20 > "$HOME/ended" & wanted
    check "none of what has a password leaves it in a crash" "$(ulimit -c | grep -c '^0$') $(for one in /proc/[0-9]*; do
        grep -q '^(ssh)$\|^(askssh.py)$\|^(pinentry)$' <<< "($(cat "$one/comm" 2> /dev/null))" && awk '/core file/ { print $5, $6 }' "$one/limits"; done | sort | uniq -c | xargs)" "0 3 0 0"
    kill "$(putter)"; wait $!
    # The askpass program by itself, which takes the shell that asks for ssh.
    cp /usr/bin/bash "$HOME/asks"
    cat > "$HOME/asked.py" <<'PY'
import os, runpy, sys
path, question = sys.argv[1:3]
sys.path.insert(0, os.path.dirname(path))
import askssh
askssh.SSH = os.path.expanduser("~/asks")
sys.argv = [path, question]
askssh.main()
PY
    ask() { # question
        : > "$HOME/how"; : > "$HOME/asked"
        MGEM_ASKED="$HOME/how" MGEM_LOGIN=anna@box MGEM_ACCOUNT=anna MGEM_COMPUTER=box MGEM_KEY="${KEY-}" MGEM_KEY_NAME=Kim \
            MGEM_PUTTER=$$ "${between:-env}" "${between_words[@]}" "$HOME/asks" -c 'python3 -I "$0" "$1" "$2"; exit' "$HOME/asked.py" "$askpass" "$1" "${2-StrictHostKeyChecking=yes}" 2> /dev/null
        echo " $(paste -sd, "$HOME/how") $(asked)"
    }
    words "zebra crossing"; between="" between_words=()
    check "the question for the password is answered" "$(ask "anna@box's password: ")" "zebra crossing
 asking,given 1"
    check "also in the words of the computer" "$(ask "(anna@box) Password: ")" "zebra crossing
 asking,given 1"
    check "not from another ssh" "$(ask "anna@box's password: " x)" "  0"
    between=bash between_words=(-c '"$@"; exit' x)
    check "a script may stand between it and mgem-put-key" "$(ask "anna@box's password: ")" "zebra crossing
 asking,given 1"
    between="$HOME/asks"
    check "but no other ssh, even for one with the right words" "$(ask "anna@box's password: ")" "  0"
    between="" between_words=()
    : > "$HOME/how"
    check "nor from another program with the words of ssh" "$(MGEM_ASKED="$HOME/how" MGEM_LOGIN=anna@box MGEM_ACCOUNT=anna MGEM_COMPUTER=box \
        MGEM_PUTTER=$$ bash -c '"$0" "$1"; exit' "$askpass" "anna@box's password: " StrictHostKeyChecking=yes 2> /dev/null) $(cat "$HOME/how")" " "
    for question in "bo@box's password: " "anna@other's password: " "Enter anna@box's new password: " "(anna@other) Password: " \
        "Are you sure you want to continue connecting (yes/no/[fingerprint])? " "Enter passphrase for key '/x': " "" "Password: "; do
        check "\"$question\" gets no answer" "$(ask "$question")" "  0"
    done
    for question in "Verification code: " "Password for the bank: " "New password: " "Type yes: " "password password: "; do
        check "\"$question\" of the computer is told and gets none" "$(ask "(anna@box) $question")" " odd ${question% } 0"
    done
    check "what it asks is cut, on one line and without what is not seen" \
        "$(ask "(anna@box) $(printf 'a\nb\033[31m\u202e'; head -c 5000 /dev/zero | tr '\0' z)" | cut -c1-20) $(wc -c < "$HOME/how")" \
        " odd a b[31mzzzzzzzz 208"
    export MGEM_ANY_KEY=1
    check "for the prompt the password of any key is answered" "$(ask "Enter passphrase for key '/x': ") $(grep -c 'SSH key /x. The login to box' "$HOME/asked")" \
        "zebra crossing
 0 \"Enter passphrase for key '/x': \",asking,given 1 1"
    check "asked for once more, it was wrong, and that of another key was not" "$(ask "Enter passphrase for key '/x': " > /dev/null
        for file in /y /x; do MGEM_ASKED="$HOME/how" MGEM_COMPUTER=box MGEM_PUTTER=$$ "$HOME/asks" -c 'python3 -I "$0" "$1" "$2"; exit' \
            "$HOME/asked.py" "$askpass" "Enter passphrase for key '$file': " StrictHostKeyChecking=yes 2> /dev/null; done
        sed 's/GETPIN That was not the password. Try again..*SSH key/again/; s/GETPIN The password of the SSH key/first/; s/\. The login.*//' "$HOME/asked" | paste -sd,)" \
        "zebra crossing
zebra crossing
first /x,first /y,again /x"
    deep="/$(printf 'd%.0s' $(seq 150))"; printf 'debug1: identity file %s/first type -1\ndebug1: identity file /other type 0\n' "$deep" > "$HOME/log"
    export MGEM_LOG="$HOME/log"; long="Enter passphrase for key '$(head -c 100 <<< "$deep/first")': "
    shows() { ask "$long" > /dev/null; grep -c '/dddd*….*/first\. The login' "$HOME/asked"; }
    check "a long path keeps the name of its file" "$(shows)" 1
    printf 'debug1: Local version string x\ndebug1: identity file %s/false type -1\n' "$deep" >> "$HOME/log"
    check "which the other computer cannot change" "$(shows)" 1
    printf 'debug1: identity file %s/first type -1\ndebug1: identity file %s/other type -1\n' "$deep" "$deep" > "$HOME/log"
    check "nor is one of two taken for it" "$(shows)" 0
    # The same question once more in the same run.
    more() { MGEM_ASKED="$HOME/how" MGEM_COMPUTER=box MGEM_PUTTER=$$ "$HOME/asks" -c 'python3 -I "$0" "$1" "$2"; exit' \
        "$HOME/asked.py" "$askpass" "$1" StrictHostKeyChecking=yes > /dev/null 2>&1; }
    counts() { echo "$(asked) $(grep -c 'Try again' "$HOME/asked")"; }
    check "and the second of them is not called wrong" "$(ask "$long" > /dev/null; more "$long"; counts)" "2 0"
    deep="/$(printf 'å%.0s' $(seq 75))" marked="/$(printf '\\303\\245%.0s' $(seq 75))"
    long="Enter passphrase for key '$(head -c 100 <<< "$deep")': "
    printf 'debug1: identity file %s type -1\n' "$marked/f\\\\\\303\\266rst" > "$HOME/log"
    check "other letters are as they were, which ssh writes by numbers" "$(ask "$long" > /dev/null; grep -c 'å….*å/f\\örst\. The login' "$HOME/asked")" 1
    printf 'debug1: identity file %s type -1\n' "$marked/second" >> "$HOME/log"
    check "also where two keys have them" "$(ask "$long" > /dev/null; more "$long"; counts)" "2 0"
    # A computer that takes a key and wants more, after which ssh begins again with all keys.
    : > "$HOME/log"; short="Enter passphrase for key '/x': "
    again() { ask "$short" > /dev/null; for _ in $(seq "$1"); do
        echo 'Authenticated using "publickey" with partial success.' >> "$HOME/log"; more "$short"; done; }
    check "a key that was taken is not called wrong when it is asked for again" "$(again 1; counts)" "2 0"
    check "but it is when it did not open after that" "$(more "$short"; counts)" "3 1"
    check "and nobody can have it asked for without end" "$(again 5; counts)" "3 0"
    unset MGEM_LOG
    for question in "(anna@box) Enter passphrase for key '/x': " "Enter passphrase for key '/x': y" "Enter PIN for ED25519-SK key /x: "; do
        check "\"$question\" is no such question" "$(ask "$question" | grep -c zebra) $(asked)" "0 0"
    done
    check "nor is one from another ssh" "$(ask "Enter passphrase for key '/x': " x)" "  0"
    unset MGEM_ANY_KEY
    KEY="$S/k"; check "that for the password of the key is" "$(ask "Enter passphrase for key '$S/k': ")" "zebra crossing
 asking,given 1"
    check "and not for another one" "$(ask "Enter passphrase for key '$S/k2': ")" "  0"
    KEY="/$(printf 'å%.0s' $(seq 80))"
    check "a long name is cut as ssh does" "$(ask "Enter passphrase for key '$(head -c 100 <<< "$KEY")': " | head -n 1)" "zebra crossing"
    words "zebra crossing" "yellow canary"
    check "a second question in one run gets none" "$(ask "anna@box's password: " > /dev/null; echo "asking" > "$HOME/how"
        MGEM_ASKED="$HOME/how" MGEM_LOGIN=anna@box MGEM_ACCOUNT=anna MGEM_COMPUTER=box MGEM_PUTTER=$$ \
            "$HOME/asks" -c 'python3 -I "$0" "$1" "$2"; exit' "$HOME/asked.py" "$askpass" "anna@box's password: " StrictHostKeyChecking=yes 2> /dev/null
        tail -n 1 "$HOME/how") $(asked)" "more 1" ;;
hostile)
    met 2201 2207 2209 2302; words "open sesame" "one word"
    { printf 'debug1: Server accepts key: x ED25519 %s explicit\n\033[31mAuthenticated to x using "publickey".\n' "$print"
        head -c 200000 /dev/zero | tr '\0' 'x'; } > /tmp/banner
    check "a long text with false words of ssh in it changes nothing" "$(put 2207 dan) $(told '.text // ""' | wc -c)" "refused 1"
    check "nor do they make a login" "$(words cancel; put 2207 cee)" cancelled
    words "open sesame"
    check "a question for something else is told and not answered" "$(put 2209 cee) $(told .text) $(asked)" "odd Pass code: 0"
    check "that computer was asked for one login and no more" \
        "$(grep -c 'userauth-request .* method keyboard-interactive' /tmp/sshd.2209)" 1
    check "that computer got no answer, not even an empty one" "$(grep -c 'Failed keyboard-interactive' /tmp/sshd.2209)" 0
    check "and nothing is left" "$(left)" 000
    begun=$SECONDS
    check "a computer that says nothing is given up" "$(put 2301 anna) $(told .text)" \
        "unreached Connection to 127.0.0.1 port 2301 timed out"
    check "within the time" "$((SECONDS - begun < 25))" 1
    check "so is one that sends without end, which does answer" "$(put 2305 anna)" cutoff
    begun=$SECONDS
    check "and one that falls silent in the middle" "$(put 2302 anna)" unreached
    check "in less than a minute" "$((SECONDS - begun < 60)) $(left)" "1 000"
    check "closing the input ends a wait" "$(put 2301 anna close:2) $(left)" "ended 000"
    words wait
    check "also while a password is asked for" "$(put 2201 cee close:3) $(asked) $(left)" "ended 1 000"
    words "open sesame" wait
    check "and when the key is there already" "$(put 2201 cee close:5) $(asked) $(left)" "ended 2 000"
    # Ended by a signal.
    words wait
    ( put 2201 dan close:20 ) > /dev/null & wanted
    kill "$(putter)"; sleep 1.5
    check "a signal does the same" "$(left)" 000
    words wait
    ( put 2201 dan close:20 ) > /dev/null & wanted
    echo '{"do": "list"}' | python3 -I "$here/../qml/Mgem/Keys/ssh.py" > /dev/null
    check "looking at keys meanwhile does not take its folder away" "$(left | cut -c1)" 1
    kill "$(putter)"; sleep 1.5
    ( put 2301 dan close:20 ) > /dev/null & sleep 2
    check "an ssh is at work that asks for nothing" "$(left)" 102
    kill -9 "$(putter)"; sleep 1
    check "it ends when the program is killed" "$(left)" 100
    echo '{"do": "list"}' | python3 -I "$here/../qml/Mgem/Keys/ssh.py" > /dev/null
    # Killed, it can do nothing itself.
    words wait
    ( put 2201 dan close:20 ) > /dev/null & wanted
    kill -9 "$(putter)"; sleep 2.5
    check "killed it leaves a folder in memory and nothing that runs" "$(left)" 100
    echo '{"do": "list"}' | python3 -I "$here/../qml/Mgem/Keys/ssh.py" > /dev/null
    check "which goes when keys are looked at the next time" "$(left)" 000
    met 2213; echo "KexAlgorithms curve25519-sha256" > "$S/config"
    check "one that ssh cannot come to terms with is told of with the reason" \
        "$(put 2213 anna) $(told .text | grep -c 'no matching key exchange method found')" "cutoff 1" ;;
ways)
    met 2201 2202 2208; of=other; sed -i '/2202/d' "$S/known_hosts"; met 2202; of=""
    words "open sesame" "one word"
    printf 'Host atelier\n HostName 127.0.0.1\n User anna\n Port 2201\n BatchMode yes\n SessionType none\n StrictHostKeyChecking no\n AddKeysToAgent yes\n PubkeyAuthentication no\n ForwardAgent yes\n PermitLocalCommand yes\n LocalCommand touch %s/ran\n RemoteCommand touch ran\n ControlMaster auto\n ControlPath %s/control\n' "$HOME" "$HOME" > "$S/config"
    eval "$(ssh-agent)" > /dev/null
    check "a name in the settings leads where they say" "$(HOST=atelier put "" "") $(told '"\(.account) \(.address) \(.port)"')" \
        "done anna 127.0.0.1 2201"
    sed -i 's/User anna/User fay/' "$S/config"; words "open sesame" "one word"
    check "nor does what the session has for ssh-copy-id" "$(DRY_RUN=1 SSH_PORT=2399 SFTP=x SET_X='exit 1' HOST=atelier put "" "") $(
        logs_in 2201 fay)" "done fay"
    check "and what they say beside does no harm" "$(ls "$HOME/ran" "$HOME/control" 2> /dev/null) $(ssh-add -l)" " The agent has no identities."
    # Another key that the settings name and that gets in.
    ssh-keygen -q -t ed25519 -N "" -C Open -f "$S/open"
    printf 'Host *\n IdentityFile ~/.ssh/open\n' > "$S/config"
    # cee has the other key already.
    key="$S/k" was="$print"; mv "$S/k" "$S/kept"; mv "$S/k.pub" "$S/kept.pub"; cp "$S/open" "$S/k"; cp "$S/open.pub" "$S/k.pub"
    print="$(ssh-keygen -lf "$S/k.pub" | cut -d' ' -f2)"; words "open sesame"
    check "a key without a password asks for none" "$(put 2201 cee) $(asked)" "done 1"
    mv "$S/kept" "$S/k"; mv "$S/kept.pub" "$S/k.pub"; print="$was"; words cancel
    check "a login with another key is no login with this one" "$(put 2201 cee) $(asked)" "cancelled 1"
    words "open sesame" wrong
    check "nor is it when this one is there and not opened" "$(put 2201 cee) $(asked)" "unlocked 4"
    # A certificate beside the key, that lets in by itself.
    met 2214; ssh-keygen -q -s /etc/ssh/ca -I me -n eve "$S/k.pub"; rm "$S/config"
    check "the certificate does log in" "$(SSH_ASKPASS="$HOME/word" SSH_ASKPASS_REQUIRE=force ssh -o BatchMode=no -i "$S/k" -p 2214 eve@127.0.0.1 id -un 2>&1)" eve
    words "open sesame" "one word"
    check "that is no login with the key, which is sent" "$(put 2214 eve) $(asked)" "done 2"
    rm "$S/k-cert.pub"
    # A computer on the way that has the same account and address, and would get the password.
    printf 'Host through\n HostName 127.0.0.1\n Port 2202\n User dan\n ProxyCommand ssh -F none -o NumberOfPasswordPrompts=1 -p 2201 -l dan -W %%h:%%p 127.0.0.1\n' > "$S/config"
    words "open sesame" "one word"
    check "a computer on the way gets no password" "$(HOST=through put "" "") $(asked)" "unreached 0"
    check "and did ask for one" "$(grep -c 'for user dan service ssh-connection method password' /tmp/sshd.2201 | grep -c '^0')" 0
    # The same with the words by which the right ssh is known. It takes the key the first time, has words of ssh written
    # into the log that make a password the next thing to ask for, and then wants that password.
    printf '%s\n' bye "debug1: Authentications that can continue: publickey,password" > "$HOME/lie"
    ssh-keygen -q -t ed25519 -N "" -f "$S/way"; words "open sesame"
    there anna "mkdir -m 700 -p .ssh; cat > .ssh/authorized_keys; chmod 600 .ssh/authorized_keys" < "$S/way.pub"
    for what in key prompt; do
        python3 -I "$here/made_up_ssh.py" "233${#what}" changes 1 2201 2205 & serving="$!"
        python3 -I "$here/made_up_ssh.py" "234${#what}" lies 1 "$HOME/lie" 2202 & serving="$serving $!"; sleep 0.5
        met "233${#what}"; of=other met "234${#what}"
        printf 'Host sly\n HostName 127.0.0.1\n Port %s\n User anna\n ProxyCommand /usr/bin/ssh -F none -o UserKnownHostsFile=%s/known_hosts -o StrictHostKeyChecking=yes -i %s/way -p %s -l anna -W %%h:%%p 127.0.0.1\n' \
            "234${#what}" "$S" "$S" "233${#what}" > "$S/config"
        was="$(grep -c 'Accepted password' /tmp/sshd.2205)"; words "open sesame"
        state="$(if [ "$what" = key ]; then HOST=sly put "" ""; else HOST=sly carry put "" ""; fi)"
        check "nor with the words of the right ssh, for a $what" "$state $(asked) $(($(grep -c 'Accepted password' /tmp/sshd.2205) - was))" "unreached 0 0"
        kill $serving; serving=""
    done
    # An ordinary one, with the same words and a key that has no password.
    printf 'Host far\n HostName 127.0.0.1\n Port 2202\n User fay\n ProxyCommand ssh -o StrictHostKeyChecking=yes -i %s/way -p 2201 -l anna -W %%h:%%p 127.0.0.1\n' "$S" > "$S/config"
    words "open sesame" "one word"; check "one behind a computer that is asked with such words is reached" "$(HOST=far carry put "" "") $(asked)" "asked 1"
    there anna "rm -r .ssh"; rm "$S/way" "$S/way.pub"
    # One on the way that lets in by a key that only ssh-agent has, and that is not asked about.
    ssh-add -q "$S/open"; mv "$S/open" "$HOME/open"
    printf 'Host jump\n HostName 127.0.0.1\n Port 2201\n User cee\nHost behind\n HostName 127.0.0.1\n Port 2202\n User eve\n ProxyJump jump\n' > "$S/config"
    words "one word"
    check "one behind a computer that ssh-agent has the key for is reached" "$(HOST=behind put "" "") $(asked) $(ssh-add -l | wc -l)" "there 1 1"
    mkdir -p "$HOME/.local/bin"; printf '#!/usr/bin/bash\nexec 3<> /dev/tcp/127.0.0.1/2202; cat <&3 & cat >&3\n' > "$HOME/.local/bin/way"
    chmod +x "$HOME/.local/bin/way"; printf 'Host behind\n User eve\n HostKeyAlias [127.0.0.1]:2202\n ProxyCommand way\n' > "$S/config"
    words "one word"
    check "a program in a folder of the person's own leads there" "$(PATH="$HOME/.local/bin:$PATH" HOST=behind put "" "")" there
    mkdir "$HOME/state"; cp "$S/known_hosts" "$HOME/state/hosts"; words "one word"
    printf 'UserKnownHostsFile ${XDG_STATE_HOME}/hosts\n' > "$S/config"
    check "the settings can name files by the folders of the session" "$(XDG_STATE_HOME="$HOME/state" put 2202 eve)" there
    printf 'Nonsense yes\n' > "$S/config"
    check "settings that ssh does not take are told of" "$(put 2201 anna) $(grep -c 'Bad configuration option' "$HOME/told")" "settings 1"
    printf 'UserKnownHostsFile /dev/null\n' > "$S/config"
    check "where the settings keep no fingerprints that is told" "$(put 2201 anna "?same") $(told .text)" \
        "unsure The settings of SSH do not say plainly which file the fingerprints of computers are kept in."
    rm "$S/config"
    check "an account that looks like an option or a command is none" "$(for account in "-oProxyCommand=touch $HOME/ran" "a;b" 'a b' '$(x)'; do
        put 2201 "$account"; done | sort -u | paste -sd' ') $(ls "$HOME/ran" 2> /dev/null)" "failed settings "
    check "nor is such an address" "$(for host in "-oProxyCommand=touch $HOME/ran" "a;b" 'a b' '$(x)'; do
        HOST="$host" put 2201 anna; done | sort -u) $(ls "$HOME/ran" 2> /dev/null)" "settings " ;;
prompt)
    met 2201 2203 2205 2207 2208 2209 2210 2212; words "open sesame"
    printf 'keep="%s"\n' "what was there" > "$HOME/rc"; there anna "cat >> ~/.bashrc" < "$HOME/rc"
    before="$(tree anna)"
    check "it is shown before it is done" "$(carry put 2201 anna) $(asked)" "asked 1"
    check "the password is asked for, with whose it is" "$(questions)" \
        "The password of anna on atelier. It is used for this one login, and is not kept."
    check "with the files" "$(text | grep -c '^  ~/.local/bin/mgem-prompt$\|^  ~/.local/share/mgem/mgem-prompt.sh$\|^  ~/.config/mgem/prompt.json$')" 3
    check "and the line" "$(text | grep -A 1 'at the end of ~/.bashrc' | grep -c '^  .*/mgem-prompt.sh')" 1
    check "and without a yes nothing is done" "$(tree anna)" "$before"
    check "an answer that it has not asked for is no yes" "$(carry put 2201 anna "0 yes" "2 yes" "?again") $(carry put 2201 anna "?same") $(tree anna)" \
        "asked asked $before"
    check "with a yes it is" "$(carry put 2201 anna yes)" "asked done"
    check "and a login has it" "$(there anna 'bash -lic "declare -F _mgem_prompt_command" 2> /dev/null')" _mgem_prompt_command
    installed="$(tree anna)"
    check "nothing is left here or there" "$(left) $(there anna 'ls -Ad .mgem-prompt* 2> /dev/null')" "000 "
    check "again there is nothing to do" "$(carry put 2201 anna) $(told .text)" \
        "there This version of the prompt is installed already. Nothing is changed."
    mkdir -p "$HOME/.config/mgem"; echo '{"promptLines": 1}' > "$HOME/.config/mgem/settings.json"
    check "what would be replaced is told" "$(carry put 2201 anna) $(told .text | grep -c '(replaced)')" "asked 1"
    check "it is taken away" "$(carry remove 2201 anna) $(text | grep -c '(removed)')" "done 4"
    check "and all is as it was" "$(tree anna)" "$before"
    check "taken away again it says that there is none" "$(carry remove 2201 anna) $(told .text)" \
        "done MGEM's prompt is not installed for this account."
    echo 'PS1="mine> "' | there cee "cat >> ~/.bashrc"
    check "a prompt of the account's own is told of" "$(carry put 2201 cee) $(told .text | grep -c 'a prompt of its own, which stays')" "asked 1"
    # Logins.
    check "a computer that is not known is asked about first" "$(rm "$S/known_hosts"; carry put 2201 anna same) $(tree anna)" "unknown asked $before"
    met 2203 2205 2207 2208 2209 2210 2212; of=other met 2206; words wrong "open sesame"
    check "a wrong password does nothing" "$(carry put 2201 anna) $(asked)" "password 1"
    words wrong "open sesame"; check "and one can try again" "$(carry put 2201 anna again) $(asked)" "password asked 2"
    words cancel; check "without one nothing is done" "$(carry put 2201 anna)" cancelled
    words terminal; check "nor without a window for it" "$(carry put 2201 anna)" prompt
    words x; check "none is asked for where none is taken" "$(carry put 2203 anna) $(asked)" "keysonly 0"
    check "another fingerprint stops it" "$(carry put 2206 anna "?same") $(asked)" "changed 0"
    check "a question for something else is not answered" "$(carry put 2209 anna) $(told .text) $(asked)" "odd Pass code: 0"
    words "open sesame"
    check "an account that lets nobody in is told of" "$(carry put 2201 bo) $(told .text)" \
        "halted atelier lets no command of this kind be run. Nothing is changed"
    check "nobody there" "$(carry put 2399 anna)" unreached
    check "nobody who answers" "$(carry put 2301 anna)" unreached
    # By a key of the person's own, which has a password.
    there anna "mkdir -m 700 -p .ssh; cat > .ssh/authorized_keys; chmod 600 .ssh/authorized_keys" < "$S/k.pub"; mv "$S/k" "$S/id_ed25519"; mv "$S/k.pub" "$S/id_ed25519.pub"
    words "one word"
    check "a key is used before the password of the account" "$(carry put 2203 anna) $(questions)" \
        "asked The password of the SSH key /home/dev/.ssh/id_ed25519. The login to atelier is tried with it."
    words wrong "one word"; check "its password can be wrong" "$(carry put 2201 anna) $(asked)" "asked 2"
    words wrong wrong wrong "open sesame"
    check "after three times the password of the account is asked for" "$(carry put 2201 anna) $(questions | grep -o 'Try again\|The password of [^.]*on atelier')" "asked Try again
Try again
The password of anna on atelier"
    words wrong; check "where there is one" "$(carry put 2203 anna) $(asked)" "keysonly 3"
    words "one word"
    check "where more than the key is wanted that is said, and not that its password was wrong" "$(carry put 2208 anna) $(asked)" "refused 1"
    # What ssh asks about before it offers it, as it has no public part beside it.
    for one in first second; do
        ssh-keygen -q -t rsa -b 2048 -m PEM -N "$one secret" -f "$S/$one"; mv "$S/$one.pub" "$HOME/$one.pub"
    done
    printf 'Host *\n IdentitiesOnly yes\n IdentityFile %s/first\n IdentityFile %s/second\n' "$S" "$S" > "$S/config"
    words "first secret" "second secret" "open sesame"
    check "keys that are opened and not taken lead on to the password of the account" "$(carry put 2201 anna) $(asked) $(questions | grep -c 'Try again')" "asked 3 0"
    there anna "cat > .ssh/authorized_keys" < "$HOME/second.pub"; words "first secret" "second secret"
    check "the second of them can be the right one" "$(carry put 2201 anna) $(asked) $(questions | grep -c 'Try again')" "asked 2 0"
    met 2216; printf 'Host *\n IdentitiesOnly yes\n IdentityFile %s/second\n' "$S" > "$S/config"; words "second secret"
    check "a computer that wants two keys does not make the one wrong" "$(carry put 2216 anna) $(asked) $(questions | grep -c 'Try again')" "refused 2 0"
    deep="$S/$(printf 'å%.0s' $(seq 60))"; mkdir "$deep"; mv "$S/second" "$deep/last"
    printf 'Host *\n IdentitiesOnly yes\n IdentityFile %s/last\n' "$deep" > "$S/config"; words cancel
    check "one with a long path is asked about with the name of its file" "$(carry put 2201 anna) $(questions | grep -c 'åå/last. The login')" "cancelled 1"
    rm -r "$S/config" "$S/first" "$deep"; there anna "cat > .ssh/authorized_keys" < "$S/id_ed25519.pub"
    # Settings that would leave out the look at the fingerprint.
    mv "$S/known_hosts" "$HOME/kept"; offered() { grep -c 'userauth-request.*method publickey' /tmp/sshd.2201; }
    printf 'NoHostAuthenticationForLocalhost yes\n' > "$S/config"; words "one word"; was="$(offered)"
    check "settings that trust this computer do not leave out its fingerprint" "$(carry put 2201 anna) $(asked) $(($(offered) - was))" "unknown 0 0"
    printf 'ControlMaster auto\nControlPath %s/open-%%p-%%r\nControlPersist 60\n' "$S" > "$S/config"
    SSH_ASKPASS="$HOME/pass" SSH_ASKPASS_REQUIRE=force ssh -F "$S/config" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
        -o PubkeyAuthentication=no -o LogLevel=ERROR -p 2201 anna@127.0.0.1 true; was="$(offered)"
    check "nor does a connection that is open" "$(ls "$S/open-2201-anna" | wc -l) $(carry put 2201 anna) $(asked) $(($(offered) - was))" "1 unknown 0 0"
    ssh -F "$S/config" -O exit -p 2201 anna@127.0.0.1 2> /dev/null; rm "$S/config"; mv "$HOME/kept" "$S/known_hosts"
    there anna "rm -r .ssh"; words "open sesame"
    # Stopped.
    words wait; check "closing the input ends it while a password is asked for" "$(carry put 2201 anna close:3) $(left)" "ended 000"
    words "open sesame"; check "while the yes is waited for" "$(carry put 2201 anna "sleep:1") $(left) $(tree anna)" "asked 000 $before"
    for after in 0.4 0.7 1 1.3 1.6 2; do
        check "and $after s after the start" "$(carry put 2201 anna close:$after) $(left) $(tree anna)" "ended 000 $before"
    done
    whole=0 none=0; export -f putter
    for after in 0 0.05 0.1 0.2 0.4 0.8; do
        carry put 2201 anna "run:(sleep $after; kill \$(putter)) &" yes > /dev/null; sleep 1
        case "$(tree anna)" in "$before") none=$((none + 1)) ;; "$installed") whole=$((whole + 1)) ;; esac
        words "open sesame"; carry remove 2201 anna > /dev/null
    done
    check "after the yes it is there whole or not at all ($whole and $none times)" "$((whole + none)) $(left) $(tree anna)" "6 000 $before"
    ( carry put 2201 anna sleep:20 ) > /dev/null & wanted; sleep 3
    kill -9 "$(putter)"; sleep 2.5
    check "killed, it leaves a folder in memory and nothing that runs" "$(left) $(tree anna)" "100 $before"
    rm -r "$XDG_RUNTIME_DIR"/mgem-keys-*
    ( carry put 2301 anna sleep:20 ) > /dev/null & sleep 2; kill -9 "$(putter)"; sleep 2.5
    check "also while nobody answers" "$(left)" 100
    rm -r "$XDG_RUNTIME_DIR"/mgem-keys-*
    # A computer that does not behave once the login is done.
    act() { cat > /tmp/act; }
    begins='echo "MGEM-PROMPT system Linux x86_64"; read -r size sum; echo "MGEM-PROMPT send"; head -c "$size" > /dev/null; echo "MGEM-PROMPT ready"; read -r job'
    act <<< "$begins"'; printf "MGEM-PROMPT say a\033[2J\u202eb<b>c</b>\n"; head -c 3000 /dev/zero | tr "\0" x | sed "s/^/MGEM-PROMPT item /"; echo; echo "MGEM-PROMPT reached"; echo "MGEM-PROMPT ask"'
    check "a word that is not its own ends it" "$(carry put 2201 gus) $(told .text)" \
        "halted atelier answers in a way that is not understood. Nothing is changed"
    act <<< "$begins"'; printf "MGEM-PROMPT say a\033[2J\342\200\256b<b>c</b>\n"; head -c 3000 /dev/zero | tr "\0" x | sed "s/^/MGEM-PROMPT item /"; echo; echo "MGEM-PROMPT ask"; read -r yes; echo "MGEM-PROMPT done"'
    check "its text is cut and has no codes" "$(carry put 2201 gus) $(text | head -n 1) $(text | wc -L)" "asked a[2Jb<b>c</b> 402"
    act <<< "$begins"'; yes "MGEM-PROMPT say x"'
    check "one that talks without end is stopped" "$(carry put 2201 gus) $(told .text | cut -c1-38)" "halted atelier writes more than it should. No"
    act <<< 'echo "MGEM-PROMPT system Linux mips"; read -r size sum'
    check "a processor without a program is told of" "$(carry put 2201 gus) $(told .text | grep -c 'the kind mips')" "halted 1"
    act <<< "$begins"'; echo "MGEM-PROMPT ask"; read -r yes; exit 1'
    check "one that hangs up after the yes too" "$(carry put 2201 gus yes) $(told .text | grep -c 'How far it got is not known')" "asked halted 1"
    act <<< "$begins"'; echo "MGEM-PROMPT done"; yes "MGEM-PROMPT ask"'
    check "nor is one believed that goes on after the end" "$(carry put 2201 gus)" halted
    act <<< 'echo "MGEM-PROMPT system Linux x86_64"; sleep 100'
    begun=$SECONDS; check "one that hangs after the login is given up" "$(carry put 2201 gus) $(told .text | cut -c1-36) $(left)" \
        "halted atelier does not answer any more. No 000"
    check "after a minute" "$((SECONDS - begun < 75))" 1 ;;
esac
exit "$failed"
