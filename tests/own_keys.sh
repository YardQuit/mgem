#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how a person's own keys are read and changed by the script for GPG, in "dev run". The parts:
#   own_keys.sh list     what is told of keys, of odd ones too
#   own_keys.sh change   making, renewing and trusting keys, and their password
#   own_keys.sh files    what is written to files and taken in from them
#   own_keys.sh server   a key server
#   own_keys.sh delete   deleting
#   own_keys.sh borrowed keys of others that use a part of one's own, or of what is no key of gpg
#   own_keys.sh settings what the person's own settings of gpg change, and where the keys are
#   own_keys.sh killed   what a script that was killed leaves behind
#   own_keys.sh limits   what holds when gpg or a server does not behave
# All of it happens in a home folder that is made for it.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
. "$(dirname "$0")/made_up_keys.sh"
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
script="$(dirname "$0")/../qml/Mgem/Keys/gpg.py"
# Asks for something, one request to a word, and prints what an expression makes of the last answer, "a".
ask() { # expression, requests
    local expression="$1"; shift
    printf '%s\n' "$@" | timeout 60 python3 -I "$script" 2> "$HOME/errors" | tail -n 1 | python3 -c '
import json, sys
a = json.loads(sys.stdin.read())
print(eval(sys.argv[1]))' "$expression"
    grep -v '^$' "$HOME/errors"
}
# Does something with one key and prints the problem, or "done".
act() { # what, fingerprint, more of the request
    # Only names that were shown can be trusted.
    ask 'a.get("problem", "done")' '{"do": "list"}' "{\"do\": \"$1\", \"id\": \"$2\"${3:+, $3}}"
}
of() { # fingerprint, expression about the key "k"
    ask "next((($2) for k in a[\"keys\"] if k[\"id\"] == \"$1\"), \"none\")" '{"do": "list"}'
}
# In how many days the parts of a key end, the first part first.
days() {
    quietly --with-colons --list-keys -- "$1" | awk -F: -v now="$(date +%s)" \
        '/^(pub|sub)/ { printf "%s%s", sep, $2 == "r" ? "revoked" : $7 == "" ? "never" : int(($7 - now) / 86400 + 0.5); sep = " " }'
}
prints() { quietly --with-colons --list-keys | awk -F: '/^pub/ { want = 1 } /^fpr/ && want { print $10; want = 0 }' | \
    sort | paste -sd,; }
mode() { stat -c %a "$1"; }
grips() { ls "$GNUPGHOME/private-keys-v1.d" | wc -l; }
# Runs the rest in the folders of somebody else.
elsewhere() { ( serving=; . "$(dirname "$0")/made_up_keys.sh"; words "one word"; "$@" ); }
import() { echo "{\"do\": \"import\", \"ids\": [\"$1\"]}"; }
look() { echo "{\"do\": \"look\", \"path\": \"$1\"}"; }
words "one word"

case "$1" in
list)
    rmdir "$HOME/out"
    mv "$GNUPGHOME" "$HOME/kept"
    check "without a folder for gpg there are no keys" "$(ask 'a["keys"]' '{"do": "list"}')" "[]"
    check "and none is made" "$([ -e "$GNUPGHOME" ] || echo none)" none
    mkdir -m 700 "$GNUPGHOME"
    check "nor are files made in an empty one" "$(ask 'a["keys"]' '{"do": "list"}') $(ls -A "$GNUPGHOME")" "[] "
    rmdir "$GNUPGHOME"; mv "$HOME/kept" "$GNUPGHOME"
    new_key "Anna Lind <anna@example.org>" 2y
    anna="$(print_of anna@)"
    check "a key is told of" "$(of "$anna" 'k["name"], k["address"], k["make"], k["uses"], k["secret"], k["state"], k["trusted"], k["typed"]')" \
        \
        "('Anna Lind', 'anna@example.org', 'Ed25519', ['sign', 'encrypt', 'certify'], 'here', 'good', True, 'Anna Lind')"
    check "with its fingerprint in fours" "$(of "$anna" 'k["fingerprint"].replace(" ", ""), len(k["fingerprint"])')" \
        "('$anna', 49)"
    check "and what can be done with it" "$(of "$anna" '" ".join(k["actions"])')" \
        "renew send export password backup revocation delete"
    new_key "Old <old@example.org>" 1y 400
    old="$(print_of old@)"
    check "one that has ended is told of" \
        "$(of "$old" 'k["state"], round((a.get("now", __import__("time").time()) - k["ends"]) / 86400)')" "('good', 35)"
    new_key "Part <part@example.org>" 5y
    part="$(print_of part@)"
    quietly --quick-set-expire -- "$part" 10d "$(subkey_of part@)"
    check "a key ends when the first of its uses does" "$(of "$part" 'round((k["ends"] - k["begins"]) / 86400)')" 10
    quietly --quick-add-key -- "$part" cv25519 encr 4y
    check "but not when a later part has taken that over" "$(of "$part" 'round((k["ends"] - k["begins"]) / 86400)')" \
        1460
    new_key $'Evil\u202e\u200b\\x41\x01 <img src=x>:%s <a@b.c>' never
    evil="$(print_of a@b.c)"
    check "an odd name comes whole, and is not to be typed" \
        "$(of "$evil" 'k["name"] == "Evil\u202e\u200b\\x41\x01 <img src=x>:%s", k["typed"] == k["id"][-8:], k["ends"]')" \
            "(True, True, None)"
    new_key "$(printf 'x%.0s' $(seq 1500)) <long@example.org>" never
    check "a long one is cut" "$(of "$(print_of long@)" 'len(k["name"])')" 201
    quietly --armor --export -- "$anna" > "$HOME/anna"
    quietly --armor --export-secret-subkeys -- "$anna" > "$HOME/sub"
    quietly --yes --delete-secret-and-public-key -- "$anna"
    quietly --import "$HOME/anna"
    check "a key of another has no secret part" "$(of "$anna" 'k["secret"], " ".join(k["actions"]), k["trusted"]')" \
        "('none', 'trust export delete', False)"
    quietly --import "$HOME/sub"
    check "nor all of it when only the parts below are here, and they do not make it one's own" \
        "$(of "$anna" 'k["secret"], k["own"], " ".join(k["actions"])')" "('part', False, 'own export delete')"
    check "nor is anything done with it as if it were" \
        "$(for what in renew password trust; do act $what "$anna"; done | xargs) $(act send "$anna" '"server": "hkp://x"')" \
        "impossible impossible impossible impossible"
    act own "$anna" > /dev/null
    check "until that is said" "$(of "$anna" 'k["secret"], k["own"], " ".join(k["actions"])')" \
        "('part', True, 'send export password revocation delete')"
    check "what cannot be done is refused" \
        "$(act renew "$anna") $(act backup "$anna" "\"path\": \"$HOME/x\"") $(ls "$HOME/x" 2> /dev/null)" \
        "impossible impossible "
    check "so is a name in place of a fingerprint" \
        "$(act renew anna@example.org) $(act renew "${old: -16}") $(act renew "$(subkey_of old@)")" "gone gone gone" ;;
change)
    check "a key is made" "$(ask 'len(a["id"])' '{"do": "make", "name": "Anna Lind", "address": "anna@example.org"}')" \
        40
    anna="$(print_of anna@)"
    check "for two years, Ed25519, and gpg asked for the password" \
        "$(days "$anna") $(of "$anna" 'k["make"]') $(asked)" "730 never Ed25519 1"
    check "there is a certificate to take it back" "$(ls "$GNUPGHOME/openpgp-revocs.d")" "$anna.rev"
    again='{"do": "make", "name": "Anna Lind", "address": "anna@example.org"'
    check "a second one for the same name is asked about" "$(ask 'a["problem"]' "$again}")" there
    check "and made then" "$(ask 'len(a["id"])' "$again, \"again\": true}") $(prints | tr -cd , | wc -c)" "40 1"
    words cancel
    check "without a password none is made" \
        "$(ask 'a["problem"]' '{"do": "make", "name": "Bo", "address": "bo@example.org"}') $(print_of bo@)" "cancelled "
    for name in '' 'a\nb' 'A <b@c.d>' ' x' 'x\u202ey' 'x\u200by' '\u3164'; do
        check "no key is made for the name \"$name\"" \
            "$(ask 'a["problem"]' "{\"do\": \"make\", \"name\": \"$name\", \"address\": \"bo@example.org\"}")" name
    done
    for name in '' 'x' 'a b@c.d' 'a@b.c>\n' 'a@b@c'; do
        check "nor for the address \"$name\"" \
            "$(ask 'a["problem"]' "{\"do\": \"make\", \"name\": \"Bo\", \"address\": \"$name\"}")" address
    done
    words "one word"
    check "a name that looks like an option is a name" \
        "$(ask 'len(a["id"])' '{"do": "make", "name": "--yes", "address": "-o@example.org"}') $(of "$(print_of -o@)" 'k["name"]')" \
            "40 --yes"
    made="$(LC_ALL=C ask 'a["id"]' '{"do": "make", "name": "Åsa Öberg", "address": "asa@example.org"}')"
    check "a name keeps its letters, whatever the language is" "$(of "$made" 'k["name"]')" "Åsa Öberg"
    # Each has an address of its own: gpg refuses a second key for the same one before it asks for a password.
    late() { echo "{\"do\": \"make\", \"name\": \"Late\", \"address\": \"late$1@example.org\"}"; }
    stop() { # after how many seconds from the password
        words "one word"
        python3 -I "$script" < <(late "$1") > /dev/null & local running=$!
        for _ in $(seq 200); do [ "$(asked)" -ge 1 ] && break; sleep 0.02; done
        begun=$((begun + $(asked)))
        sleep "$1"; kill -TERM "$running" 2> /dev/null; wait "$running" 2> /dev/null
        sleep 0.5; gpgconf --kill gpg-agent
    }
    used() { quietly --with-colons --with-keygrip --list-keys | awk -F: '/^grp/ { print $10 }' | sort -u | wc -l; }
    begun=0
    for after in 0 0.02 0.04 0.06 0.08 0.1 0.15 0.2 0.3; do stop "$after"; done 2> /dev/null
    check "stopped while a key is made, no part is left without its key" "$begun $(grips)" "9 $(used)"
    before="$(grips)"; words wait
    python3 -I "$script" < <(late -waiting) > /dev/null & running=$!
    for _ in $(seq 100); do [ "$(asked)" = 1 ] && break; sleep 0.05; done
    kill -TERM "$running"; SECONDS=0; wait "$running" 2> /dev/null
    check "while the password is asked for it stops at once" "$(asked) $((SECONDS < 3)) $(grips)" "1 1 $before"
    # Another program holds the key ring, in the way that gpg does.
    words "one word"; sleep 60 & holds=$!
    printf '%10d
%s
' "$holds" "$(uname -n)" > "$GNUPGHOME/pubring.kbx.lock"
    python3 -I "$script" < <(late -locked) > /dev/null & running=$!
    for _ in $(seq 100); do [ "$(grips)" = $((before + 2)) ] && break; sleep 0.05; done; sleep 1
    check "it waits for a key ring that is locked" "$(kill -0 "$running" 2> /dev/null && echo waits) $(($(grips) - before))" \
        "waits 2"
    kill -TERM "$running"; SECONDS=0; wait "$running" 2> /dev/null
    check "and stops soon all the same, with nothing left" "$((SECONDS < 8)) $(grips)" "1 $before"
    kill "$holds"; rm "$GNUPGHOME/pubring.kbx.lock"
    words "one word"; chmod 400 "$GNUPGHOME/pubring.kbx"; other="$GNUPGHOME/private-keys-v1.d/$(printf 'A%.0s' $(seq 40)).key"
    echo other > "$other"
    check "a key that cannot be written leaves nothing" "$(ask '"problem" in a' "$(late -unwritten)") $(asked) $(grips)" \
        "True 1 $((before + 1))"
    chmod 600 "$GNUPGHOME/pubring.kbx"; rm "$other"

    new_key "Old <old@example.org>" 1y 400
    old="$(print_of old@)"
    quietly --faked-system-time "$(date -d "399 days ago" +%s)" --quick-set-expire -- "$old" 1y '*'
    words "one word"
    check "a key that has ended" "$(days "$old")" "-34 -34"
    check "is renewed with its parts, for one password" "$(act renew "$old") $(days "$old") $(asked)" "done 730 730 1"
    new_key "Parts <parts@example.org>" 1y 400
    parts="$(print_of parts@)" first="$(subkey_of parts@)"
    past() { quietly --faked-system-time "$(date -d "$1 days ago" +%s)" "${@:2}"; }
    past 399 --quick-set-expire -- "$parts" 100d "$first"
    past 300 --quick-add-key -- "$parts" cv25519 encr 1y
    past 300 --quick-add-key -- "$parts" ed25519 auth 5y
    past 300 --quick-add-key -- "$parts" ed25519 sign 60d
    printf 'key 3\nrevkey\ny\n0\n\ny\nsave\n' | quietly --command-fd 0 --edit-key "$parts" > /dev/null
    before="$(days "$parts")"
    check "a key with old, taken back and longer parts" "$before" "-34 -298 -34 revoked -239"
    act renew "$parts" > /dev/null
    check "keeps those as they are" "$(days "$parts")" "730 -298 730 revoked -239"
    new_key "Long <long@example.org>" 5y
    check "nothing is made shorter" \
        "$(of "$(print_of long@)" '"renew" in k["actions"]') $(act renew "$(print_of long@)") $(days "$(print_of long@)")" \
            "False impossible 1825 never"

    new_key "Wrong <wrong@example.org>" 30d
    wrong="$(print_of wrong@)"
    words "another word"
    check "a wrong password renews nothing" "$(act renew "$wrong") $(days "$wrong") $(asked)" "wrong 30 never 3"
    words cancel
    words terminal
    check "a pinentry without a window is told of" "$(act renew "$wrong") $(act password "$wrong")" "prompt prompt"
    words cancel
    check "nor does none" "$(act renew "$wrong") $(days "$wrong") $(asked)" "cancelled 30 never 1"
    words cancel "one word" "new word"
    check "a password that is not given changes nothing" "$(act password "$wrong")" locked
    words "one word"
    check "and the old one still opens all parts" "$(act backup "$wrong" "\"path\": \"$HOME/out/a\"")" done
    words "one word" "new word"
    check "the password is changed" "$(act password "$wrong") $(asked)" "done 2"
    words "one word"
    check "the old one does not open it any more" \
        "$(act renew "$wrong") $(act backup "$wrong" "\"path\": \"$HOME/out/b\"") $(ls "$HOME/out")" "wrong wrong a"
    echo verbose > "$GNUPGHOME/gpg.conf"; words "new word" "newer word"
    check "nor does it matter how much gpg tells" "$(act password "$wrong")" done
    words "newer word" "new word"; act password "$wrong" > /dev/null; rm "$GNUPGHOME/gpg.conf"
    grip="$(quietly --with-colons --with-keygrip --list-keys "$wrong" | awk -F: '/^grp/ { found = $10 } END { print found }')"
    cp "$GNUPGHOME/private-keys-v1.d/$grip.key" "$HOME/part"
    words "new word" "newest word"; act password "$wrong" > /dev/null
    cp "$HOME/part" "$GNUPGHOME/private-keys-v1.d/$grip.key"
    words "newest word" "other word" cancel
    check "a change that ends between two parts is told of" "$(act password "$wrong")" halfway
    words "other word" "new word" "new word" "new word"; act password "$wrong" > /dev/null
    words "new word"
    check "the new one does" "$(act renew "$wrong") $(days "$wrong")" "done 730 never"
    echo "pinentry-program /nowhere" > "$GNUPGHOME/gpg-agent.conf"; gpgconf --kill gpg-agent
    check "without pinentry it says so" "$(act renew "$wrong")" prompt
    echo "pinentry-program $HOME/pinentry" > "$GNUPGHOME/gpg-agent.conf"

    words wait
    echo "{\"do\": \"renew\", \"id\": \"$wrong\"}" | python3 -I "$script" > "$HOME/late" &
    for _ in $(seq 50); do [ "$(asked)" = 1 ] && break; sleep 0.1; done
    running() { cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ' | grep -c "$1"; }
    disown
    kill -9 $(cat /proc/[0-9]*/stat 2> /dev/null | awk '$2 == "(python3)" { print $1 }' | while read -r one; do
        grep -q Keys/gpg.py "/proc/$one/cmdline" && echo "$one"; done) 2> /dev/null
    sleep 1.5
    check "nothing asks any more when the window is gone" \
        "$(running "$HOME/[p]inentry") $(running "[q]uick-set-expire") $(cat "$HOME/late")" "0 0 "

    words "one word"
    quietly --armor --export-secret-keys -- "$old" > "$HOME/old"; quietly --yes --delete-secret-and-public-key -- "$old"
    quietly --import "$HOME/old"
    check "a key from a file is not one's own yet" "$(of "$old" 'k["trusted"], "own" in k["actions"]')" "(False, True)"
    check "and is when that is said" "$(act own "$old") $(of "$old" 'k["trusted"], "own" in k["actions"]')" \
        "done (True, False)"
    ( . "$(dirname "$0")/made_up_keys.sh"; words "one word"; new_key "Cecilia <c@example.org>" 1y; quietly --armor --export > /tmp/cecilia )
    quietly --import /tmp/cecilia; c="$(print_of c@)"
    words cancel
    check "a key is not trusted without the password" "$(act trust "$c") $(of "$c" 'k["trusted"]')" "cancelled False"
    words "one word"
    check "it is with it" "$(act trust "$c") $(of "$c" 'k["trusted"], "trust" in k["actions"]')" "done (True, False)"
    check "and that is told to nobody" \
        "$(quietly --with-colons --list-sigs -- "$c" | awk -F: '/^sig/ { print $11 }' | grep -c l) $(quietly --export -- "$c" | gpg --list-packets 2> /dev/null | grep -c 'sigclass 0x10')" \
            "1 0"
    check "one's own is not trusted that way" "$(act trust "$old")" impossible
    elsewhere bash -c ". $(dirname "$0")/made_up_keys.sh; words 'one word'; new_key 'Dan <dan@example.org>' 1y
        d=\$(print_of dan@); gpg --export \$d > /tmp/dan; sleep 1; quietly --quick-add-uid \$d 'Your Bank <bank@example.org>'
        quietly --quick-set-primary-uid \$d 'Your Bank <bank@example.org>'; gpg --export \$d > /tmp/bank"
    quietly --import /tmp/dan; d="$(print_of dan@)"; words "one word"; act trust "$d" > /dev/null
    check "a name that comes later is told of before it is taken in" \
        "$(ask 'a["keys"][0]["changes"]' "$(look /tmp/bank)")" "{'names': {'count': 1, 'some': ['Your Bank <bank@example.org>']}}"
    quietly --import /tmp/bank
    check "and is not trusted for the first" "$(of "$d" 'k["name"], k["trusted"], k["others"], "trust" in k["actions"]')" \
        "('Dan', True, [{'name': 'Your Bank <bank@example.org>', 'trusted': False}], True)"
    words "one word"
    check "until it is compared too" "$(act trust "$d") $(of "$d" 'k["others"][0]["trusted"], "trust" in k["actions"]')" \
        "done (True, False)"
    elsewhere bash -c ". $(dirname "$0")/made_up_keys.sh; words 'one word'; new_key 'Many <many@example.org>' 1y
        m=\$(print_of many@); for n in \$(seq 2 21); do quietly --quick-add-uid \$m \"Name \$n\"
            [ \$n != 20 ] || quietly --export \$m > /tmp/twenty; done; quietly --export \$m > /tmp/more"
    quietly --import /tmp/twenty; m="$(print_of many@)"
    check "a key can be trusted when all of its names are shown" \
        "$(of "$m" 'k["comparable"], len(k["others"]), k["unnamed"], "trust" in k["actions"]')" "(True, 19, 0, True)"
    quietly --import /tmp/more; words "one word"
    check "and not with one more" "$(of "$m" 'k["comparable"], k["unnamed"]') $(act trust "$m")" "(False, 1) impossible"
    elsewhere bash -c ". $(dirname "$0")/made_up_keys.sh; words 'one word'; new_key 'Eva <eva@example.org>' 1y
        e=\$(print_of eva@); quietly --export \$e > /tmp/eva1; quietly --quick-add-uid \$e 'Your Bank'
        quietly --export \$e > /tmp/eva2; quietly --quick-add-uid \$e $(printf 'x%.0s' $(seq 201))
        quietly --export \$e > /tmp/eva3"
    quietly --import /tmp/eva1; e="$(print_of eva@)"; words "one word"
    { echo '{"do": "list"}'; sleep 1.5; quietly --import /tmp/eva2; echo "{\"do\": \"trust\", \"id\": \"$e\"}"
    } | python3 -I "$script" | tail -n 1 > "$HOME/late"
    check "nor is a name that came after the others were shown" "$(cat "$HOME/late") $(of "$e" 'k["trusted"]')" \
        '{"problem": "changed"} False'
    quietly --import /tmp/eva3
    check "nor one that is cut" "$(of "$e" 'k["comparable"]') $(act trust "$e")" "False impossible" ;;
files)
    new_key "Anna Lind <anna@example.org>" 2y; new_key "Bo <bo@example.org>" 2y
    anna="$(print_of anna@)" out="$HOME/out" umask="$(umask)"
    words "one word"
    check "the public part is saved" \
        "$(act export "$anna" "\"path\": \"$out/anna.asc\"") $(grep -c 'BEGIN PGP PUBLIC' "$out/anna.asc") $(asked)" \
        "done 1 0"
    check "for others to read" "$(mode "$out/anna.asc")" "$(printf %o $((0666 & ~umask)))"
    check "with this key alone" \
        "$(ask '[k["name"] for k in a["keys"]]' "{\"do\": \"look\", \"path\": \"$out/anna.asc\"}")" "['Anna Lind']"
    words "one word"
    check "a backup is saved" "$(act backup "$anna" "\"path\": \"$out/anna.key\"") $(grep -c 'BEGIN PGP PRIVATE' "$out/anna.key") $(asked)" \
        "done 1 1"
    check "for nobody else to read" "$(mode "$out/anna.key")" 600
    check "and locked" "$(gpg --list-packets "$out/anna.key" 2> /dev/null | grep -c 'protect count')" 2
    echo mine > "$out/there"; chmod 644 "$out/there"; words "one word"
    check "no file is lost, and no password asked for" \
        "$(act backup "$anna" "\"path\": \"$out/there\"") $(act export "$anna" "\"path\": \"$out/there\"") $(act revocation "$anna" "\"path\": \"$out/there\"") $(cat "$out/there") $(asked)" \
            \
        "exists exists exists mine 0"
    check "until that is wanted" \
        "$(act backup "$anna" "\"path\": \"$out/there\", \"replace\": true") $(mode "$out/there") $(grep -c PRIVATE "$out/there")" \
            "done 600 2"
    ln -s "$out/nowhere" "$out/link"
    check "a link is a file that is there" \
        "$(act backup "$anna" "\"path\": \"$out/link\"") $(ls "$out/nowhere" 2> /dev/null)" "occupied "
    mkdir "$out/shut"; chmod 500 "$out/shut"
    check "a folder that cannot be written to is told of" \
        "$(act backup "$anna" "\"path\": \"$out/shut/a\"") $(act export "$anna" '"path": "a.asc"')" \
        "unwritten unwritten"
    words "another word"
    check "a wrong password saves nothing" \
        "$(act backup "$anna" "\"path\": \"$out/wrong\"") $(ls "$out/wrong" 2> /dev/null)" "wrong "
    words cancel
    check "nor does none" "$(act backup "$anna" "\"path\": \"$out/wrong\"") $(ls "$out/wrong" 2> /dev/null)" "locked "
    check "the certificate that takes it back is saved" \
        "$(act revocation "$anna" "\"path\": \"$out/anna.rev\"") $(mode "$out/anna.rev") $(grep -c '^:-----BEGIN' "$out/anna.rev")" \
            "done 600 1"

    # What holds a secret key is never written over, whatever is saved there, nor is what may hold one.
    words "one word"; keys="$out/precious"; mkdir -p "$keys" "$HOME/.ssh"
    quietly --armor --export-secret-keys -- "$anna" > "$keys/armoured"
    words "one word"; quietly --export-secret-keys -- "$anna" > "$keys/binary"
    words "one word"; quietly --export-secret-subkeys -- "$anna" > "$keys/subkeys"
    { quietly --export -- "$anna"; cat "$keys/binary"; } > "$keys/behind"
    # A secret key packet with the newer form of header.
    printf '\xc5\x06\x04aaaaa' > "$keys/newer"
    ssh-keygen -q -t ed25519 -N "" -f "$keys/ssh"
    printf 'PuTTY-User-Key-File-3: ssh-ed25519\n' > "$keys/putty"
    printf '(21:protected-private-key(3:ecc))' > "$keys/agent"
    # One of PGP 2, as gpg still takes them in; what the ">" of PowerShell makes of one; and those of age and of SSH 1.
    sed 's/PGP PRIVATE KEY/PGP SECRET KEY/' "$keys/armoured" > "$keys/old"
    iconv -f ascii -t utf-16 "$keys/armoured" > "$keys/wide"
    printf 'AGE-SECRET-KEY-1QQ\n' > "$keys/age"
    printf 'SSH PRIVATE KEY FILE FORMAT 1.1\n' > "$keys/first"
    # A secret part alone, and the folder of gpg by another way.
    printf '\xc7\x06\x04aaaaa' > "$keys/part"; ln -s "$GNUPGHOME" "$out/linked"
    cp "$keys/binary" "$keys/unreadable"; chmod 000 "$keys/unreadable"
    mkdir -p "$HOME/.gnupg"; echo mine > "$HOME/.gnupg/notes"
    mkdir -p "$HOME/.gnupg"; echo mine > "$HOME/.gnupg/notes"
    echo mine > "$GNUPGHOME/notes"; echo "Host x" > "$HOME/.ssh/config"
    precious=("$keys"/{armoured,binary,subkeys,behind,newer,part,old,wide,ssh,first,putty,age,agent,unreadable} \
        "$GNUPGHOME/notes" "$out/linked/notes" "$HOME/.gnupg/notes" "$HOME/.ssh/config")
    contents() { chmod 600 "$keys/unreadable"; md5sum "${precious[@]}" | md5sum; chmod 000 "$keys/unreadable"; }
    before="$(contents)"
    for what in export backup revocation; do
        words "one word"
        check "$what writes over nothing that may hold a secret key" "$(for file in "${precious[@]}"; do
            echo "${file##*/}=$(act "$what" "$anna" "\"path\": \"$file\", \"replace\": true")"
            done | grep -v =occupied | xargs) $(asked)" " 0"
        check "and $what leaves them as they were" "$(contents)" "$before"
        check "$what does not ask whether to replace one" "$(act "$what" "$anna" "\"path\": \"$keys/binary\"")" occupied
        words "one word"; quietly --armor --export -- "$anna" > "$keys/public"
        check "$what replaces a public key" \
            "$(act "$what" "$anna" "\"path\": \"$keys/public\", \"replace\": true")" done
    done
    # A secret key that comes to the place while the file is being written.
    cat > "$HOME/late.py" <<'PY'
import os, shutil, sys
sys.path.insert(0, sys.argv[1])
import keeping
written = os.fsync
for replace in (True, False):
    path = os.path.join(sys.argv[2], f"late-{replace}")
    if replace:
        with open(path, "w") as file:
            file.write("mine")

    def late(handle):
        written(handle)
        shutil.copy(os.path.join(sys.argv[2], "binary"), path)

    os.fsync = late
    try:
        keeping.save(path, b"over", replace)
        print("written")
    except keeping.Refused as refused:
        print(refused)
    with open(path, "rb") as file:
        print(file.read() != b"over")
PY
    # Behind other packets, whichever way the header of those gives its length.
    cat > "$HOME/lengths.py" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import keeping
secret = b"\xc5\x02\x04a"
before = {"one": b"\xc6\x03abc", "two": b"\xc6\xc0\x00" + bytes(192), "five": b"\xc6\xff\0\0\x01\x00" + bytes(256),
          "parts": b"\xcb\xe1ab\x01c", "old-one": b"\x98\x03abc", "old-two": b"\x99\x01\x00" + bytes(256),
          "old-four": b"\x9a\0\0\0\x03abc"}
print(*(name for name, data in before.items()
        if not keeping.secret_packets(data + secret) or keeping.secret_packets(data)))
PY
    check "a secret key is found behind packets of every form" \
        "$(python3 -I -B "$HOME/lengths.py" "$(dirname "$script")")" ""
    check "it is looked at again just before the file is put in place" \
        "$(python3 -I -B "$HOME/late.py" "$(dirname "$script")" "$keys" | xargs)" "occupied True occupied True"
    chmod 600 "$keys/unreadable"; rm "$GNUPGHOME/notes" "$HOME/.ssh/config"

    check "nothing is left over" "$(ls -A "$out" "$keys" | grep -c '^\.mgem')" 0
    printf '\n' > "$HOME/words"; quietly --quick-generate-key -- "Open <open@example.org>" default default 2y
    check "without a password there is no backup" \
        "$(act backup "$(print_of open@)" "\"path\": \"$out/open\"") $(ls "$out/open" 2> /dev/null)" "open "

    before="$(prints)"
    look='{"do": "look", "path": "'
    check "what is in a file is shown" \
        "$(ask '[(k["name"], k["known"], k["private"], k["id"] == "'"$anna"'") for k in a["keys"]]' "$look$out/anna.key\"}")" \
            "[('Anna Lind', True, True, True)]"
    quietly --yes --delete-secret-and-public-key -- "$anna"; before="$(prints)"
    check "a new key is shown as new" "$(ask 'a["keys"][0]["known"]' "$look$out/anna.asc\"}")" False
    check "and not taken in by that" "$(prints)" "$before"
    check "nor is one that was not shown" \
        "$(ask 'a["problem"]' "$look$out/anna.asc\"}" "{\"do\": \"import\", \"ids\": [\"$(print_of bo@)\"]}") $(ask 'a["problem"]' "{\"do\": \"import\", \"ids\": [\"$anna\"]}")" \
            "gone gone"
    cp "$out/anna.asc" "$out/swapped"
    { echo "$look$out/swapped\"}"; sleep 1; cat "$out/anna.key" > "$out/swapped"
    echo "{\"do\": \"import\", \"ids\": [\"$anna\"]}"; } | python3 -I "$script" > /dev/null
    check "what is taken in is what was shown" "$(of "$anna" 'k["secret"]')" none
    words cancel
    check "a backup is taken in without a password" \
        "$(ask 'a' "$look$out/anna.key\"}" "{\"do\": \"import\", \"ids\": [\"$anna\"]}") $(of "$anna" 'k["secret"], k["trusted"]') $(asked)" \
            "{'left': 0} ('here', False) 0"
    check "the certificate cannot be taken in by mistake" "$(ask 'a["problem"]' "$look$out/anna.rev\"}")" keyless
    sed 's/^:--/--/' "$out/anna.rev" > "$out/anna.rev2"
    check "once it is made ready it says what it does" \
        "$(ask '[(k["name"], k["state"], k["known"]) for k in a["keys"]]' "$look$out/anna.rev2\"}") $(of "$anna" 'k["state"]')" \
            "[('Anna Lind', 'revoked', True)] good"
    check "and does it" "$(ask 'a' "$look$out/anna.rev2\"}" "{\"do\": \"import\", \"ids\": [\"$anna\"]}") $(of "$anna" 'k["state"], " ".join(k["actions"])')" \
        "{'left': 0} ('revoked', 'own export delete')"
    quietly --yes --delete-secret-and-public-key -- "$anna"; quietly --import "$out/anna.asc"
    check "a secret part that comes with a key is told of" \
        "$(ask 'a["keys"][0]["private"], a["keys"][0]["known"]' "$(look "$out/anna.key")")" "(True, True)"
    old="$(date -d '2 days' +%F)"; quietly --import "$out/anna.key"; words "one word"
    quietly --quick-set-expire -- "$anna" "$old"; printf 'key 1\nrevkey\ny\n0\n\ny\nsave\n' | \
        quietly --command-fd 0 --edit-key "$anna" > /dev/null
    quietly --export -- "$anna" > "$out/worse"
    quietly --yes --delete-secret-and-public-key -- "$anna"; quietly --import "$out/anna.key"
    before="$(quietly --list-keys --with-colons)"
    check "what a file changes on a key that is here is told of" \
        "$(ask '(lambda c: (c["lost"], round((c["ends"][0] - __import__("time").time()) / 86400), sorted(c)))(a["keys"][0]["changes"])' \
            "$(look "$out/worse")")" "(1, 2, ['ends', 'lost'])"
    check "and not done by looking" "$(quietly --list-keys --with-colons)" "$before"
    check "what changes nothing is not" "$(ask 'a["keys"][0]["changes"]' "$(look "$out/anna.asc")")" None
    check "a certificate says it takes back the key here" "$(ask 'a["keys"][0]["changes"]' "$(look "$out/anna.rev2")")" \
        "{'revoked': True}"
    quietly --import "$out/anna.rev2"
    check "but not twice" "$(ask 'a["keys"][0]["changes"]' "$(look "$out/anna.rev2")")" None
    elsewhere bash -c ". $(dirname "$0")/made_up_keys.sh; words 'one word'; new_key 'Eva <e@example.org>' 1y
        sed 's/^:--/--/' "\$GNUPGHOME"/openpgp-revocs.d/*.rev > /tmp/eva.rev"
    check "one for a key that is not here takes nothing back" "$(ask 'a["problem"]' "$(look /tmp/eva.rev)")" foreign
    # Dora says that Carl may take back her key, and he does.
    elsewhere bash -c ". $(dirname "$0")/made_up_keys.sh; words 'one word'; new_key 'Carl <carl@example.org>' 1y
        carl=\$(print_of carl@); quietly --export \$carl > /tmp/carl; new_key 'Dora <dora@example.org>' 1y
        printf 'addrevoker\\n%s\\ny\\nsave\\n' \$carl | quietly --command-fd 0 --edit-key dora@ > /dev/null
        quietly --export dora@ > /tmp/dora
        printf 'y\\n0\\n\\ny\\n' | gpg --no-tty --quiet --command-fd 0 --local-user \$carl --desig-revoke dora@ > /tmp/desig 2> /dev/null
        quietly --import /tmp/desig; quietly --export dora@ > /tmp/taken"
    quietly --import /tmp/carl /tmp/dora
    check "one who has taken back another's key is not taken back" \
        "$(ask '[(k["name"], k["state"], k["changes"]) for k in a["keys"]]' "$(look /tmp/taken)")" \
        "[('Dora', 'revoked', {'revoked': True})]"
    quietly --armor --export -- "$anna" > "$out/revoked"
    check "a key that was taken back is shown so" "$(ask 'a["keys"][0]["state"]' "$look$out/revoked\"}")" revoked
    echo "no key" > "$out/text"; mkfifo "$out/pipe"; truncate -s 11M "$out/large"
    for file in text pipe large nothing shut; do echo "$file $(ask 'a["problem"]' "$look$out/$file\"}")"
    done > "$HOME/problems"
    check "what is no file with keys is refused" "$(paste -sd, "$HOME/problems")" \
        "text keyless,pipe unread,large large,nothing unread,shut unread"
    check "the settings of gpg stay as they were" \
        "$(ls "$GNUPGHOME"/*.conf | xargs -n 1 basename | xargs) $(wc -l < "$GNUPGHOME/gpg-agent.conf")" \
        "dirmngr.conf gpg-agent.conf 1" ;;
server)
    ( . "$(dirname "$0")/made_up_keys.sh"; words "one word"; new_key "Cecilia <c@example.org>" 1y; new_key "Dan <d@example.org>" 1y
        rm -rf /tmp/others; mkdir /tmp/others; for one in $(prints | tr , ' ')
        do quietly --armor --export -- "$one" > "/tmp/others/$one.asc"; done
        quietly --armor --export-secret-keys -- "$(print_of d@)" > /tmp/others/secret )
    cp /tmp/others/*.asc "$server"
    c="$(grep -l . /tmp/others/*.asc | while read -r one; do gpg --show-keys "$one" 2> /dev/null | grep -q Cecilia && basename "$one" .asc; done)"
    d="$(ls /tmp/others | grep asc | grep -v "$c" | sed 's/.asc//')"
    new_key "Anna Lind <anna@example.org>" 2y; anna="$(print_of anna@)"
    find() { echo "{\"do\": \"find\", \"text\": \"$1\", \"server\": \"${2:-$address}\"}"; }
    check "a server that does not answer is told of" "$(ask 'a["problem"]' "$(find c@example.org)")" offline
    serve
    check "and asked again the next time" "$(ask 'a["problem"]' "$(find c@example.org)") $(told)" \
        "nothing index c@example.org"
    : > "$server/log"
    ask 'a' '{"do": "list"}' > /dev/null; act export "$anna" "\"path\": \"$HOME/out/a\"" > /dev/null
    for text in "" "c" "-c@example.org x" "0xABCDEF" "c@example.org\\nx"; do ask 'a' "$(find "$text")"
    done > "$HOME/unclear"
    check "what is no address and no fingerprint is not asked for" "$(sort -u "$HOME/unclear") $(told)" \
        "{'problem': 'unclear'} "
    check "nor anything asked of what is no server" \
        "$(ask 'a["problem"]' "$(find c@example.org "file:///etc")") $(ask 'a["problem"]' "$(find c@example.org "hkp://x --yes")")" \
            "server server"
    printf 'info:1:2\npub:%s:22:255:1::\nuid:Somebody else:1::\npub:%s:22:255:1::\npub:12345678:1:1:1::\npub:--yes:1:1:1::\n' \
        "$c" "$d" > "$server/index"
    before="$(prints)"
    check "found keys are shown as they are, not as the server says" \
        "$(ask 'sorted((k["name"], k["known"]) for k in a["keys"])' "$(find c@example.org)")" \
        "[('Cecilia', False), ('Dan', False)]"
    check "and are not taken in" "$(prints)" "$before"
    check "the server was asked for no more" "$(told)" "index c@example.org,get 0x$c,get 0x$d"
    spaced="$(sed 's/..../& /g' <<< "$c" | tr A-F a-f)"
    check "one is found by its fingerprint" "$(ask '[k["id"] for k in a["keys"]]' "$(find "$spaced")")" "['$c']"
    check "the one that is chosen is taken in, and no other" \
        "$(ask 'a' "$(find c@example.org)" "{\"do\": \"import\", \"ids\": [\"$c\"]}") $(prints)" \
        "{'left': 0} $(printf '%s\n' "$anna" "$c" | sort | paste -sd,)"
    cp "$server/$c.asc" "$server/$d.asc"
    check "another key than the one asked for is not shown" "$(ask 'a["problem"]' "$(find "$d")")" nameless
    cp /tmp/others/secret "$server/$d.asc"
    check "nor a secret one" "$(ask 'a["problem"]' "$(find "$d")")" nameless
    python3 - "$c" "$server/$d.asc" "/tmp/others/$d.asc" <<'PY'
# Leaves out the names of a key, as some servers do.
import base64, sys
text = open(sys.argv[3]).read().split("\n\n", 1)[1].split("\n=")[0]
data, kept, at, after = base64.b64decode(text), b"", 0, False
while at < len(data):
    tag, size = data[at] >> 2 & 15, data[at + 1]
    head = 2
    if data[at] & 3 == 1:
        size, head = int.from_bytes(data[at + 1:at + 3], "big"), 3
    if tag == 13 or tag == 2 and after:
        after = True
    else:
        after = False
        kept += data[at:at + head + size]
    at += head + size
open(sys.argv[2], "wb").write(kept)
PY
    check "nor one that the server gives without a name" "$(ask 'a["problem"]' "$(find "$d")")" nameless
    sed 's/^:--/--/' "$GNUPGHOME/openpgp-revocs.d/$anna.rev" > "$HOME/rev"
    state() { cat "$GNUPGHOME"/pubring.kbx "$GNUPGHOME"/trustdb.gpg | sha256sum; }
    before="$(state)"; cp "$HOME/rev" "$server/$d.asc"
    check "a certificate in place of the key is not taken in" \
        "$(ask 'a["problem"]' "$(find "$d")") $(of "$anna" 'k["state"]') $(state)" "nameless good $before"
    cat "$HOME/rev" "/tmp/others/$d.asc" > "$server/$d.asc"
    ask a "$(find "$d")" > /dev/null
    check "nor one before the key" "$(of "$anna" 'k["state"]') $(state)" "good $before"
    # A server that takes the question and never answers.
    python3 -c 'import socket, time
taken = socket.create_server(("127.0.0.1", 11372)); time.sleep(60)' & silent=$!
    sleep 0.5; echo "$(find c@example.org hkp://127.0.0.1:11372)" | python3 -I "$script" > /dev/null & running=$!
    asks() { cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ' | grep -o 'dirmngr --[a-z]* [^ ]*mgem-keys' | wc -l; }
    for _ in $(seq 60); do [ "$(asks)" = 1 ] && break; sleep 0.1; done; sleep 0.5
    check "a server that does not answer is waited for" "$(asks)" 1
    kill -TERM "$running"; wait "$running"
    check "and not after a stop" "$(asks)" 0
    kill "$silent"
    check "nothing that asked the server is still there" \
        "$(cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ' | grep -o 'dirmngr --[a-z]* [^ ]*mgem-keys' | wc -l)" 0
    ls "$XDG_RUNTIME_DIR" /tmp | grep mgem-keys
    quietly --import "/tmp/others/$d.asc"
    check "unless it is here already" "$(ask 'a["keys"][0]["known"]' "$(find "$d")")" True
    : > "$server/log"; words "one word"
    check "the key of another is not sent" "$(act send "$c" "\"server\": \"$address\"") $(told)" "impossible "
    check "one's own is" "$(act send "$anna" "\"server\": \"$address\"") $(told)" "done sent"
    check "and nothing else with it, nor a secret" \
        "$(gpg --show-keys --with-colons "$server/sent" 2> /dev/null | awk -F: '/^(pub|sec)/ { print $1 } /^uid/ { print $10 }' | paste -sd,) $(asked)" \
            "pub,Anna Lind <anna@example.org> 0"
    kill "$serving"; wait "$serving" 2> /dev/null; serving=
    check "what could not be sent is told of" "$(act send "$anna" "\"server\": \"$address\"")" offline
    # The person's own settings may have gpg look for keys by itself.
    # A server that did not answer is not asked again before that is forgotten.
    serve; gpgconf --kill dirmngr; : > "$server/log"
    printf 'auto-key-retrieve\nauto-key-locate keyserver,wkd\nkeyserver %s\n' "$address" > "$GNUPGHOME/gpg.conf"
    ( ask 'a' '{"do": "list"}'; act export "$anna" "\"path\": \"$HOME/out/b\""; act trust "$c"; act renew "$anna"
        ask 'a' "{\"do\": \"look\", \"path\": \"$HOME/out/b\"}" "{\"do\": \"import\", \"ids\": [\"$anna\"]}" ) > \
            /dev/null
    check "nothing else asks a server" "$(told)" ""
    # What would make gpg look by itself.
    elsewhere bash -c ". $(dirname "$0")/made_up_keys.sh; words 'one word'; new_key 'Eva <e@example.org>' 1y
        echo text | quietly --sign > /tmp/signed; echo text | quietly --include-key-block --sign > /tmp/block
        print_of e@ > /tmp/eva; gpg --export e@ > /tmp/eva.pub"
    by_itself() { # what gpg is asked to do, and with which bytes
        python3 -I -c '
import sys
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import gpg
gpg.Answer(sys.argv[3:], open(sys.argv[2], "rb").read())' "$(dirname "$script")" "$@"
    }
    cp /tmp/eva.pub "$server/$(cat /tmp/eva).asc"; : > "$server/log"
    by_itself /tmp/signed --keyserver "$address" --verify
    check "a signature does not make it fetch the key" "$(told) $(print_of e@)" " "
    echo "auto-key-import" >> "$GNUPGHOME/gpg.conf"
    by_itself /tmp/block --keyserver "$address" --verify
    check "nor take one in that comes with it" "$(told) $(print_of e@)" " "
    by_itself /tmp/signed --keyserver "$address" --trust-model always -r e@example.org --encrypt
    check "nor does a name of somebody" "$(told)" ""
    : > "$server/log"
    by_itself /tmp/signed --recv-keys -- "$(cat /tmp/eva)"
    check "and without a server that is named none is asked" "$(told) $(print_of e@)" " " ;;
delete)
    new_key "Anna Lind <anna@example.org>" 2y; anna="$(print_of anna@)"
    new_key "Anna Lind <anna@example.org>" 1y; both="$(prints)"; second="$(tr , '\n' <<< "$both" | grep -v "$anna")"
    new_key "Bo <bo@example.org>" 2y; bo="$(print_of bo@)"
    all="$(prints)"
    words cancel
    check "without its name no key is deleted" \
        "$(act delete "$bo" '"typed": ""') $(act delete "$bo" '"typed": "bo"') $(act delete "$bo" '"typed": "Anna Lind"') $(prints)" \
            "untyped untyped untyped $all"
    check "nor by a name or by a part of it" \
        "$(act delete "Bo" '"typed": "Bo"') $(act delete "$(subkey_of bo@)" '"typed": "Bo"') $(act delete "" '"typed": "Bo"') $(prints)" \
            "gone gone gone $all"
    check "of two with the same name the chosen one goes" \
        "$(act delete "$second" '"typed": " Anna  Lind "') $(prints) $(grips) $(asked)" \
        "done $(printf '%s\n' "$anna" "$bo" | sort | paste -sd,) 4 0"
    words "one word"; quietly --armor --export -- "$bo" > "$HOME/bo"
    quietly --yes --delete-secret-and-public-key -- "$bo"; quietly --import "$HOME/bo"
    check "so does one of another" "$(act delete "$bo" '"typed": "Bo"') $(prints) $(grips)" "done $anna 2"
    new_key $'E\u202evil <e@example.org>' 2y; evil="$(print_of e@)"
    check "one with an odd name goes by the end of its fingerprint" \
        "$(act delete "$evil" "\"typed\": \"${evil: -8}\"") $(prints)" "done $anna"
    new_key "Анна Иванова <i@example.org>" 2y; ivanova="$(print_of i@)"
    check "and so does any other" "$(act delete "$ivanova" "\"typed\": \"$(tr A-F a-f <<< "${ivanova: -8}")\"") $(prints)" \
        "done $anna"
    words "one word"; quietly --armor --export-secret-subkeys -- "$anna" > "$HOME/sub"
    chmod 500 "$GNUPGHOME/private-keys-v1.d"
    check "what could not be deleted is told of" "$(act delete "$anna" '"typed": "Anna Lind"') $(prints) $(grips)" \
        "kept $anna 2"
    chmod 700 "$GNUPGHOME/private-keys-v1.d"
    quietly --yes --delete-secret-and-public-key -- "$anna"; quietly --import "$HOME/sub"
    act own "$anna" > /dev/null
    check "a key without its first part goes with those that are here" \
        "$(of "$anna" 'k["secret"]') $(grips) $(act delete "$anna" '"typed": "Anna Lind"') $(prints) $(grips)" "part 1 done  0"
    new_key "Card <card@example.org>" 2y; card="$(print_of card@)"
    grip="$(quietly --with-colons --with-keygrip --list-keys "$card" | awk -F: '/^grp/ { print $10; exit }')"
    # What gpg-agent keeps of a key on a card.
    number="$(gpg-connect-agent "READKEY --format=ssh $grip" /bye | awk '/^D/ { print $3 }' | base64 -d | tail -c 32 | \
        od -An -tx1 | tr -d ' \n' | tr a-f A-F)" serial=D2760001240100000006123456780000
    printf 'Key: (shadowed-private-key (ecc (curve Ed25519)(flags eddsa)(q #40%s#)\n (shadowed t1-v1 (#%s# OPENPGP.1))))\n' \
        "$number" "$serial" > "$GNUPGHOME/private-keys-v1.d/$grip.key"; gpgconf --kill gpg-agent
    check "so does what is known of a card" \
        "$(of "$card" 'k["secret"]') $(act delete "$card" '"typed": "Card"') $(prints) $(grips)" "card done  0" ;;
borrowed)
    new_key "Anna Lind <anna@example.org>" 2y; anna="$(print_of anna@)"
    quietly --export -- "$anna" > /tmp/anna
    echo hello | quietly --trust-model always -r "$anna" --encrypt > "$HOME/letter"
    letter() { words "one word"; quietly --decrypt "$HOME/letter"; }
    # A key of SSH, whose public part anybody may have.
    echo enable-ssh-support >> "$GNUPGHOME/gpg-agent.conf"; words "one word"; gpg-connect-agent /bye > /dev/null 2>&1
    SSH_AUTH_SOCK="$(gpgconf --list-dirs agent-ssh-socket)"; export SSH_AUTH_SOCK
    ssh-keygen -q -t ed25519 -N "" -C me -f "$HOME/id"; ssh-add "$HOME/id" 2> /dev/null
    logins() { ssh-add -L | grep -c "$(cut -d' ' -f2 "$HOME/id.pub")"; }
    cp "$HOME/id.pub" /tmp/id.pub
    elsewhere bash -c ". $(dirname "$0")/made_up_keys.sh; words 'one word'
        for one in anna id.pub; do
            new_key \"\$one <\$one@example.org>\" 2y; m=\$(print_of \$one@); echo \$m > /tmp/\$one.id
            $(dirname "$0")/made_up_borrower.py \$m /tmp/\$one > /tmp/borrowed.\$one
            quietly --import /tmp/borrowed.\$one; quietly --export-secret-keys -- \$m > /tmp/borrowed.\$one.key
        done"
    for one in anna id.pub; do
        stranger="$(cat /tmp/$one.id)"
        for file in "borrowed.$one" "borrowed.$one.key"; do
            words "one word"; ask a "$(look "/tmp/$file")" "$(import "$stranger")" > /dev/null
            check "$file is no key of one's own" "$(of "$stranger" 'k["own"], " ".join(k["actions"])')" \
                "(False, 'own export delete')"
            check "whose the secret part is, is told before it is said to be" \
                "$(of "$stranger" 'k["shared"]') $(of "$anna" 'k["shared"]')" \
                "$([ "$one" = anna ] && echo "['$anna'] ['$stranger']" || echo "['ssh'] []")"
            check "and none of what one's own can do" "$(act password "$stranger") $(act send "$stranger" "\"server\": \"$address\"") $(asked)" \
                "impossible impossible 0"
            before="$(grips)"
            check "deleting it leaves all secret parts" \
                "$(ask 'a' "{\"do\": \"delete\", \"id\": \"$stranger\", \"typed\": \"${stranger: -8}\"}") $(($(grips) - before)) $(prints) $(logins) $(letter)" \
                "{'stays': True} 0 $anna 1 hello"
        done
        # The wrong answer was given to the question whose it is.
        ask a "$(look "/tmp/borrowed.$one.key")" "$(import "$stranger")" > /dev/null; act own "$stranger" > /dev/null
        check "even when it was said to be one's own, what else uses a part keeps it" \
            "$(of "$stranger" 'k["shared"]') $(act delete "$stranger" "\"typed\": \"${stranger: -8}\"") $(logins) $(letter)" \
            "['$([ "$one" = anna ] && echo "$anna" || echo ssh)'] done 1 hello"
    done
    check "one's own key is then what it was" "$(of "$anna" 'k["own"], k["secret"], k["shared"]')" "(True, 'here', [])"
    grip="$(quietly --with-colons --with-keygrip --list-keys "$anna" | awk -F: '/^grp/ { print $10; exit }')"
    gpg-connect-agent "KEYATTR $grip Use-for-ssh: yes" /bye > /dev/null
    check "a part of one's own that SSH uses is told of" "$(of "$anna" 'k["shared"]')" "['ssh']"
    before="$(grips)"
    check "and alone stays when the key goes" \
        "$(act delete "$anna" '"typed": "Anna Lind"') $(($(grips) - before)) $(prints) $(ssh-add -L | wc -l)" "done -1  2"
    if [ -x /usr/bin/gpgsm ]; then
        quietly --quick-generate-key -- "Mail <mail@example.org>" rsa2048 default 1y; mail="$(print_of mail@)"
        grip="$(quietly --with-colons --with-keygrip --list-keys "$mail" | awk -F: '/^grp/ { print $10; exit }')"
        printf 'Key-Type: rsa\nKey-Grip: %s\nName-DN: CN=Mail\nSerial: random\n' "$grip" | \
            gpgsm --batch --quiet --generate-key 2> /dev/null | gpgsm --batch --quiet --import 2> /dev/null
        check "so does one that a certificate for mail uses" \
            "$(of "$mail" 'k["shared"]') $(act delete "$mail" '"typed": "Mail"') $([ -e "$GNUPGHOME/private-keys-v1.d/$grip.key" ] && echo there)" \
            "['mail'] done there"
    else
        echo "SKIP a part that a certificate for mail uses: there is no gpgsm"
    fi ;;
settings)
    # What a line in the person's gpg.conf can do to what is read and written, all at once.
    ( . "$(dirname "$0")/made_up_keys.sh"; words "one word"; new_key "Bo <bo@example.org>" 1y; quietly --export > /tmp/bo )
    new_key "Anna Lind <anna@example.org>" 2y; anna="$(print_of anna@)"
    sed 's/^:--/--/' "$GNUPGHOME/openpgp-revocs.d/$anna.rev" > "$HOME/rev"
    quietly --no-default-keyring --keyring "$GNUPGHOME/more.kbx" --import /tmp/bo
    cat > "$GNUPGHOME/gpg.conf" <<CONF
log-file $HOME/log
output $HOME/out/all
export-filter drop-subkey=expired=0
verbose
list-options show-only-fpr-mbox
pinentry-mode loopback
CONF
    check "keys are read whatever gpg.conf says" "$(of "$anna" 'k["name"], k["uses"]')" \
        "('Anna Lind', ['sign', 'encrypt', 'certify'])"
    check "and what would change is told of" "$(ask 'a["keys"][0]["changes"]' "$(look "$HOME/rev")")" "{'revoked': True}"
    words "one word" "new word"
    check "a password is changed" "$(act password "$anna") $(asked)" "done 2"
    words "new word"
    check "and a backup saved where it was asked for" \
        "$(act backup "$anna" "\"path\": \"$HOME/out/a\"") $(ls "$HOME/out")" "done a"
    before="$(grips)"; chmod 400 "$GNUPGHOME/pubring.kbx"
    ask a '{"do": "make", "name": "Late", "address": "late@example.org"}' > /dev/null
    check "a key that cannot be made leaves nothing, nor a log" "$(grips) $(ls "$HOME/log" 2> /dev/null)" "$before "
    chmod 600 "$GNUPGHOME/pubring.kbx"
    names() { ask '",".join(sorted(k["name"] for k in a["keys"]))' '{"do": "list"}'; }
    check "another key ring counts only when it is named" "$(names)" "Anna Lind"
    for line in "keyring more.kbx" '  keyring  "more.kbx" ' "keyring ~/g/more.kbx" "primary-keyring $GNUPGHOME/more.kbx"; do
        echo "$line" > "$GNUPGHOME/gpg.conf"
        check "$line is kept" "$(names)" "Anna Lind,Bo"
    done
    printf '# keyring none\nno-default-keyring\nkeyring more.kbx\n' > "$GNUPGHOME/gpg.conf"
    check "so is the only one" "$(names)" Bo
    echo "keyring more.kbx" > "$GNUPGHOME/gpg.conf"; bo="$(print_of bo@)"
    check "a key in it can be deleted" "$(act delete "$bo" '"typed": "Bo"') $(names)" "done Anna Lind"
    # In the usual key ring and in the other, of which gpg shows both or one.
    twice() { quietly --no-options --import /tmp/bo; quietly --no-options --no-default-keyring \
        --keyring "$GNUPGHOME/more.kbx" --import /tmp/bo; }
    twice
    check "one that is in two of them goes from both" "$(act delete "$bo" '"typed": "Bo"') $(names)" "done Anna Lind"
    twice; printf 'no-default-keyring\nkeyring more.kbx\n' > "$GNUPGHOME/gpg.conf"
    check "and from the one that is used" "$(act delete "$bo" '"typed": "Bo"') $(names)" "done "
    rm "$GNUPGHOME/gpg.conf"
    check "but not from another" "$(names)" "Anna Lind,Bo"
    check "a gpg that ends without a word is not one without settings" "$(python3 -IB - "$(dirname "$0")/../qml/Mgem/Keys" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import gpg
gpg.run = lambda *_, **__: (2, b"")
try:
    print(gpg.places())
except gpg.Refused as why:
    print(why)
PY
    )" unlisted
    # A file for the version counts in place of the usual one.
    echo "keyring none.kbx" > "$GNUPGHOME/gpg.conf"; twice
    for version in 2 2.4; do
        printf 'no-default-keyring\nkeyring more.kbx\n' > "$GNUPGHOME/gpg.conf-$version"
        check "gpg.conf-$version is read as gpg does" "$(names) $(prints)" "Bo $bo"
        rm "$GNUPGHOME/gpg.conf-$version"
    done
    rm "$GNUPGHOME/gpg.conf"
    chmod 400 "$GNUPGHOME/pubring.kbx"
    check "a key that cannot be deleted is not said to be" \
        "$(act delete "$bo" '"typed": "Bo"') $(names)" "failed Anna Lind,Bo"
    check "nor one's own, whose secret part is gone" \
        "$(act delete "$anna" '"typed": "Anna Lind"') $(of "$anna" 'k["secret"]')" "remains none"
    chmod 600 "$GNUPGHOME/pubring.kbx"
    check "which goes when it can" "$(act delete "$anna" '"typed": "Anna Lind"') $(names)" "done Bo"
    # Where gpg makes its folder itself, it keeps the keys by another program than in an older one.
    gpgconf --kill all; agent="$(cat "$GNUPGHOME/gpg-agent.conf")"; unset GNUPGHOME
    ask a '{"do": "list"}' > /dev/null
    check "looking makes no folder" "$(ls -d "$HOME/.gnupg" 2> /dev/null)" ""
    ask a '{"do": "make", "name": "", "address": "x"}' > /dev/null
    check "nor does what is refused" "$(ls -d "$HOME/.gnupg" 2> /dev/null)" ""
    PINENTRY_USER_DATA=x ask a '{"do": "make", "name": "New", "address": "new@example.org"}' > /dev/null
    check "the folder is as gpg makes it" "$(cat "$HOME/.gnupg/common.conf") $(mode "$HOME/.gnupg")" "use-keyboxd 700"
    echo "$agent" > "$HOME/.gnupg/gpg-agent.conf"; gpgconf --kill gpg-agent
    ask a '{"do": "make", "name": "New", "address": "new@example.org"}' > /dev/null; new="$(print_of new@)"
    check "a key is made there" "$(of "$new" 'k["name"], k["own"], k["secret"]')" "('New', True, 'here')"
    check "and deleted" \
        "$(act delete "$new" '"typed": "New"') $(names) $(ls "$HOME/.gnupg/private-keys-v1.d" | wc -l) $(ls "$HOME/.gnupg/public-keys.d" | xargs)" \
        "done  0 pubring.db pubring.db.lock"
    gpgconf --kill all ;;
killed)
    new_key "Anna Lind <anna@example.org>" 2y; quietly --export-secret-keys > "$HOME/secret"
    # Begins to look at a file in the folder that gpg gets for it, and prints that. It ends when it is killed.
    begin() {
        python3 -I -B - "$(dirname "$script")" "$HOME/secret" > "$HOME/folder" 2>> "$HOME/begun" <<'PY' &
import sys, time
sys.path.insert(0, sys.argv[1])
import gpg
with gpg.elsewhere() as folder:
    gpg.Answer(["--import"], open(sys.argv[2], "rb").read(), home=folder)
    print(folder, flush=True)
    time.sleep(60)
PY
        looking=$!
        for _ in $(seq 100); do [ -s "$HOME/folder" ] && break; sleep 0.1; done
        folder="$(cat "$HOME/folder")"
    }
    kept() { ls "$folder/private-keys-v1.d" 2> /dev/null | wc -l; }
    # The list is made first, or grep would now and then find itself in it.
    agents() { local all; all="$(cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ')"; grep -o "gpg-agent --homedir $folder " <<< "$all" | wc -l; }
    begin; ask 1 '{"do": "list"}' > /dev/null
    check "a folder in use stays, with its gpg-agent" "$(kept) $(agents)" "2 1"
    kill -9 "$looking"; wait "$looking" 2> /dev/null
    check "killed outright, a script leaves its own" "$(kept) $(agents)" "2 1"
    mkdir "$HOME/theirs" "$XDG_RUNTIME_DIR/mgem-keys-of-mine" "$XDG_RUNTIME_DIR/other"; touch "$HOME/theirs/file"
    ln -s "$HOME/theirs" "$XDG_RUNTIME_DIR/mgem-keys-abcdefgh"; touch "$XDG_RUNTIME_DIR/mgem-keys-ijklmnop"
    ask 1 '{"do": "list"}' > /dev/null
    check "the next start clears it, and ends its gpg-agent" "$(kept) $(agents) $(ls -d "$folder" 2> /dev/null)" "0 0 "
    check "what no script has made stays" "$(ls "$XDG_RUNTIME_DIR" | grep -e mgem -e other | paste -sd ' ') $(
        ls "$HOME/theirs")" "mgem-keys-abcdefgh mgem-keys-ijklmnop mgem-keys-of-mine other file"
    rm "$XDG_RUNTIME_DIR"/mgem-keys-{abcdefgh,ijklmnop}; rmdir "$XDG_RUNTIME_DIR"/{mgem-keys-of-mine,other}
    begin; kill -9 "$looking"; wait "$looking" 2> /dev/null
    echo '{"do": "list"}' | python3 -I "$(dirname "$script")/ssh.py" > /dev/null
    check "the script for SSH keys does that too" "$(kept) $(agents) $(ls -d "$folder" 2> /dev/null)" "0 0 "
    check "without a folder in memory no file is looked at" \
        "$(XDG_RUNTIME_DIR= ask 'a["problem"]' "{\"do\": \"look\", \"path\": \"$HOME/secret\"}")" placeless
    check "nothing is left beside the scripts" "$(find "$(dirname "$script")" -name __pycache__)" "" ;;
limits)
    new_key "Anna Lind <anna@example.org>" 2y; new_key "Bo <bo@example.org>" 2y; bo="$(print_of bo@)"
    new_key "Cecilia <c@example.org>" 1y 10
    # The parts of a key are renewed in two steps, and the agent forgets the password between them.
    quietly --quick-set-expire -- "$bo" 20d "$(subkey_of bo@)"; quietly --quick-set-expire -- "$bo" 20d
    printf 'default-cache-ttl 0\nmax-cache-ttl 0\n' >> "$GNUPGHOME/gpg-agent.conf"
    words "one word" cancel
    check "a key of which not all is renewed is told of" "$(act renew "$bo") $(days "$bo")" "partly 730 20"
    sed -i /ttl/d "$GNUPGHOME/gpg-agent.conf"; words "one word"
    quietly --export > "$HOME/all"; quietly --export -- anna@ > "$HOME/one"
    # A signature of somebody else on a key at the server.
    anna="$(print_of anna@)"; quietly --local-user "$anna" --quick-sign-key -- "$bo" > /dev/null
    quietly --export -- "$bo" > "$server/$bo.asc"; quietly --yes --delete-secret-and-public-key -- "$bo"
    ask a "{\"do\": \"find\", \"text\": \"$bo\", \"server\": \"$address\"}" > /dev/null
    serve
    ask a "{\"do\": \"find\", \"text\": \"$bo\", \"server\": \"$address\"}" "$(import "$bo")" > /dev/null
    check "a key from a server comes without what others have put on it" \
        "$(quietly --with-colons --list-sigs -- "$bo" | grep '^sig' | grep -vc "${bo: -16}")" 0
    printf 'info:1:2\npub:%s:22:255:1::\npub:%s:22:255:1::\n' "$bo" "$anna" > "$server/index"; : > "$server/log"
    python3 -I - "$(dirname "$script")" "$HOME" "$address" "$bo" > "$HOME/limits" 2>&1 <<'PY'
# Each limit made small, or one of two guards taken away.
import sys, time
sys.dont_write_bytecode = True
sys.path.insert(0, sys.argv[1])
import gpg, keeping
home, address, bo = sys.argv[2:]
def problem(name, function, *given):
    before = time.monotonic()
    try:
        answer = function(*given)
    except keeping.Refused as refused:
        answer = refused
    print(name, answer, time.monotonic() - before < 3)
gpg.MOST_KEYS = 2
problem("keys", gpg.look, home + "/all")
gpg.MOST_FOUND = 1
problem("found", lambda: gpg.find("bo@example.org", address)["more"])
answer = gpg.Answer
class Other(answer):
    """A gpg that hands out another key than the one it was asked for."""
    def __init__(self, words, *given, **more):
        super().__init__(words, *given, **more)
        if "--recv-keys" in words:
            self.output = open(home + "/one", "rb").read()
gpg.Answer = Other
problem("other", gpg.find, bo, address)
class Silent(answer):
    """A gpg that does not hand out the keys that are here."""
    def __init__(self, words, *given, **more):
        super().__init__(words, *given, **more)
        if "--export" in words:
            self.output = b""
gpg.Answer = Silent
problem("compared", gpg.look, home + "/one")
gpg.Answer = answer
run = gpg.run
gpg.run = lambda words, *more: (2, b"") if "agent" in words[0] else run(words, *more)
problem("agent", gpg.forget, ["A" * 40])
gpg.run = run
problem("time", lambda: keeping.run(["/usr/bin/sleep", "5"], patience=0.3))
keeping.MOST_ANSWER = 100000
problem("answer", keeping.run, ["/usr/bin/yes"])
keeping.vacant = lambda *_: None
with open(home + "/there", "w") as file:
    file.write("mine")
problem("place", keeping.save, home + "/there", b"new", False)
print(open(home + "/there").read())
PY
    check "limits hold" "$(paste -sd, "$HOME/limits") $(told)" \
        "keys many True,found True True,other nameless True,compared unlisted True,agent failed True,time slow True,answer large True,place exists True,mine $(
        )index bo@example.org,get 0x$bo,get 0x$bo" ;;
esac
exit "$failed"
