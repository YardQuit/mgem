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
# It makes accounts and changes /etc, so it runs only as the root of a container that is thrown away, in "dev root". It
# needs the helpers built.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
here="$(realpath "$(dirname "$0")")"

if [ "$(id -u)" = 0 ]; then
    ssh-keygen -q -A > /dev/null 2>&1
    for one in anna bo cee dan eve fay; do useradd -m "$one"; echo "$one:open sesame" | chpasswd 2> /dev/null; done
    usermod -s /usr/sbin/nologin bo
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
# Waits until a password is asked for.
wanted() { for _ in $(seq 150); do [ "$(asked)" = 1 ] && break; sleep 0.1; done; sleep 0.3; }
# The process of mgem-put-key.
putter() { cat /proc/[0-9]*/stat 2> /dev/null | awk '$2 == "(mgem-put-key)" && $3 != "Z" { print $1; exit }'; }
# What is left of it: folders in memory, those of ssh-copy-id, and programs.
left() {
    echo "$(find "$XDG_RUNTIME_DIR" -name 'mgem-keys-*' | wc -l)$(ls -A "$S" | grep -c copy-id)$(
        cat /proc/[0-9]*/stat 2> /dev/null | awk '$3 != "Z" && $2 ~ /^\((askssh.py|pinentry|ssh|ssh-copy-id|mgem-put-key)\)$/' | wc -l)"
}

case "$1" in
usual)
    words "open sesame" "one word"
    check "a first time asks about the computer, and then puts the key there" "$(put 2201 anna same)" "unknown done"
    check "and it logs in" "$(logs_in 2201 anna)" anna
    check "the two passwords are asked for once each, with whose they are" "$(questions)" \
        "The password of anna on atelier. It is used to put the key there, and is not kept.|The password of the SSH key Kim. The login is tried with it."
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
    words "zebra crossing" "open sesame" "yellow canary"
    # Files that anything writes in this time are kept, also those that are gone afterwards.
    ( for _ in $(seq 200); do cat "$XDG_RUNTIME_DIR"/mgem-keys-*/* "$S"/ssh-copy-id*/* 2> /dev/null; sleep 0.02; done ) > "$HOME/files" &
    check "a key is put there after a wrong password" "$(put 2201 anna again)" "password done"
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
    cat > "$HOME/asked.py" <<'PY'
import os, runpy, sys
path, question = sys.argv[1:3]
sys.path.insert(0, os.path.dirname(path))
import askssh
askssh.SSH = "/usr/bin/bash"
sys.argv = [path, question]
askssh.main()
PY
    ask() { # question
        : > "$HOME/how"; : > "$HOME/asked"
        MGEM_ASKED="$HOME/how" MGEM_LOGIN=anna@box MGEM_ACCOUNT=anna MGEM_COMPUTER=box MGEM_KEY="${KEY-}" MGEM_KEY_NAME=Kim \
            MGEM_PUTTER=$$ bash -c 'python3 -I "$0" "$1" "$2"; exit' "$HOME/asked.py" "$askpass" "$1" "${2-StrictHostKeyChecking=yes}" 2> /dev/null
        echo " $(paste -sd, "$HOME/how") $(asked)"
    }
    words "zebra crossing"
    check "the question for the password is answered" "$(ask "anna@box's password: ")" "zebra crossing
 asking,given 1"
    check "also in the words of the computer" "$(ask "(anna@box) Password: ")" "zebra crossing
 asking,given 1"
    check "not from another ssh" "$(ask "anna@box's password: " x)" "  0"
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
    KEY="$S/k"; check "that for the password of the key is" "$(ask "Enter passphrase for key '$S/k': ")" "zebra crossing
 asking,given 1"
    check "and not for another one" "$(ask "Enter passphrase for key '$S/k2': ")" "  0"
    KEY="/$(printf 'å%.0s' $(seq 80))"
    check "a long name is cut as ssh does" "$(ask "Enter passphrase for key '$(head -c 100 <<< "$KEY")': " | head -n 1)" "zebra crossing"
    words "zebra crossing" "yellow canary"
    check "a second question in one run gets none" "$(ask "anna@box's password: " > /dev/null; echo "asking" > "$HOME/how"
        MGEM_ASKED="$HOME/how" MGEM_LOGIN=anna@box MGEM_ACCOUNT=anna MGEM_COMPUTER=box MGEM_PUTTER=$$ \
            bash -c 'python3 -I "$0" "$1" "$2"; exit' "$HOME/asked.py" "$askpass" "anna@box's password: " StrictHostKeyChecking=yes 2> /dev/null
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
esac
exit "$failed"
