#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how a person's own SSH keys are read and changed by the script for them. The parts:
#   own_ssh_keys.sh list     what is told of keys, of odd files too
#   own_ssh_keys.sh folders  keys in folders below ~/.ssh, and public parts in other files than beside their key
#   own_ssh_keys.sh change   making keys, and their password
#   own_ssh_keys.sh secrets  where passwords are to be seen, and what is made of a tool that does not get them
#   own_ssh_keys.sh files    what is written to files
#   own_ssh_keys.sh agent    ssh-agent
#   own_ssh_keys.sh delete   deleting
#   own_ssh_keys.sh guards   places and names that are refused, what is remembered of a file, and what a kill leaves
#   own_ssh_keys.sh settings the computers in the settings of SSH, what is typed for one, and rights
#   own_ssh_keys.sh rename   a new name for the files of a key
#   own_ssh_keys.sh take     what is read from files and taken in, in "dev session", as it needs the sandbox
# The others run in "dev run". All of it happens in a home folder that is made for it.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
. "$(dirname "$0")/made_up_keys.sh"
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
scripts="$(realpath "$(dirname "$0")/../qml/Mgem")"
script="$scripts/Keys/ssh.py"
S="$HOME/.ssh" out="$HOME/out"
# Asks for something, one request to a word, and prints what an expression makes of the last answer, "a".
ask() { # expression, requests
    local expression="$1"; shift
    printf '%s\n' "$@" | timeout 60 python3 -I -X utf8 "$script" 2> "$HOME/errors" | tail -n 1 | python3 -c '
import json, sys
a = json.loads(sys.stdin.read())
print(eval(sys.argv[1]))' "$expression"
    grep -v '^$' "$HOME/errors"
}
# Prints what an expression makes of the key "k" in a file.
of() { # file, expression
    ask "next((($2) for k in a[\"keys\"] if k[\"file\"] == \"$1\"), \"none\")" '{"do": "list"}'
}
# Does something with the key in a file and prints the problem, or "done".
act() { # what, file, more of the request
    ask 'a.get("problem", "done")' "{\"do\": \"$1\", \"id\": \"$(of "$2" 'k["id"]')\"${3:+, $3}}"
}
make() { ask 'a.get("problem", "done")' "{\"do\": \"make\", \"name\": \"$1\"}"; }
opens() { ssh-keygen -y -P "$2" -f "$S/$1" > /dev/null 2>&1 && echo open || echo shut; } # file, password
print_in() { ssh-keygen -l -f "$1" | cut -d' ' -f2; }
there() { ls -A "$S" 2> /dev/null | paste -sd ' '; }
sum() { md5sum < "$S/$1"; }
sums() { (cd "$S" && cat $1 2> /dev/null | md5sum); }
# Begins with an empty folder.
afresh() { rm -r "${S:?}"; mkdir -m 700 "$S"; }
leftovers() {
    find "$S" "$XDG_RUNTIME_DIR" \( -name 'mgem-keys-*' -o -name '.mgem-*' \) 2> /dev/null | wc -l
}
# Takes a copy of the scripts, which start $HOME/ssh-keygen and $HOME/ssh-add in place of the real ones.
stand_in() {
    copy="$HOME/copy"; mkdir "$copy"; cp -r "$scripts/Keys" "$scripts/Files" "$copy"; script="$copy/Keys/ssh.py"
    printf '#!/usr/bin/bash\nexec "/usr/bin/${0##*/}" "$@"\n' | tee "$HOME/ssh-keygen" > "$HOME/ssh-add"
    chmod +x "$HOME/ssh-keygen" "$HOME/ssh-add"
    sed -i "s|^KEYGEN = .*|KEYGEN = \"$HOME/ssh-keygen\"|" "$copy/Keys/sshkey.py"
    sed -i "s|^ADD = .*|ADD = \"$HOME/ssh-add\"|" "$copy/Keys/ssh.py"
}
# The number of the script that is running.
at_work() {
    for process in /proc/[0-9]*; do
        [ "$(tr '\0' ' ' < "$process/cmdline" 2> /dev/null)" = "python3 -I $script " ] && echo "${process#/proc/}"
    done
}
# Deletes the key in a file, by the end of its fingerprint or another word, and prints where it still is.
stays() { # file, word
    ask 'a.get("problem", a.get("stays"))' \
        "{\"do\": \"delete\", \"id\": \"$(of "$1" 'k["id"]')\", \"typed\": \"$2\"}"
}
words "one word"
# Runs Python with the script at hand as the module "ssh", for what cannot be asked of it from outside.
inside() {
    python3 -B -I - "$scripts" "$@" 2>&1 <<PY
import os, sys
sys.path[:0] = [sys.argv[1] + "/Keys", sys.argv[1] + "/Files"]
import keeping, ssh
$(cat)
PY
}
# While the next password is asked for, the folder "work" becomes a link to one elsewhere with the same in it.
swapped_meanwhile() {
    mkdir -p "$S/work"; rm -rf "$HOME/else" "$S/work-was"; cp -r "$S/work" "$HOME/else"
    echo "mv '$S/work' '$S/work-was' && ln -s '$HOME/else' '$S/work'" > "$HOME/meanwhile"
}

case "$1" in
list)
    check "without a folder there are no keys, and none is made" \
        "$(ask 'a["keys"]' '{"do": "list"}') $(ls -A "$HOME" | grep -c ssh)" "[] 0"
    new_ssh_key id_ed25519 anna@laptop
    check "a key is told of" \
        "$(of id_ed25519 'k["kind"], k["name"], k["make"], k["secret"], k["own"], k["state"], k["locked"], k["ends"], k["loaded"], k["typed"]')" \
        "('ssh', 'anna@laptop', 'Ed25519', 'here', True, 'good', True, None, None, 'anna@laptop')"
    check "with its fingerprint" "$(of id_ed25519 'k["fingerprint"]')" "$(print_in "$S/id_ed25519.pub")"
    check "and what can be done with it" "$(of id_ed25519 '" ".join(k["actions"])')" \
        "put use rename copy export password remake backup delete"
    check "nothing odd is said of it" "$(of id_ed25519 'any(k[what] for what in ("weak", "exposed", "linked",
        "mismatched", "certificate", "admitted", "hosts", "shared"))' | xargs)" False
    new_ssh_key open Open ""
    check "one without a password is" "$(of open 'k["locked"], k["name"]')" "(False, 'Open')"
    rm "$S/open.pub"
    check "its name is known without the public file" "$(of open 'k["name"], k["secret"]')" "('Open', 'here')"
    new_ssh_key alone Alone; mv "$S/alone.pub" "$HOME/alone.pub"; new_ssh_key open2 Two
    check "that of a locked one is its file's" "$(of alone 'k["name"], len(k["fingerprint"])')" "('alone', 50)"
    new_ssh_key theirs Theirs; rm "$S/theirs"
    check "a public file alone is no key of one's own" \
        "$(of theirs.pub 'k["secret"], k["own"], " ".join(k["actions"])')" "('none', False, 'copy export delete')"
    new_ssh_key short Short "" -t rsa -b 1024; new_ssh_key long Long "" -t rsa -b 3072
    check "a short RSA key is weak" "$(of short 'k["make"], k["weak"]') $(of long 'k["make"], k["weak"]')" \
        "('RSA 1024', True) ('RSA 3072', False)"
    echo "ssh-dss AAAAB3NzaC1kc3MAAACBAOeB1/aaaaaaaaaaaaaaaaaaaaaa old" > "$S/dsa.pub"
    check "so is DSA" "$(of dsa.pub 'k["make"], k["weak"], k["name"]')" "('DSA', True, 'old')"
    printf -- '-----BEGIN DSA PRIVATE KEY-----\nAAAA\n-----END DSA PRIVATE KEY-----\n' > "$S/dsa"
    check "and a secret one is told of and left alone" "$(of dsa 'k["make"], k["weak"], k["state"], k["actions"]')" \
        "('DSA', True, 'unusable', ['close'])"
    new_ssh_key old Old "one word" -t rsa -b 2048 -m PEM
    check "one of the old form does not say which it is before it is opened" \
        "$(of old 'k["fingerprint"], k["locked"], k["name"], " ".join(k["actions"])')" \
        "('', True, 'old', 'use rename password remake backup delete')"
    check "and the file beside it is told of by itself" \
        "$(of old.pub 'k["secret"], k["own"], k["name"], k["make"]')" "('unsure', False, 'Old', 'RSA 2048')"
    rm "$S/old.pub"
    cat "$S/open" "$S/short" > "$S/both"; cat "$S/short" "$S/open" > "$S/both2"
    { cat "$S/open"; ssh-keygen -y -f "$S/open"; } > "$S/more"; { cat "$S/open"; echo; } > "$S/spaced"
    chmod 600 "$S"/{both,both2,more,spaced}
    check "a file with more than one key is told of, and not to be changed" "$(for file in both both2 more spaced; do
        of $file 'k["crowded"], {"password", "backup", "delete"} & {*k["actions"]} != set()'; done | xargs)" \
        "(True, False) (True, False) (True, False) (False, True)"
    rm "$S"/{both,both2,more,spaced}
    new_ssh_key one One; new_ssh_key two Two; cp "$S/two.pub" "$S/one.pub"
    check "a public file of another key is told" "$(of one 'k["mismatched"], k["name"]') $(of one 'k["fingerprint"]')" \
        "(True, 'one') $(ssh-keygen -y -P "one word" -f "$S/one" | ssh-keygen -l -f - | cut -d' ' -f2)"
    check "and is told with its own key" "$(of one.pub 1) $(of two 'k["also"]')" "none ['one.pub']"
    chmod 644 "$S/two"
    check "a file that others can read is told, and still read" "$(of two 'k["exposed"], k["locked"], k["make"]')" \
        "(True, True, 'Ed25519')"
    ln -s two "$S/link"; ln -s /nowhere "$S/dangling"; ln -s . "$S/loop"
    check "a link is told, and is no second copy" "$(of link 'k["linked"], k["shared"]') $(
        of two 'k["shared"], k["links"]')" "(True, []) ([], ['link'])"
    cp "$S/two" "$S/copy"; check "a copy is one" "$(of two 'len(k["shared"])')" 1; rm "$S/copy"
    mkfifo "$S/pipe" "$S/pipe.pub"; mkdir "$S/folder.pub"; head -c 20000000 /dev/zero > "$S/large.pub"
    printf 'Host x\n# -----BEGIN OPENSSH PRIVATE KEY-----\n' > "$S/config"
    check "what is no key is not one" "$(for file in pipe pipe.pub folder.pub large.pub config dangling loop; do
        of $file 1; done | sort -u)" none
    printf -- '-----BEGIN OPENSSH PRIVATE KEY-----\nAAAA\n-----END OPENSSH PRIVATE KEY-----\n' > "$S/broken"
    check "a broken one cannot be used" "$(of broken 'k["state"], k["secret"], k["actions"]')" \
        "('unusable', 'unread', ['close'])"
    echo "not a key" > "$S/theirs"
    check "nor one whose secret file is something else" "$(of theirs.pub 'k["state"], " ".join(k["actions"])')" \
        "('unusable', 'copy export')"
    ssh-keygen -q -t ed25519 -N "" -f "$HOME/unseen"
    printf 'ssh-ed25519 %s Evil\033]0;x\007\u202e <b>%%1\n' "$(cut -d' ' -f2 "$HOME/unseen.pub")" > "$S/evil.pub"
    check "letters that cannot be seen are left out of a name" "$(of evil.pub 'k["name"]')" "Evil]0;x <b>%1"
    check "and out of what is copied" \
        "$(ask 'a["text"].split(" ", 2)[2]' "{\"do\": \"copy\", \"id\": \"$(of evil.pub 'k["id"]')\"}")" "Evil]0;x <b>%1"
    cp "$S/open" "$S/$(printf 'a\nb \377')"; cp "$S/open" "$S/-rf \$(x)"
    check "an odd file name is only a name" "$(of '-rf $(x)' 'k["name"], k["locked"]')" "('Open', False)"
    check "also one that is no text" "$(ask 'sum(k["id"].endswith("a%0Ab%20%FF") for k in a["keys"])' '{"do": "list"}')" 1
    # Security keys and certificates.
    ssh-keygen -q -t ed25519 -N "" -C issuer -f "$HOME/issuer"
    ssh-keygen -q -s "$HOME/issuer" -I me "$S/id_ed25519.pub"
    check "a certificate is shown and left alone" \
        "$(of id_ed25519-cert.pub 'k["certificate"], k["make"], "ends" in k, " ".join(k["actions"])')" \
        "(True, 'Ed25519', False, 'copy export')"
    python3 - "$S/hard" <<'PY'
import base64, os, sys
def text(*parts): return b"".join(len(part).to_bytes(4) + part for part in parts)
kind = b"sk-ssh-ed25519@openssh.com"
public = text(kind, os.urandom(32), b"ssh:")
secret = b"abcdabcd" + public + b"\1" + text(b"handle", b"", b"token")
secret += bytes(range(1, 1 + -len(secret) % 8))
whole = b"openssh-key-v1\0" + text(b"none", b"none", b"") + (1).to_bytes(4) + text(public, secret)
lines = base64.encodebytes(whole).decode()
with open(sys.argv[1], "w") as file:
    file.write("-----BEGIN OPENSSH PRIVATE KEY-----\n" + lines + "-----END OPENSSH PRIVATE KEY-----\n")
os.chmod(sys.argv[1], 0o600)
with open(sys.argv[1] + ".pub", "w") as file:
    file.write(f"{kind.decode()} {base64.b64encode(public).decode()} token\n")
PY
    check "so is a security key" "$(of hard 'k["secret"], k["make"], " ".join(k["actions"])')" \
        "('card', 'Ed25519', 'copy export')"
    # Where keys are used.
    mkdir "$S/more"
    printf '%s\n' 'IdentityFile ~/.ssh/alone' 'Host work *.example.org' ' IdentityFile "~/.ssh/id_ed25519"' \
        ' identityfile=%d/.ssh/two.pub' "Match exec \"touch $HOME/ran\"" ' IdentityFile ~/.ssh/one' \
        ' IdentityFile ~/.ssh/%h' ' IdentityFile "' 'Include more/*' > "$S/config"
    printf 'Host git\n IdentityFile ~/.ssh/id_ed25519\nInclude config\n' > "$S/more/a"
    { echo "# $(cat "$S/two.pub")"; echo "from=\"x y\" $(cat "$S/id_ed25519.pub")"; } > "$S/authorized_keys"
    check "the hosts that a key is for are told" "$(for file in id_ed25519 alone two; do
        of $file 'k["hosts"], k["admitted"]'; done | paste -sd ' ')" \
        "(['work *.example.org', 'git'], True) (['*'], False) (['work *.example.org'], False)"
    { echo "$(cat "$S/one.pub") $(cut -d' ' -f2 "$S/theirs.pub")"; echo "cert-authority $(cat "$HOME/alone.pub")"
        echo "from=\"cert-authority\" $(cat "$S/open2.pub")"; } > "$S/authorized_keys"
    check "a key in a comment, or that signs others, does not log in" "$(for file in two theirs.pub alone open2; do
        of $file 'k["admitted"]'; done | xargs)" "True False False True"
    check "no program in the settings is started" "$(of one 'k["hosts"][0][:10]') $(ls "$HOME/ran" 2> /dev/null)" \
        "Match exec "
    { printf 'IdentityFile x'; head -c 300000 /dev/zero | tr '\0' ' '; printf 'y\nIdentityFile = "~/.ssh/two" \n'
        } > "$S/config"
    check "a long line in the settings takes no time" \
        "$(printf '{"do": "list"}\n' | timeout 10 python3 -I "$script" | grep -c '"hosts": \["\*"\]')" 1
    chmod 000 "$S"; check "a folder that cannot be read is told" "$(ask 'a["problem"]' '{"do": "list"}')" unlisted
    chmod 700 "$S" ;;
folders)
    rows() { ask '" ".join(sorted(k["file"] + ":" + k["secret"] for k in a["keys"]))' '{"do": "list"}'; }
    new_ssh_key k Kim; id="$(of k 'k["id"]')"
    act export k "\"path\": \"$S/Kim.pub\"" > /dev/null
    check "a public part saved under another name is no key of its own" "$(rows)" "k:here"
    check "it is told with the whole key, which keeps its id" \
        "$(of k 'k["also"]') $([ "$(of k 'k["id"]')" = "$id" ] && echo same)" "['Kim.pub'] same"
    mkdir "$S/keys"; mv "$S/k" "$S/keys/work"; rm "$S/k.pub"
    check "nor is one beside a key in a folder below" "$(rows)" "keys/work:here"
    check "with the name from the public part" "$(of keys/work 'k["name"], k["also"]')" "('Kim', ['Kim.pub'])"
    printf 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOther other\n' >> "$S/Kim.pub"
    check "a file with more keys than that one stays in the list" "$(rows)" "Kim.pub:none keys/work:here"
    afresh; mkdir -p "$S/keys/b/c/d" "$HOME/else"
    new_ssh_key k Kim; cp "$S/k" "$S/keys/b/c/third"; cp "$S/k" "$S/keys/b/c/d/deep"; mv "$S/k" "$S/keys/work"
    mv "$S/k.pub" "$S/keys/work.pub"; new_ssh_key o Other; mv "$S/o" "$S/o.pub" "$HOME/else/"
    ln -s "$HOME/else" "$S/linked"; ln -s .. "$S/keys/up"
    check "keys in folders are listed, not too deep and through no link to a folder" "$(rows)" \
        "keys/b/c/third:here keys/work:here"
    check "each with its path" "$(of keys/work 'k["id"].rpartition("/")[2], k["typed"], k["actions"][-1]')" \
        "('keys%2Fwork', 'Kim', 'delete')"
    check "an id that leads elsewhere means nothing" "$(for id in "x/..%2Felse%2Fo" "x/linked%2Fo" "x/$HOME/else/o"; do
        ask 'a["problem"]' "{\"do\": \"delete\", \"id\": \"$id\", \"typed\": \"Other\"}"; done | xargs) $(
        ls "$HOME/else" | xargs)" "gone gone gone o o.pub"
    rm -r "$S/keys/b"
    check "ssh does not find such a key by itself" "$(of keys/work 'k["setting"]')" "IdentityFile ~/.ssh/keys/work"
    printf 'IdentityFile ~/.ssh/keys/work\n' > "$S/config"
    check "unless the settings name it" "$(of keys/work 'k["setting"], k["hosts"]')" "('', ['*'])"
    rm "$S/config"; eval "$(ssh-agent)" > /dev/null; words "one word"; act load keys/work > /dev/null
    check "or the agent has it" "$(of keys/work 'k["setting"], k["loaded"]')" "('', True)"
    kill "$SSH_AGENT_PID"; unset SSH_AGENT_PID SSH_AUTH_SOCK
    new_ssh_key id_ed25519 Usual; mkdir "$S/my keys"; cp "$S/keys/work" "$S/my keys/100%"
    check "a usual name in ~/.ssh is found, and odd names are written so that ssh reads them" \
        "$(of id_ed25519 'k["setting"]')|$(of "my keys/100%" 'k["setting"]')" \
        '|IdentityFile "~/.ssh/my keys/100%%"'
    rm -r "$S/my keys"
    words "one word" "two words"
    check "the password of one in a folder is changed there" \
        "$(act password keys/work) $(opens keys/work "two words")" "done open"
    words "new word"
    check "a new key is put beside the old one" \
        "$(act remake keys/work) $(ls "$S/keys" | grep -c '^id_ed25519.*pub') $(ls "$S" | grep -c Kim)" "done 1 0"
    words "two words"
    check "and nothing in that folder is written over" \
        "$(act backup keys/work "\"path\": \"$S/keys/work.pub\", \"replace\": true")" occupied
    check "it is deleted there" "$(ask 'a.get("problem", "done")' \
        "{\"do\": \"delete\", \"id\": \"$(of keys/work 'k["id"]')\", \"typed\": \"$(of keys/work 'k["end"]')\"}") $(
        ls "$S/keys/work" "$S/keys/work.pub" 2> /dev/null)" "done "
    # One key alone in a folder, with no public file, that the settings name beside a file that is not there.
    afresh; mkdir "$S/keys"; new_ssh_key k Kim; mv "$S/k" "$S/keys/work"; rm "$S/k.pub"
    printf '%s\n' 'Host work' ' IdentityFile ~/.ssh/keys/work' 'Host old' ' IdentityFile ~/.ssh/keys/gone' > "$S/config"
    check "such a key is listed, alone" "$(rows)" "keys/work:here"
    check "as one's own, with the host that it is for and nothing to add to the settings" \
        "$(of keys/work 'k["own"], k["name"], k["hosts"], k["setting"], len(k["fingerprint"])')" \
        "(True, 'keys/work', ['work'], '', 50)"
    rm "$S/config"
    # A folder that becomes a link while ssh-agent is being asked.
    stand_in; mkdir "$S/swap"; new_ssh_key s Swap ""; mv "$S/s" "$S/s.pub" "$S/swap/"; cp -r "$S/swap" "$HOME/else/swap"
    eval "$(ssh-agent)" > /dev/null; ssh-add -q "$S/swap/s"
    cat > "$HOME/ssh-add" <<SWAP
#!/usr/bin/bash
[ "\$1" = -L ] || { mv "$S/swap" "$S/swapped"; ln -s "$HOME/else/swap" "$S/swap"; }
exec /usr/bin/ssh-add "\$@"
SWAP
    check "nothing is deleted through a folder that has become a link" \
        "$(stays swap/s Swap) $(ls "$HOME/else/swap" | xargs)" "changed s s.pub" ;;
change)
    check "a key is made" "$(make anna@laptop) $(there)" "done id_ed25519 id_ed25519.pub"
    check "for the person alone, with the password" \
        "$(stat -c %a "$S" "$S/id_ed25519" | xargs) $(opens id_ed25519 "") $(opens id_ed25519 "one word")" \
        "700 600 shut open"
    check "the files belong together" "$(cat "$S/id_ed25519.pub")" \
        "$(ssh-keygen -y -P "one word" -f "$S/id_ed25519")"
    before="$(sums '*')"
    check "a second one gets files of its own" "$(make "Anna på jobbet") $(there)" \
        "done id_ed25519 id_ed25519.pub id_ed25519_anna_pa_jobbet id_ed25519_anna_pa_jobbet.pub"
    check "so does a third with that name" "$(make "Anna på jobbet") $(there | wc -w)" "done 6"
    check "and nothing that was there is touched" "$(cat "$S/id_ed25519" "$S/id_ed25519.pub" | md5sum)" "$before"
    afresh; touch "$S/id_ed25519.pub"; ln -s /nowhere "$S/id_ed25519_x"
    check "a name that anything has is not used" "$(make x) $(there)" \
        "done id_ed25519.pub id_ed25519_x id_ed25519_x_2 id_ed25519_x_2.pub"
    afresh; words cancel
    check "without a password no key is made" "$(make x) $(there)" "cancelled "
    words terminal; check "nor without a window for it" "$(make x) $(there)" "prompt "
    mv "$HOME/pinentry" "$HOME/p"; check "or without pinentry" "$(make x) $(there)" "prompt "
    mv "$HOME/p" "$HOME/pinentry"
    words "" "one word"; check "an empty one is asked for again" \
        "$(make x) $(asked) $(opens id_ed25519 "one word")" "done 2 open"
    afresh; words "$(printf 'x%.0s' $(seq 1001))" "one word"
    check "so is one that ssh-keygen would cut" "$(make x) $(asked)" "done 2"
    afresh; words "ö %25 \"\$(x)\" \\"
    check "a password can have any letters" "$(make x) $(opens id_ed25519 "ö %25 \"\$(x)\" \\")" "done open"
    check "a name has to be one" "$(for name in "" " " 'a\nb' 'a\u202eb' "$(printf 'x%.0s' $(seq 101))"; do
        make "$name"; done | sort -u)" label
    afresh; words "one word"; make "-f /tmp/x" > /dev/null
    check "one that looks like an option is a name" "$(cut -d' ' -f3- "$S/id_ed25519.pub")" "-f /tmp/x"
    # The password.
    afresh; new_ssh_key k Kim; before="$(sum k)" print="$(print_in "$S/k.pub")"
    words wrong; check "a wrong password changes nothing" "$(act password k) $(asked) $(sum k)" "wrong 3 $before"
    words cancel; check "nor does none" "$(act password k) $(sum k)" "cancelled $before"
    words "one word" cancel
    check "nor one that is given up at the new one" "$(act password k) $(asked) $(sum k)" "cancelled 2 $before"
    words wrong "one word" "two words"
    check "it is changed, and the key stays the same" "$(act password k) $(opens k "") $(opens k "one word") $(
        opens k "two words") $(print_in "$S/k") $(stat -c %a "$S/k")" "done shut shut open $print 600"
    check "its name too" "$(ssh-keygen -y -P "two words" -f "$S/k" | cut -d' ' -f3)" Kim
    new_ssh_key o Open ""; chmod 644 "$S/o"; words "two words"
    check "one without gets one, and is closed to others" "$(act password o) $(asked) $(opens o "") $(
        opens o "two words") $(stat -c %a "$S/o")" "done 1 shut open 600"
    new_ssh_key old Old "one word" -t rsa -b 2048 -m PEM; words "one word" "two words"
    check "one of the old form gets the new one" "$(act password old) $(head -n 1 "$S/old") $(opens old "two words")" \
        "done -----BEGIN OPENSSH PRIVATE KEY----- open"
    new_ssh_key wrong Wrong "one word" -t rsa -b 2048 -m PEM; cp "$S/k.pub" "$S/wrong.pub"
    words "one word" "two words"
    check "then it says which it is, whatever lies beside it" \
        "$(act password wrong) $(of wrong 'k["mismatched"], len(k["fingerprint"])')" "done (True, 50)"
    new_ssh_key pem Pem "" -t rsa -b 2048 -m PEM; cat "$S/k" "$S/o" > "$S/both"; cat "$S/pem" "$S/k" > "$S/both2"
    { cat "$S/k"; cat "$S/k.pub"; } > "$S/more"; chmod 600 "$S"/{both,both2,more}
    before="$(sums 'both both2 more')"; words "two words" "new word"
    check "a file with more than one key is left as it is" "$(for file in both both2 more; do
        act password $file; done | xargs) $(asked) $(sums 'both both2 more')" "crowded crowded crowded 0 $before"
    rm "$S"/{both,both2,more}
    mkdir "$HOME/else"; new_ssh_key l Linked; mv "$S/l" "$HOME/else/l"; ln -s "$HOME/else/l" "$S/l"
    words "one word" "two words"
    check "a link stays one, and the file it leads to is changed" \
        "$(act password l) $([ -L "$S/l" ] && echo link) $(opens l "two words")" "done link open"
    new_ssh_key gone Gone; id="$(of gone 'k["id"]')"; new_ssh_key other Other
    mv "$S/other" "$S/gone"; mv "$S/other.pub" "$S/gone.pub"
    check "a key that is another one by now is not meant" \
        "$(ask 'a["problem"]' "{\"do\": \"password\", \"id\": \"$id\"}")" gone
    check "nor is a path" "$(ask 'a["problem"]' '{"do": "delete", "id": "/..%2Felse%2Fl", "typed": "l"}')" gone
    # A file that something else writes while the password is asked for.
    new_ssh_key busy Busy; words "one word" "two words"; mv "$HOME/pinentry" "$HOME/p"
    printf '#!/usr/bin/bash\necho >> "%s"\nexec "%s"\n' "$S/busy" "$HOME/pinentry.py" > "$HOME/pinentry"
    mv "$HOME/p" "$HOME/pinentry.py"; chmod +x "$HOME/pinentry"
    check "a file that was changed meanwhile is left as it is" \
        "$(act password busy) $(opens busy "one word") $(tail -c 2 "$S/busy" | wc -l)" "changed open 2"
    mv "$HOME/pinentry.py" "$HOME/pinentry"
    new_ssh_key '<b>odd' Odd; words cancel; act password '<b>odd' > /dev/null
    check "no marks reach the window for the password" "$(grep -c '[<>]' "$HOME/asked") $(asked)" "0 1"
    check "what has changed since it was read is not written over" "$(python3 -I -B - "$scripts/Keys" "$S/k" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import keeping
with open(sys.argv[2], "rb") as file:
    was = file.read()
try:
    keeping.rewrite(sys.argv[2], b"over", was + b"other")
    print("written")
except keeping.Refused as refused:
    print(refused)
with open(sys.argv[2], "rb") as file:
    print(file.read() == was)
PY
)" "$(printf 'changed\nTrue')"
    # A new one in place of an old one.
    before="$(sum k)"; words "new word"; day="$(date +%F)"
    check "a new key is made beside the old one" \
        "$(act remake k) $(sum k) $(cut -d' ' -f3- "$S/id_ed25519.pub") $(opens id_ed25519 "new word")" \
        "done $before Kim $day open"
    check "its day takes the place of the one before" \
        "$(act remake id_ed25519) $(cat "$S"/id_ed25519_kim*.pub | cut -d' ' -f3-)" "done Kim $day"
    check "nothing is left behind" "$(leftovers)" 0 ;;
secrets)
    stand_in
    # What each program was started with, and what it could see.
    cat > "$HOME/ssh-keygen" <<SPY
#!/usr/bin/bash
{ echo "\$0 \$*"; env; } >> "$HOME/seen"
exec "/usr/bin/\${0##*/}" "\$@"
SPY
    cp "$HOME/ssh-keygen" "$HOME/ssh-add"
    sed -i "2i { echo \"askpass \$*\"; env; } >> '$HOME/seen'" "$copy/Keys/askpass.sh"
    eval "$(ssh-agent)" > /dev/null
    words one-zebra-word; make x > /dev/null
    words one-zebra-word two-zebra-words; act password id_ed25519 > /dev/null
    words two-zebra-words
    check "keys are made, changed and handed on" "$(act load id_ed25519) $(opens id_ed25519 two-zebra-words)" \
        "done open"
    check "by programs that asked for passwords" "$([ "$(grep -c ^askpass "$HOME/seen")" -ge 8 ] && echo yes)" yes
    check "no password is an argument or a setting" "$(grep -c zebra "$HOME/seen")" 0
    rm "$HOME/words"
    check "none is in a file" "$(grep -rl zebra "$HOME" "$XDG_RUNTIME_DIR" /tmp 2> /dev/null | wc -l)" 0
    # ssh-keygen takes silence for an empty password.
    afresh; words "one word"; printf '#!/usr/bin/sh\nexit 1\n' > "$copy/Keys/askpass.sh"
    check "a key that came out without a password is not kept" "$(make x) $(there)" "failed "
    new_ssh_key k Kim ""; before="$(sum k)"
    check "nor put in the place of another" "$(act password k) $(sum k)" "failed $before"
    printf '#!/usr/bin/sh\ncase "$1" in *new*|*same*) echo another word ;; *) echo one word ;; esac\n' > "$copy/Keys/askpass.sh"
    check "nor one with another password" "$(act password k) $(sum k)" "failed $before"
    cp "$scripts/Keys/askpass.sh" "$copy/Keys/"
    cat > "$HOME/ssh-keygen" <<'OTHER'
#!/usr/bin/bash
[ "$1 $2" = "-q -p" ] || exec /usr/bin/ssh-keygen "$@"
new="$HOME/another"; /usr/bin/ssh-keygen -q -t ed25519 -N "one word" -f "$new" && cat "$new" > "$4"
OTHER
    check "nor another key" "$(act password k) $(sum k)" "failed $before"
    # A key that is being made when the script is killed, and another script that is at work then.
    printf '#!/usr/bin/bash\n[ "$2" = "-t" ] && echo secret > "${@: -1}" && exec sleep 20\nexec /usr/bin/ssh-keygen "$@"\n' \
        > "$HOME/ssh-keygen"
    words "one word"; made() { ls -d "$XDG_RUNTIME_DIR"/mgem-keys-*/key 2> /dev/null | wc -l; }
    begin() { { echo '{"do": "make", "name": "x"}'; sleep 20; } | python3 -I "$script" > /dev/null 2>&1 & sleep 2; }
    begin; check "a new key is made in memory" "$(made) $(find /tmp -name 'mgem-keys-*' | wc -l)" "1 0"
    kill -9 "$(at_work)"; sleep 0.3; check "killed outright, the script leaves it" "$(made)" 1
    begin; check "the next one clears that away, and has one of its own" "$(made)" 1
    ask 1 '{"do": "list"}' > /dev/null; check "which no other takes from it" "$(made)" 1
    kill "$(at_work)"; sleep 0.5; check "stopped, it takes that away itself" "$(made)" 0
    check "without a folder in memory none is made" \
        "$(XDG_RUNTIME_DIR= ask 'a["problem"]' '{"do": "make", "name": "x"}') $(there)" "placeless k k.pub"
    # The folder can be full after the first of the two files.
    check "a secret part without its public one is not left" "$(python3 -I -B - "$scripts/Keys" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
import ssh
real = ssh.save
def save(path, *more, **others):
    if path.endswith(".pub"):
        raise ssh.Refused("unwritten")
    real(path, *more, **others)
ssh.save = save
try:
    ssh.place(b"secret", "ssh-ed25519 AAAA x", "x")
except ssh.Refused as refused:
    print(refused)
PY
) $(there)" "unwritten k k.pub"
    # Another script that starts before the folder is opened, or before it is locked, takes it as one of nobody.
    check "a folder that is taken away before it is locked is made again" \
        "$(python3 -I -B - "$scripts/Keys" 2>&1 <<'PY' | tail -n 1
import fcntl, os, sys, tempfile
sys.path.insert(0, sys.argv[1])
import ssh
def clearing(module, name, before):
    """Lets the first call of a function be interrupted by another script that clears."""
    real, left = getattr(module, name), [1]
    def call(*given, **more):
        if not left:
            return real(*given, **more)
        left.clear()
        if before:
            ssh.clear()
        answer = real(*given, **more)
        if not before:
            ssh.clear()
        return answer
    setattr(module, name, call)
told = []
for module, name, before in ((tempfile, "mkdtemp", False), (fcntl, "flock", True)):
    clearing(module, name, before)
    with ssh.workplace() as path:
        told.append(os.path.isdir(os.environ["XDG_RUNTIME_DIR"]) and os.path.isdir(
            path if os.path.basename(path) != "key" else os.path.dirname(path)))
print(*told)
PY
)" "True True"
    check "nothing of the tests is left beside the scripts" "$(find "$scripts" -name __pycache__)" ""
    # Stopped while it asks.
    script="$scripts/Keys/ssh.py"; words wait; id="$(of k 'k["id"]')"
    { echo "{\"do\": \"password\", \"id\": \"$id\"}"; sleep 3; } | python3 -I "$script" > /dev/null &
    sleep 1.5
    running() { cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ' | grep -c "$HOME/[p]inentry"; }
    check "while it asks a window is there, and no copy of the key" "$(running) $(asked) $(leftovers)" "1 1 0"
    check "what it knows cannot get into a core dump" \
        "$(awk '/^Max core/ { print $5, $6 }' "/proc/$(at_work)/limits")" "0 0"
    kill "$(at_work)"; sleep 0.5
    check "stopped, it leaves no window, no file and the key as it was" "$(running) $(leftovers) $(sum k)" \
        "0 0 $before" ;;
files)
    new_ssh_key k Kim
    check "the public part is saved" "$(act export k "\"path\": \"$out/k.pub\"") $(cat "$out/k.pub")" \
        "done $(cat "$S/k.pub")"
    same() { stat -c %a "$out/$1"; cmp "$S/k" "$out/$1" && echo same; }
    check "a backup is" "$(act backup k "\"path\": \"$out/k\"") $(same k | xargs)" "done 600 same"
    echo mine > "$out/there"
    check "a file that is there stays" "$(act backup k "\"path\": \"$out/there\"") $(cat "$out/there")" "exists mine"
    check "unless it is to be replaced" \
        "$(act backup k "\"path\": \"$out/there\", \"replace\": true") $(same there | xargs)" "done 600 same"
    new_ssh_key other Other; before="$(sums '*')"; ln -s "$S" "$HOME/way"
    check "but never another key" "$(act backup k "\"path\": \"$S/other\", \"replace\": true") $(
        act export k "\"path\": \"$HOME/way/other\", \"replace\": true") $(sums '*')" "occupied occupied $before"
    mkdir "$S/more" "$HOME/dots"; cp "$S/other" "$S/more/deep"; mv "$S/other" "$HOME/dots/other"
    ln -s "$HOME/dots/other" "$S/other"; echo "Host x" > "$HOME/dots/config"; ln -s "$HOME/dots/config" "$S/config"
    cp "$HOME/dots/other" "$out/elsewhere"
    { echo "-----BEGIN PGP PRIVATE KEY BLOCK-----"; echo; } > "$out/gpg.key"
    cp "$HOME/dots/other" "$out/shut"; chmod 000 "$out/shut"
    check "nor a file that cannot be read" "$(act export k "\"path\": \"$out/shut\", \"replace\": true") $(
        act backup k "\"path\": \"$out/shut\", \"replace\": true") $(chmod 600 "$out/shut"
        cmp "$HOME/dots/other" "$out/shut" && echo same)" "occupied occupied same"
    before="$(sums '* more/*')"
    check "nor anything in that folder, a link or deeper, nor a secret key elsewhere" "$(
        for file in "$S/other" "$S/config" "$S/more/deep" "$out/elsewhere" "$out/gpg.key"; do
            act backup k "\"path\": \"$file\", \"replace\": true"
            act export k "\"path\": \"$file\", \"replace\": true"; done | sort | uniq -c | xargs) $(
        sums '* more/*') $([ -L "$S/other" ] && [ -L "$S/config" ] && echo links) $(
        grep -c PRIVATE "$out/elsewhere" "$out/gpg.key" | cut -d: -f2 | xargs)" "10 occupied $before links 2 1"
    # A secret key of gpg that is not text, and the folder of gpg.
    printf '\x94\x05\x04aaaa' > "$out/binary"; mkdir -p "$GNUPGHOME"; echo mine > "$GNUPGHOME/notes"
    before="$(md5sum "$out/binary" "$GNUPGHOME/notes" | md5sum)"
    check "nor a binary secret key of gpg, nor what is in its folder" "$(
        for file in "$out/binary" "$GNUPGHOME/notes"; do
            act backup k "\"path\": \"$file\", \"replace\": true"
            act export k "\"path\": \"$file\", \"replace\": true"; done | xargs) $(
        md5sum "$out/binary" "$GNUPGHOME/notes" | md5sum)" "occupied occupied occupied occupied $before"
    new_ssh_key open Open ""
    check "one without a password is not saved" \
        "$(act backup open "\"path\": \"$out/open\"") $(ls "$out/open" 2> /dev/null)" "open "
    { cat "$S/k"; cat "$S/open"; } > "$S/both"; chmod 600 "$S/both"
    check "nor one with an open key after the first" "$(act backup both "\"path\": \"$out/both\"") $(
        ls "$out/both" 2> /dev/null)" "crowded "
    check "nor where nothing can be" "$(act backup k '"path": "/nowhere/k"') $(act backup k '"path": "k"')" \
        "unwritten unwritten" ;;
agent)
    new_ssh_key k Kim; new_ssh_key o Open ""
    offered() { of "${1:-k}" 'k["loaded"], "load" in k["actions"], "unload" in k["actions"]'; }
    has() { ssh-add -L | grep -v "no identities" | cut -d' ' -f3 | paste -sd ' '; }
    check "without an agent nothing is offered" "$(offered)" "(None, False, False)"
    export SSH_AUTH_SOCK=/nowhere; check "nor with one that is gone" "$(offered)" "(None, False, False)"
    eval "$(ssh-agent)" > /dev/null
    check "with one it is" "$(offered)" "(False, True, False)"
    words wrong; check "a wrong password gives it nothing" "$(act load k) $(has)" "wrong "
    words cancel; check "nor does none" "$(act load k) $(has)" "cancelled "
    words wrong "one word"
    check "the agent gets the key" "$(act load k) $(has) $(offered)" "done Kim (True, False, True)"
    words cancel; check "one without a password asks for none" "$(act load o) $(has) $(asked)" "done Kim Open 0"
    check "one is taken out, and only that" "$(act unload k) $(has)" "done Open"
    cp "$S/o" "$S/o2"; ask "" "{\"do\": \"delete\", \"id\": \"$(of o2 'k["id"]')\", \"typed\": \"Open\"}" 2> /dev/null
    check "a key that is still in another file stays there" "$(has) $(ls "$S"/o*)" "Open $S/o
$S/o.pub"
    check "a key that is deleted goes from there too" "$(ask 'a["stays"]' \
        "{\"do\": \"delete\", \"id\": \"$(of o 'k["id"]')\", \"typed\": \"Open\"}") $(has)" " "
    ssh-keygen -q -t ed25519 -N "" -f "$HOME/issuer"; ssh-keygen -q -s "$HOME/issuer" -I me "$S/k.pub"
    words "one word"
    check "a certificate goes in and out with its key" \
        "$(act load k) $(ssh-add -L | wc -l) $(act unload k) $(has)" "done 2 done "
    # What lies in the place of its certificate and is none for it.
    new_ssh_key c Cato; ssh-add -q "$S/o" 2> /dev/null
    new_ssh_key free Free ""; ssh-add -q "$S/free"
    cp "$S/free.pub" "$S/c-cert.pub"; words "one word"; act load c > /dev/null
    check "the public part of another key there does not take that out" "$(act unload c) $(has)" "done Free"
    ssh-keygen -q -s "$HOME/issuer" -I me "$S/free.pub"; ssh-add -q -D; ssh-add -q "$S/free"
    cp "$S/free-cert.pub" "$S/c-cert.pub"; words "one word"; act load c > /dev/null
    check "nor does its certificate" "$(act unload c) $(ssh-add -L | grep -c Free)" "done 2"
    ssh-add -q -D
    # Tools that say yes and do nothing.
    stand_in; printf '#!/usr/bin/bash\n[ "$2" = -L ] || [ "$1" = -L ] && exec /usr/bin/ssh-add "$@"\nexit 0\n' \
        > "$HOME/ssh-add"
    check "a key that the agent does not have by then is not said to be there" "$(act load free)" failed
    ssh-add -q "$S/free"
    check "nor one gone that it still has" "$(act unload free) $(stays free Free) $(has)" "failed agent Free Free"
    # One that is locked says that it has no keys.
    export SSH_ASKPASS="$HOME/ssh-askpass" SSH_ASKPASS_REQUIRE=force
    printf '#!/usr/bin/bash\necho lock\n' > "$SSH_ASKPASS"; chmod +x "$SSH_ASKPASS"
    printf '#!/usr/bin/bash\n[ "$1" = -L ] || SSH_ASKPASS="%s" /usr/bin/ssh-add -x\nexec /usr/bin/ssh-add "$@"\n' \
        "$SSH_ASKPASS" > "$HOME/ssh-add"
    new_ssh_key late Late ""; ssh-add -q "$S/late"
    check "a key is not said to be gone from an agent that is locked by then" \
        "$(act unload late) $(ssh-add -q -X 2> /dev/null; has)" "failed Free Free Late"
    check "nor when it is deleted" "$(stays late Late) $(ssh-add -q -X 2> /dev/null; has)" "unsure Free Free Late"
    unset SSH_ASKPASS SSH_ASKPASS_REQUIRE
    script="$scripts/Keys/ssh.py"; ssh-add -q -D
    # That of gpg.
    kill "$SSH_AGENT_PID"; unset SSH_AGENT_PID; echo enable-ssh-support >> "$GNUPGHOME/gpg-agent.conf"
    words "one word"; SSH_AUTH_SOCK="$(gpgconf --list-dirs agent-ssh-socket)"; gpg-connect-agent /bye > /dev/null 2>&1
    new_ssh_key g Gerd ""
    check "the agent of gpg gets a key, and is not asked to give one up" "$(act load g) $(offered g)" \
        "done (True, False, False)"
    check "that it keeps one is told" "$(stays g Gerd)" agent
    chmod 644 "$S/k"
    check "one that others can read is not offered, as ssh-add refuses it" "$(act load k)" impossible ;;
guards)
    named() { ask 'a.get("problem", "done")' "$@"; }
    make_as() { # file, folder
        named "{\"do\": \"make\", \"name\": \"Kim\", \"file\": $(python3 -c \
            'import json, sys; print(json.dumps(sys.argv[1]))' "$1"), \"folder\": \"${2-}\"}"
    }
    offered_now() { ask '" ".join(a["folders"])' '{"do": "propose", "label": "Kim"}'; }
    mkdir -p -m 700 "$S/config.d" "$S/work" "$S/deep" "$S/star"
    printf '%s\n' 'Include config.d/* # not *' "Include ${S}/more" > "$S/config"
    printf '%s\n' 'Include=deep/*.conf' 'Include st?r/[!x]*' > "$S/more"
    words "one word"
    check "no folder that the settings read is offered" "$(offered_now)" " deep work"
    check "nor taken, with a name or without one, and no password is asked for" \
        "$(make_as mine config.d) $(make_as "" config.d) $(make_as mine star) $(asked) $(ls "$S/config.d" "$S/star" |
        grep -c mine)" "included included included 0 0"
    check "nor a name that they read in another folder" "$(make_as x.conf deep) $(asked)" "included 0"
    check "where another name is fine" "$(make_as x deep) $(ls "$S/deep" | paste -sd' ')" "done x x.pub"
    # As ssh reads it, with the paths written out: it takes relative ones from the home folder of the account.
    sed "s|^Include config.d|Include $S/config.d|; s|=deep|=$S/deep|; s|st?r|$S/st?r|; s| # .*||" "$S/config" \
        "$S/more" |
        grep -v "Include $S/more" > "$HOME/as_ssh_reads"
    check "and ssh still works" "$(ssh -G -F "$HOME/as_ssh_reads" host > /dev/null 2>&1 && echo works)" works
    cp "$S/deep/x" "$S/config.d/stray"
    check "which it would not with a key there" \
        "$(ssh -G -F "$HOME/as_ssh_reads" host > /dev/null 2>&1 || echo stops)" stops
    rm "$S/config.d/stray"
    check "nor is a public part or a backup saved there" \
        "$(act export deep/x "\"path\": \"$S/config.d/x\"") $(act backup deep/x "\"path\": \"$S/deep/y.conf\"")" \
        "included included"
    echo 'Include *' > "$S/config"
    check "where all of ~/.ssh is read, it is not offered either" "$(offered_now | grep -c '^ ')" 0
    afresh; mkdir -p "$S/.git/objects/00" "$S/.ctl"; new_ssh_key k Kim; cp "$S/k" "$S/.git/objects/00/k"
    check "hidden folders are neither searched nor offered" \
        "$(ask '" ".join(k["file"] for k in a["keys"])' '{"do": "list"}') [$(offered_now)] $(make_as x .git)" \
        "k [] nofolder"
    afresh; mkdir "$S"/{a,b,c,d,e,f,g,h,i,j,zz}; new_ssh_key k Kim; mv "$S/k" "$S/k.pub" "$S/zz/"
    check "eight folders are offered, those with keys first" "$(offered_now)" " zz a b c d e f"
    afresh; mkdir "$S/work"; words "one word"
    for case in "known_hosts.old reserved" "allowed_signers reserved" "authorized_principals reserved" \
        "x.old reserved" "x-cert certname" "x-cert.pub certname" 'a\b odd' 'a${HOME} odd'; do
        check "the name ${case% *} is refused, in a folder too" \
            "$(make_as "${case% *}") $(make_as "${case% *}" work)" "${case##* } ${case##* }"
    done
    check "half of a letter is no name" "$(named '{"do": "make", "name": "Kim", "file": "\ud800"}')" control
    check "and nothing was asked or written" "$(asked) $(there) $(ls "$S/work" | wc -l)" "0 work 0"
    # While the password is asked for, the folder becomes a link.
    for file in mine ""; do
        afresh; mkdir "$S/work"; words "one word"; swapped_meanwhile
        check "nothing is made through a folder that became a link${file:+, under a name}" \
            "$(make_as "$file" work) $(ls "$HOME/else" | wc -l)" "nofolder 0"
    done
    afresh; new_ssh_key k Kim; mkdir "$S/work"; mv "$S/k" "$S/k.pub" "$S/work/"
    check "the password is not written through a folder that is a link by the time it is chosen" "$(inside <<'PY'
chosen, folder = ssh.chosen, ssh.FOLDER
def moved(*what):
    pair = chosen(*what)
    os.rename(folder + "/work", folder + "/work-was")
    os.makedirs(folder + "/../else", exist_ok=True)
    with open(folder + "/work-was/k", "rb") as old, open(folder + "/../else/k", "wb") as other:
        other.write(old.read())
    os.symlink(folder + "/../else", folder + "/work")
    return pair
ssh.chosen = moved
pair = next(iter(ssh.everything()))
try:
    ssh.password(pair.id)
    print("written")
except keeping.Refused as refused:
    print(refused)
PY
)" changed
    afresh; new_ssh_key k Kim; mv "$S/k" "$HOME/one"; cp "$HOME/one" "$HOME/two"; ln -s "$HOME/one" "$S/k"
    words "one word" "new word" "new word"
    echo "ln -sfn '$HOME/two' '$S/k'" > "$HOME/meanwhile"
    before="$(md5sum < "$HOME/two")"
    check "nor to a link that leads to another file by then" \
        "$(act password k) $([ "$(md5sum < "$HOME/two")" = "$before" ] && echo same)" "changed same"
    afresh; new_ssh_key k Kim
    check "a list that is read again asks ssh-keygen only of what has changed, and reads no file that is no key" "$(
        echo notes > "$S/notes"; head -c 200000 /dev/zero > "$S/large"; inside <<'PY'
asked, opened = [], []
examined, read = ssh.examined, ssh.read
ssh.examined = lambda data: asked.append(1) or examined(data)
ssh.read = lambda path: opened.append(os.path.basename(path)) or read(path)
for turn in (1, 2, 3):
    if turn == 3:
        with open(ssh.FOLDER + "/k", "ab") as file:
            file.write(b"\n")
    asked.clear()
    opened.clear()
    ssh.show_all()
    print(len(asked), opened.count("notes"), opened.count("large"), end="; ")
PY
)" "1 1 0; 0 0 0; 1 0 0; "
    afresh; new_ssh_key a A; for n in b c d e; do cp "$S/a" "$S/$n"; done; mkdir "$S"/{u,v,w,x,y}
    check "no more than so many files and folders are looked at" "$(inside <<'PY'
ssh.MOST_FILES = 3
scanned, scandir = [], os.scandir
os.scandir = lambda path: scanned.append(path) or scandir(path)
files, folders = ssh.tree()
print(len(files), len(folders), len(scanned))
PY
)" "3 3 1"
    check "a file takes its name with all that is in it" "$(inside <<'PY'
used, replace, link = [], os.replace, os.link
os.replace = lambda *what: used.append("replace") or replace(*what)
keeping.save(ssh.FOLDER + "/new", b"all of it", False)
print(used, end=" ")
def none(*_):
    raise OSError(1, "no links here")
os.link = none
keeping.save(ssh.FOLDER + "/other", b"all of it", False)
print(used, end=" ")
try:
    keeping.take_name(ssh.FOLDER + "/new", ssh.FOLDER + "/other")
except FileExistsError:
    print("there")
PY
) $(cat "$S/new" "$S/other") $(ls -A "$S" | grep -c '^\.mgem')" "[] ['replace'] there all of itall of it 0"
    # What a killed script leaves: empty, or the beginning of a key.
    : > "$S/.mgem-written-aaaa1111"; printf -- '-----BEGIN X' > "$S/u/.mgem-written-bbbb2222"
    echo 'ssh-ed25519 AAAA' > "$S/.mgem-written-eeee5555"
    : > "$S/.mgem-written-cccc3333"; : > "$S/.mgem-written-dddd4444"
    # A person's own files, by names that are alike.
    for name in .mgem-settings .mgem-written-settings; do echo "my own notes" > "$S/$name"; done
    # Settings that were being written, as they are now, and with the line that MGEM needs.
    mkdir "$S/config.d"; echo "Include config.d/*" > "$S/config"; printf 'Port 22\nUser anna\n' > "$S/config.d/more"
    printf 'Port 22\nUser anna\nIdentityFile x\n' > "$S/.mgem-written-ffff6666"
    printf 'Include config_mgem\nInclude config.d/*\n' > "$S/.mgem-written-gggg7777"
    echo '# The computers that a key was chosen for' > "$S/.mgem-written-hhhh8888"
    echo '{"old": "k", "new": "k2", "beside": []}' > "$S/.mgem-written-iiii9999"
    touch -d '2 minutes ago' "$S"/.mgem-written-{ffff6666,gggg7777,hhhh8888,iiii9999}
    printf -- '-----BEGIN X' > "$S/.mgem-aaaa1111"
    touch -d '2 minutes ago' "$S"/.mgem-written-{aaaa1111,dddd4444,eeee5555,settings} "$S"/.mgem-{settings,aaaa1111} \
        "$S/u/.mgem-written-bbbb2222"
    flock "$S/.mgem-written-dddd4444" sleep 20 & holding=$!; sleep 0.3
    ask 'len(a["keys"]) > 0' '{"do": "list"}' > /dev/null
    check "what a killed script left is taken away, not what is new, in use, another's text or of another name" \
        "$(cd "$S" && ls -A . u | grep '^\.mgem' | sort | paste -sd' ')" \
        ".mgem-aaaa1111 .mgem-settings .mgem-written-cccc3333 .mgem-written-dddd4444 .mgem-written-settings"
    kill "$holding" 2> /dev/null; wait "$holding" 2> /dev/null
    afresh; new_ssh_key k Kim; rm "$S/k.pub"; n=0
    for name in 'q"q' 'b\b' 'd${x}' "$(printf 'o\u202eld')"; do
        cp "$S/k" "$S/$name"
    done
    rm "$S/k"
    check "no line for the settings is proposed that ssh would read otherwise" \
        "$(ask '[k["setting"] for k in a["keys"]]' '{"do": "list"}')" "['', '', '', '']"
    afresh
    check "what stands for something else in an Include is read so" "$(inside <<'PY'
home = os.path.expanduser("~")
import sshplaces
for word in ("~/a", "%d/a", "${HOME}/a", "${NOT_SET_HERE}/a", "%h/a", "100%%", r"a\*", "[^a]", "b"):
    print(sshplaces.pattern(word, "/s").replace(home, "H"), end=" ")
PY
)" 'H/a H/a H/a /s/*/a /s/*/a /s/100% /s/a[*] /s/[^a] /s/b '
    mkdir "$S"/{a,b,c,d,e,f,g,h,i,j,deep}
    for n in a b c d e f g h i j; do echo "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOther $n" > "$S/$n/one.pub"; done
    check "the folder that is proposed is offered, however many have keys" "$(inside <<'PY'
print(len(ssh.offered("j")), "j" in ssh.offered("j"), "j" in ssh.offered())
PY
)" "8 True False"
    echo "Include $S/deep/*.conf" > "$S/config"
    echo "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMore m" > "$S/deep/y.conf.pub"
    check "no key goes beside a public part where the settings would read it" "$(inside <<'PY'
pairs = ssh.everything()
print(ssh.lone(next(one.public for one in pairs if one.name == "deep/y.conf.pub"), pairs))
PY
)" None
    # Lines of settings that ssh reads, though they do not look like the usual ones.
    afresh; mkdir "$S/config.d" "$S/work"; new_ssh_key k Kim
    read_there() { # what the settings of a folder say of a key in config.d
        inside <<'PY'
import sshplaces
print(sshplaces.settings_read(ssh.FOLDER)(ssh.FOLDER + "/config.d/mine") or "free")
PY
    }
    for line in "Include $S/config.d/* # Anna's hosts" "Include $S/config.d/* # a \"quote" \
        "\"Include\" $S/config.d/*" "Include\"$S/config.d/*\"" "Include $S/config.d/[[:alpha:]]*" \
        "Include $S/config.d/[^m]*"; do
        printf '%s\n' "$line" > "$S/config"; cp "$S/k" "$S/config.d/mine"
        check "no key goes where ssh reads by the line ${line#*"$HOME"/}" \
            "$(read_there) $(ssh -G -F "$S/config" host > /dev/null 2>&1 || echo stops)" "included stops"
        rm "$S/config.d/mine"
    done
    printf '%s\n' "Include $S/config.d/* \"and no end" > "$S/config"
    check "a line that cannot be cut counts by its words" "$(read_there)" included
    printf '%s\n' "IdentityFile $S/k # Anna's" > "$S/config"
    check "a key is found by a line with such a comment" "$(of k 'k["hosts"]')" "['*']"
    { printf '# %01000d\n' $(seq 1100); echo "Include $S/config.d/*"; } > "$S/config"
    words "one word"
    check "where the settings are too large to be read, no folder below ~/.ssh is offered, and it is told why" \
        "[$(offered_now)] $(ask 'a["shut"]' '{"do": "propose", "label": "Kim"}')" "[] untold"
    check "nor taken, while ~/.ssh itself is" "$(make_as x work) $(make_as x)" "untold done"
    rm "$S/config"; echo "Include $HOME/more" > "$HOME/system"; echo "Include $S/config.d/*" > "$HOME/more"
    check "what the settings of the computer include counts too" "$(inside <<'PY'
import sshplaces
sshplaces.SYSTEM_SETTINGS = os.path.expanduser("~/system")
print(sshplaces.settings_read(ssh.FOLDER)(ssh.FOLDER + "/config.d/mine"))
PY
)" included
    check "what ssh-keygen could not tell once is asked again" "$(inside <<'PY'
examined, failed = ssh.examined, []
def once(data):
    if not failed:
        failed.append(1)
        raise keeping.Refused("unreadable")
    return examined(data)
ssh.examined = once
for _ in (1, 2):
    print(next(pair.odd for pair in ssh.everything() if pair.name == "k"), end=" ")
PY
)" "True False "
    check "a drive that cannot lock takes a file all the same" "$(inside <<'PY'
import fcntl
def none(*_):
    raise OSError(37, "no locks here")
fcntl.flock = none
keeping.save(ssh.FOLDER + "/unlocked", b"all of it", False)
PY
) $(cat "$S/unlocked")" " all of it"
    check "a file is locked while it is written" "$(inside <<'PY'
import fcntl, glob
def look():
    with open(glob.glob(ssh.FOLDER + "/" + keeping.WRITTEN + "*")[0], "rb") as file:
        try:
            fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)
            print("free")
        except BlockingIOError:
            print("locked")
keeping.put(ssh.FOLDER + "/held", b"x", 0o600, False, look)
PY
)" locked
    size="$(stat -c %s "$S/k")"; head -c "$size" /dev/zero > "$S/later"
    check "a key that is written in place of other text of the same size is seen" "$(inside <<'PY'
import time
first = "later" in ssh.key_files()
time.sleep(0.1)
with open(ssh.FOLDER + "/k", "rb") as key, open(ssh.FOLDER + "/later", "r+b") as other:
    other.write(key.read())
print(first, "later" in ssh.key_files())
PY
)" "False True"
    check "a comment that is given to a key that was kept does not stay with what is kept" "$(inside <<'PY'
data = ssh.kept(ssh.FOLDER + "/k")
ssh.examined = lambda data: (ssh.Public("ssh-ed25519", "AAAA"), True, True)
ssh.examined_once(data)[0].comment = "given"
print(repr(ssh.examined_once(data)[0].comment))
PY
)" "''" ;;
delete)
    typed() { echo "\"typed\": \"$1\""; }
    new_ssh_key k Kim; new_ssh_key other Other; new_ssh_key other2 Kim; before="$(sums 'other*')"
    check "without its name nothing is deleted" "$(for word in "" " " kim Other K; do
        act delete k "$(typed "$word")"; done | sort -u) $(there | wc -w)" "untyped 6"
    check "with it one key is, and only that" "$(act delete k "$(typed " Kim ")") $(there) $(sums '*')" \
        "done other other.pub other2 other2.pub $before"
    check "the end of the fingerprint does as well" \
        "$(act delete other2 "$(typed "$(of other2 'k["end"]')")") $(there)" "done other other.pub"
    new_ssh_key a A; cp "$S/other.pub" "$S/a.pub"
    check "the public file of another key stays" "$(act delete a "$(typed a)") $(there)" "done a.pub other other.pub"
    rm "$S/a.pub"; mkdir "$HOME/else"; mv "$S/other" "$HOME/else/"; ln -s "$HOME/else/other" "$S/other"
    check "of a link only that goes, and it is told" "$(ask 'a["stays"]' \
        "{\"do\": \"delete\", \"id\": \"$(of other 'k["id"]')\", \"typed\": \"Other\"}") $(there) $(ls "$HOME/else")" \
        "link other.pub other"
    afresh; new_ssh_key k Kim ""; ln -s k "$S/link"; ln -s link "$S/way"; eval "$(ssh-agent -a "$HOME/agent")" > /dev/null
    ssh-add -q "$S/k"
    check "a link leaves the key it leads to, also in the agent" \
        "$(stays way Kim) $(there) $(ssh-add -L | wc -l)" "link k k.pub link 1"
    check "a key does not stay for a link to it" "$(stays k Kim) $(there) $(ssh-add -L)" \
        " link The agent has no identities."
    # Of the old form, with the public file of another key.
    afresh; new_ssh_key k Kim ""; new_ssh_key old Old "one word" -t rsa -b 2048 -m PEM; cp "$S/k.pub" "$S/old.pub"
    ssh-add -q "$S/k"
    check "one that does not say which it is takes nothing of another" \
        "$(stays old old) $(there) $(ssh-add -L | cut -d' ' -f3)" "unsure k k.pub old.pub Kim"
    check "nor is the other said to be in it" "$(of k 'k["shared"]')" "[]"
    ssh-add -q -D
    new_ssh_key old Old "one word" -t rsa -b 2048 -m PEM <<< y > /dev/null
    check "an agent with nothing does not have it" "$(stays old old)" ""
    cat "$S/k" "$S/k" > "$S/both"; chmod 600 "$S/both"
    check "a file with more than one key is not deleted" "$(stays both both) $(ls "$S/both")" "crowded $S/both"
    # An agent that does not answer, and a file that is another by then.
    stand_in; printf '#!/usr/bin/bash\nexit 1\n' > "$HOME/ssh-add"
    new_ssh_key mute Mute ""; check "an agent that does not say is told of" "$(stays mute Mute)" unsure
    new_ssh_key slow Slow ""; ssh-add -q "$S/slow"
    cat > "$HOME/ssh-add" <<SLOW
#!/usr/bin/bash
[ "\$1" = -L ] || { cat "$S/k" > "$S/slow"; cat "$S/k.pub" > "$S/slow.pub"; }
exec /usr/bin/ssh-add "\$@"
SLOW
    check "a file that is another key by then stays" "$(stays slow Slow) $(cmp "$S/k" "$S/slow" && echo same)" \
        "changed same"
    script="$scripts/Keys/ssh.py"; afresh
    new_ssh_key k Kim; rm "$S/k"
    check "a public file can be deleted" "$(act delete k.pub "$(typed Kim)") $(there)" "done "
    new_ssh_key old Old "one word" -t rsa -b 2048 -m PEM; rm "$S/old.pub"; mv "$S/old" "$S/$(printf 'o\u202eld')"
    check "one that nothing can be typed for is not deleted" \
        "$(ask 'a["keys"][0]["typed"], "delete" in a["keys"][0]["actions"]' '{"do": "list"}')" "('', False)"
    afresh; new_ssh_key k Kim; chmod 500 "$S"
    check "one that cannot be is told" "$(act delete k "$(typed Kim)") $(there)" "kept k k.pub"; chmod 700 "$S" ;;
take)
    look() { echo "{\"do\": \"look\", \"path\": \"$1\"}"; }
    # Looks at a file and takes in what is there. Prints the problem, or the name of the new file.
    take() {
        python3 -I -X utf8 - "$script" "$1" <<'PY'
import json, subprocess, sys
script = subprocess.Popen(["python3", "-I", "-X", "utf8", sys.argv[1]], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True)
def ask(request):
    script.stdin.write(json.dumps(request) + "\n")
    script.stdin.flush()
    return json.loads(script.stdout.readline())
found = ask({"do": "look", "path": sys.argv[2]})
answer = found if "problem" in found else ask({"do": "import", "ids": [found["keys"][0]["id"]]})
print(answer.get("problem", answer.get("id", "").rpartition("/")[2]))
script.stdin.close()
script.wait()
PY
    }
    new_ssh_key k Kim; new_ssh_key old Old "one word" -t rsa -b 2048 -m PEM; new_ssh_key open Open ""
    new_ssh_key short Short "" -t rsa -b 1024; mv "$S"/* "$out/"
    check "what is in a file is told, and nothing taken in" "$(ask '[(k["kind"], k["name"], k["make"], k["fingerprint"],
        k["locked"], k["known"], k["private"], k["weak"]) for k in a["keys"]]' "$(look "$out/k")") $(there)" \
        "[('ssh', 'k', 'Ed25519', '$(print_in "$out/k.pub")', True, False, True, False)] "
    check "one of the old form is as far as it can be" \
        "$(ask '[(k["name"], k["make"], k["fingerprint"]) for k in a["keys"]]' "$(look "$out/old")")" "[('old', '', '')]"
    check "a weak one is told" "$(ask 'a["keys"][0]["weak"]' "$(look "$out/short")")" True
    words cancel; check "without its password it is not taken in" "$(take "$out/k") $(there)" "cancelled "
    words wrong; check "nor with a wrong one" "$(take "$out/k") $(there)" "wrong "
    words "one word"
    check "with it it is" "$(take "$out/k") $(there) $(stat -c %a "$S/id_ed25519")" \
        "id_ed25519 id_ed25519 id_ed25519.pub 600"
    check "as it was, with its public part" "$(cmp "$out/k" "$S/id_ed25519" && cmp "$out/k.pub" "$S/id_ed25519.pub" \
        && echo same)" same
    check "not a second time" "$(take "$out/k") $(there | wc -w)" "present 2"
    mkdir "$S/keys"; mv "$S/id_ed25519" "$S/keys/private.key"; rm "$S/id_ed25519.pub"
    check "a key in a folder is here already, and it is told where before anything is asked" \
        "$(ask 'a["keys"][0]["here"], a["keys"][0]["copy"]' "$(look "$out/k")") $(take "$out/k") $(there)" \
        "('keys/private.key', '') present keys"
    check "so says the refusal" "$(python3 -I - "$script" "$out/k" <<'PY'
import json, subprocess, sys
with subprocess.Popen(["python3", "-I", sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                      text=True) as script:
    def ask(request):
        script.stdin.write(json.dumps(request) + "\n")
        script.stdin.flush()
        return json.loads(script.stdout.readline())
    found = ask({"do": "look", "path": sys.argv[2]})
    print(ask({"do": "import", "ids": [found["keys"][0]["id"]]}).get("name"))
PY
)" keys/private.key
    rm -r "$S/keys"
    check "before a file from elsewhere is taken in, the name of the copy is told" \
        "$(ask 'a["keys"][0]["here"], a["keys"][0]["copy"]' "$(look "$out/k")")" "('', 'id_ed25519')"
    cp "$out/k" "$S/keys-kept"; mv "$S/keys-kept" "$S/id_ed25519"; rm "$S/id_ed25519"; cp "$out/k.pub" "$S/mine.pub"
    check "also where it goes beside its public part" "$(ask 'a["keys"][0]["copy"]' "$(look "$out/k")")" mine
    rm "$S/mine.pub"; words "one word"; take "$out/k" > /dev/null
    words cancel; check "one without a password asks for none, and gets files of its own" "$(take "$out/open")" \
        id_ed25519_open
    words "one word"; check "one of the old form is taken in" "$(take "$out/old") $(print_in "$S/id_rsa.pub")" \
        "id_rsa $(print_in "$out/old.pub")"
    check "nor is that a second time" "$(take "$out/old")" present
    afresh
    { cat "$out/k"; cat "$out/open"; } > "$out/both"; { cat "$out/old"; cat "$out/open"; } > "$out/both2"
    check "a file with more than one key is not" \
        "$(take "$out/both") $(take "$out/both2") $(there)" "crowded crowded "
    check "it is told when one has no password" "$(python3 -I - "$script" "$out/open" "$out/k" <<'PY'
import json, subprocess, sys
for path in sys.argv[2:]:
    with subprocess.Popen(["python3", "-I", sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True) as script:
        def ask(request):
            script.stdin.write(json.dumps(request) + "\n")
            script.stdin.flush()
            return json.loads(script.stdout.readline())
        found = ask({"do": "look", "path": path})
        print(ask({"do": "import", "ids": [found["keys"][0]["id"]]}).get("locked"), end=" ")
PY
)" "False True "
    afresh; touch "$S/id_ed25519-cert.pub"
    check "a name that a certificate waits for is not used" "$(take "$out/k")" id_ed25519_kim
    afresh; for name in authorized_keys config; do cp "$out/k.pub" "$S/$name.pub"; done
    check "nor one that ssh gives a meaning" "$(take "$out/k")" id_ed25519
    afresh; cp "$out/k.pub" "$S/mine.pub"
    check "it goes beside its public part" "$(take "$out/k") $(there)" "mine mine mine.pub"
    printf -- '-----BEGIN OPENSSH PRIVATE KEY-----\nAAAA\n-----END OPENSSH PRIVATE KEY-----\n' > "$out/broken"
    echo hello > "$out/text"; head -c 200000 /dev/zero > "$out/large"; mkfifo "$out/pipe"
    # The name can be chosen.
    afresh; mkdir -p "$S/work/old"; ln -s "$out" "$S/linked"; words "one word"
    named() { # request: prints the problem, or the name of the file
        ask 'a.get("problem") or __import__("urllib.parse").parse.unquote(a["id"].rpartition("/")[2])' "$@"
    }
    take_as() { # file, name, folder
        python3 -I - "$script" "$out/$1" "$2" "$3" <<'PY'
import json, subprocess, sys, urllib.parse
with subprocess.Popen(["python3", "-I", sys.argv[1]], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                      text=True) as script:
    def ask(request):
        script.stdin.write(json.dumps(request) + "\n")
        script.stdin.flush()
        return json.loads(script.stdout.readline())
    found = ask({"do": "look", "path": sys.argv[2]})
    answer = ask({"do": "import", "ids": [found["keys"][0]["id"]], "file": sys.argv[3], "folder": sys.argv[4]})
    print(answer.get("problem") or urllib.parse.unquote(answer["id"].rpartition("/")[2]))
PY
    }
    check "the folders that a key can go to are told with what is in a file" \
        "$(ask 'a["keys"][0]["folders"]' "$(look "$out/k")")" "['', 'work', 'work/old']"
    check "and the name that is proposed for a new key" \
        "$(ask 'a["name"], a["folders"]' '{"do": "propose", "label": "Kim at home"}')" \
        "('id_ed25519', ['', 'work', 'work/old'])"
    check "a key is taken in under the name and into the folder that are chosen" \
        "$(take_as k mine work) $(ls "$S/work" | paste -sd' ')" "work/mine mine mine.pub old"
    check "and made under them" "$(named '{"do": "make", "name": "Kim", "file": "new", "folder": "work/old"}') \
$(ls "$S/work/old" | paste -sd' ') $(cut -d' ' -f3 "$S/work/old/new.pub")" "work/old/new new new.pub Kim"
    check "a name that is not one gets one from MGEM, in the chosen folder" "$(take_as open "" work)" work/id_ed25519
    cp "$out/k.pub" "$S/a-cert.pub"; : > "$S/b.pub"; : > "$S/c"
    before="$(find "$S" | sort | md5sum)"
    refused() { # name, folder: what making and taking in under them say
        local name; name="$(python3 -c 'import json, sys; print(json.dumps(sys.argv[1]))' "$1")"
        echo "$(named "{\"do\": \"make\", \"name\": \"Kim\", \"file\": $name, \"folder\": \"${2-}\"}")" \
            "$(take_as old "$1" "${2-}")"
    }
    for case in "a inuse" "b inuse" "c inuse" "config reserved" "known_hosts reserved" "x.pub pubname" \
        "x/y slash" "../x slash" ".hidden leading" "-x leading" "$(printf 'a\tb') control" \
        "$(printf 'o\u202eld') control" "$(printf 'n%.0s' {1..101}) long"; do
        check "the name ${case% *} is refused" "$(refused "${case% *}")" "${case##* } ${case##* }"
    done
    for folder in .. ../out /tmp linked nowhere work/../..; do
        check "no key goes to $folder" "$(refused fine "$folder")" "nofolder nofolder"
    done
    check "and nothing was written by any of them" "$(find "$S" | sort | md5sum) $(ls "$out" | grep -c fine)" \
        "$before 0"
    afresh; mkdir "$S/work"; cp "$out/k.pub" "$S/work/mine.pub"
    # The guards of taking in.
    afresh; mkdir "$S/work"; cp "$out/k.pub" "$S/work/mine.pub"
    check "with the name emptied and ~/.ssh marked it goes there, not beside its public part" \
        "$(take_as k "" "") $(ls "$S/work" | paste -sd' ')" "id_ed25519 mine.pub"
    afresh; rm -f "$out"/id_* ; before="$(ls "$out" | md5sum)"
    check "without a name too no key goes outside ~/.ssh" \
        "$(take_as open "" ../out) $(take_as open "" ..) $(ls "$out" | md5sum) $(there)" "nofolder nofolder $before "
    words "one word"
    check "a name that will not do is told before the password is asked for" \
        "$(take_as k config "") $(asked)" "reserved 0"
    check "and so for a new key" "$(named '{"do": "make", "name": "Kim", "file": "config"}') $(asked)" "reserved 0"
    afresh; mkdir "$S/work"; swapped_meanwhile; words "one word"
    check "nothing is taken in through a folder that became a link while the password was asked for" \
        "$(take_as k "" work) $(ls "$HOME/else" | wc -l)" "nofolder 0"
    afresh; mkdir "$S/work"; cp "$out/k.pub" "$S/work/config.pub"; words "one word"
    check "no key goes beside a public part whose name ssh needs" "$(take "$out/k") $(ls "$S/work" | paste -sd' ')" \
        "id_ed25519 config.pub"
    afresh; mkdir "$S/work"; cp "$out/k.pub" "$S/work/mine.pub"; echo notes > "$S/work/mine"; words "one word"
    check "nor beside one whose name another file has" "$(take "$out/k") $(cat "$S/work/mine")" "id_ed25519 notes"
    afresh; mkdir "$S/work"; cp "$out/k.pub" "$S/work/mine.pub"
    check "beside its public part, under that name" "$(take_as k mine work) $(ls "$S/work" | paste -sd' ')" \
        "work/mine mine mine.pub"
    rm "$S/work/mine"
    check "or under another, with a public part of its own" \
        "$(take_as k other work) $(ls "$S/work" | paste -sd' ')" "work/other mine.pub other other.pub"
    check "what is no secret key is told" "$(for file in k.pub text broken large pipe nothing; do
        ask 'a["problem"]' "$(look "$out/$file")"; done | xargs)" "public keyless unread large unread unread"
    check "only what was looked at is taken in" "$(ask 'a["problem"]' '{"do": "import", "ids": ["x"]}')" gone
    # A sandbox that lies, and what it can reach.
    stand_in
    lies() { # what it does in place of its answer
        cp "$scripts/Keys/sshkey.py" "$copy/Keys/"
        sed -i "s|^    print(json.dumps(answer))|    $1|" "$copy/Keys/sshkey.py"
        ask 'a.get("problem") or a["keys"][0]["name"]' "$(look "$out/k")"
    }
    check "answers of another form are none" "$(for lie in 'print("[]")' 'print("{}")' 'print("x" * 9000000)' \
        'print(json.dumps({**answer, "make": "<b>"}))' 'print(json.dumps({**answer, "print": "x"}))' \
        'print(json.dumps({**answer, "line": 7}))' 'print(json.dumps({**answer, "locked": "no"}))'; do
        lies "$lie"; done | uniq -c | xargs)" "7 unread"
    check "it sees neither the home nor the keys" "$(lies "answer[\"line\"] += \" \" + str([os.path.exists(one) for one in \
(\"$S\", \"$HOME\", \"/run/user\", \"/etc/machine-id\")] + [open(\"/etc/passwd\").read().split(\":\")[0]]); print(json.dumps(answer))")" \
        "[False, False, False, False, 'someone']"
    lies "answer[\"line\"] = \"$(cut -d' ' -f1,2 "$out/open.pub")\"; print(json.dumps(answer))" > /dev/null; afresh
    check "a key that is not the one that was shown is not taken in" "$(take "$out/k") $(there)" "unread "
    # Its public part says one key, and it is another.
    script="$scripts/Keys/ssh.py"; afresh
    python3 - "$out/k" "$out/open.pub" "$out/liar" <<'PY'
import base64, sys
with open(sys.argv[1]) as file:
    lines = file.read().split("\n")
with open(sys.argv[2]) as file:
    theirs = base64.b64decode(file.read().split()[1])
data = base64.b64decode("".join(lines[1:-2]))
at = data.index(b"\0\0\0\x0bssh-ed25519")
data = base64.b64encode(data[:at] + theirs + data[at + len(theirs):]).decode()
with open(sys.argv[3], "w") as file:
    file.write("\n".join([lines[0], data, *lines[-2:]]))
PY
    check "a file that says it is another key" "$(ask 'a["keys"][0]["fingerprint"]' "$(look "$out/liar")")" \
        "$(print_in "$out/open.pub")"
    # ssh-keygen calls that a wrong password.
    check "is not taken in" "$(take "$out/liar") $(there)" "wrong " ;;
settings)
    # ssh knows the home folder of the account and no other.
    [ ! -e /home/dev/.ssh ] || { echo "FAIL there is a folder already"; exit 1; }
    ln -s "$S" /home/dev/.ssh; new_ssh_key k Kim; new_ssh_key "my key" Mine
    named() { ask '" ".join("/".join((c["name"], c["account"], c["address"], c["port"])) for c in a["computers"])' '{"do": "computers"}'; }
    # Where ssh itself goes for a name, and with what.
    leads() { ssh -T -G "$1" | awk '/^(user|hostname|port|identitiesonly|identityfile) / { $1 = ""; print }' | paste -sd' ' | tr -s ' '; }
    use() { act use "${KEY:-k}" "\"name\": \"$1\", \"address\": \"$2\", \"account\": \"$3\"${4:+, $4}"; }
    check "without settings there are no computers" "$(named)|$(ask 'a["account"]' '{"do": "computers"}')" "|dev"
    printf '%s\n' 'Host studio *.example.org !no' ' HostName %h.example.org' ' User anna' ' Port 2222' 'Host studio "atelier"' \
        ' User bo' ' HostName 192.0.2.7' 'Host -oProxyCommand=x a;b' 'Match host atelier exec "touch /tmp/ran"' ' Port 7' \
        'Host * !atelier' ' User all' 'Include more' > "$S/config"
    printf 'Host inner\n HostName inner.example.org\nMatch all\n Port 99\n' > "$S/more"
    check "the computers of the settings are listed with where they lead" "$(named)" \
        "studio/anna/studio.example.org/2222 atelier/bo/192.0.2.7/99 inner/all/inner.example.org/99"
    check "as ssh has it" "$(for one in studio inner; do leads $one | cut -d' ' -f2-4; done | paste -sd,)" \
        "anna studio.example.org 2222,all inner.example.org 99"
    rm -f /tmp/ran
    for one in $(seq 300); do echo "Host c$one"; done > "$S/config"
    check "there is an end to them" "$(ask 'len(a["computers"])' '{"do": "computers"}')" 200
    # What is typed.
    printf 'Host atelier\n User bo\n' > "$S/config"
    aim() { ask 'a.get("problem") or "|".join(a["aim"][w] for w in ("host", "account", "port", "label"))' \
        "{\"do\": \"aim\", \"id\": \"$(of k 'k["id"]')\", $1}"; }
    typed() { aim "\"address\": \"$1\", \"account\": \"$2\", \"port\": \"$3\""; }
    check "a name of the settings is given as it is" "$(aim '"name": "atelier"')" "atelier|||Kim"
    check "one that is not in them is none" "$(aim '"name": "other"')" unnamed
    check "an address, an account and a port" "$(typed 192.0.2.7 anna 022) $(typed fe80::1 a.b@c "")" \
        "192.0.2.7|anna|22|Kim fe80::1|a.b@c|22|Kim"
    for one in "" -oProxyCommand=x "a b" "a;b" '$(x)' "a/b" "a%b" "a@b" 'x\nHost y' "å" "$(printf 'x%.0s' $(seq 300))"; do
        check "\"${one:0:20}\" is no address" "$(typed "$one" anna 22) $(use n "$one" anna)" "computer computer"
    done
    check "nor is one with a port behind it, which has a word of its own" "$(typed 192.0.2.7:2222 anna 22) $(use n box:22 anna)" "ported ported"
    for one in "" -lroot "a b" "a;b" '$(x)' "a%u" 'x\nPort 1'; do
        check "\"$one\" is no account" "$(typed box "$one" 22) $(use n box "$one")" "account account"
    done
    for one in 0 65536 -1 1x " 22" 222222; do check "\"$one\" is no port" "$(typed box anna "$one")" port; done
    for one in "" "*" "a b" "!x" -x "a?" "a,b" 'x\nHost *'; do check "\"$one\" is no name" "$(use "$one" box anna)" hostname; done
    check "and nothing was written" "$(ls "$S" | grep -c mgem) $(cat "$S/config" | wc -l)" "0 2"
    # The computer that a key is used for.
    chmod 644 "$S/config"; before="$(cat "$S/config")"
    check "the line that this needs is asked about" "$(use box 192.0.2.7 anna) $(ls "$S" | grep -c mgem)" "line 0"
    check "with a yes it is written" "$(use box 192.0.2.7 anna '"agreed": true')" done
    check "first in the settings, and all else is as it was" "$(cat "$S/config")" "Include config_mgem
$before"
    check "with the rights that it had" "$(stat -c %a "$S/config" "$S/config_mgem" | paste -sd' ')" "644 600"
    check "ssh takes it so" "$(leads box)" " anna 192.0.2.7 22 yes ~/.ssh/k"
    check "the key is told with it" "$(of k 'k["hosts"]')" "['box']"
    check "another one needs no question, and has its port" "$(KEY="my key" use two box.example.org bo '"port": "2222"') $(leads two)" \
        "done  bo box.example.org 2222 yes ~/.ssh/my key"
    printf '\n# mine\nHost three two\n User x\n' >> "$S/config_mgem"
    check "what was said of a computer is said anew, and nothing else is lost" \
        "$(use box box.example.org cee) $(leads box)$(leads two | cut -d' ' -f2) $(grep -c 'Host box' "$S/config_mgem") $(grep -c 'Host three two' "$S/config_mgem")" \
        "done  cee box.example.org 22 yes ~/.ssh/kbo 1 1"
    check "the line is there once" "$(grep -c Include "$S/config")" 1
    printf 'Host x\nInclude config_mgem\n' > "$S/config"
    check "one that counts for a single computer is not enough" "$(use box box.example.org cee)" line
    printf 'User root\nInclude config_mgem\n' > "$S/config"
    check "nor one after something that would come first" "$(use box box.example.org cee)" line
    but() { ask 'a["but"]' "{\"do\": \"use\", \"id\": \"$(of k 'k["id"]')\", \"name\": \"$1\", \"address\": \"box.example.org\", \"account\": \"cee\", \"agreed\": true}"; }
    printf 'Host *\n Port 2222\n' > "$S/config"
    check "the usual port is written too" "$(but box) $(leads box | cut -d' ' -f4)" "{} 22"
    printf 'Include first\nInclude config_mgem\n' > "$S/config"; printf 'Port 99\nUser root\nHostName other\n' > "$S/first"
    check "what a file before it says is told" "$(but box)" "{'address': 'other', 'account': 'root', 'port': '99'}"
    printf 'Nonsense yes\n' >> "$S/config"
    check "and that ssh does not take its settings" "$(but box | grep -c 'Bad configuration option: nonsense')" 1
    chmod 400 "$S/config_mgem"; before="$(md5sum < "$S/config_mgem")"
    check "MGEM's own file without the right to write stays too" "$(use box other.example.org cee) $(md5sum < "$S/config_mgem")" \
        "readonly $before"
    chmod 666 "$S/config_mgem"; rm "$S/first"; echo "Include config_mgem" > "$S/config"
    check "others cannot write in what MGEM writes, which ssh would not take" \
        "$(use box other.example.org cee) $(stat -c %a "$S/config_mgem")" "done 644"
    check "without a folder in memory no key is put anywhere" \
        "$(XDG_RUNTIME_DIR= aim '"address": "box", "account": "anna", "port": "22"')" placeless
    rm "$S/config_mgem"; printf 'User x\n' > "$S/config"; chmod 400 "$S/config"; before="$(md5sum < "$S/config")"
    check "settings without the right to write stay as they are" "$(use box box.example.org cee '"agreed": true') $(md5sum < "$S/config") $(ls "$S" | grep -c mgem)" "readonly $before 0"
    rm -f "$S/config"
    printf 'Include config_*\n' > "$S/config"
    check "one with a pattern is" "$(use box box.example.org cee)" done
    rm "$S/config" "$S/config_mgem"
    check "without settings they are made" "$(use box box.example.org cee '"agreed": true') $(leads box | cut -d' ' -f2) $(stat -c %a "$S/config")" "done cee 600"
    mkdir "$HOME/dotfiles"; mv "$S/config" "$HOME/dotfiles/c"; ln -s "$HOME/dotfiles/c" "$S/config"; echo "Host y" > "$HOME/dotfiles/c"
    check "settings that are a link stay one" "$(use box box.example.org cee '"agreed": true') $(readlink "$S/config") $(head -n 1 "$HOME/dotfiles/c")" \
        "done $HOME/dotfiles/c Include config_mgem"
    # Rights.
    chmod 644 "$S/k"
    check "a key that others can read can be closed, and not be put anywhere" "$(of k '" ".join(k["actions"][:2]), "put" in k["actions"]')" "('close use', False)"
    check "closing it does" "$(act close k) $(stat -c %a "$S/k") $(of k 'k["exposed"], k["actions"][0]')" "done 600 (False, 'put')"
    chmod 770 "$S"; echo > "$S/authorized_keys"; chmod 666 "$S/authorized_keys"
    check "a folder where others can write is told" "$(ask 'a["open"]' '{"do": "list"}')" True
    check "and closed, with what is in it" "$(ask 'a.get("problem", "done")' '{"do": "enclose"}') $(stat -c %a "$S" "$S/authorized_keys" | paste -sd' ') $(ask 'a["open"]' '{"do": "list"}')" \
        "done 750 644 False" ;;
rename)
    [ ! -e /home/dev/.ssh ] || { echo "FAIL there is a folder already"; exit 1; }
    ln -s "$S" /home/dev/.ssh; new_ssh_key k Kim; new_ssh_key other Other; cp "$S/k.pub" "$S/k-cert.pub"; mkdir "$S/work"
    cp "$S/other" "$S/work/k"; cp "$S/other.pub" "$S/work/k.pub"
    what() { ask "$2" "{\"do\": \"renaming\", \"id\": \"$(of "${KEY:-k}" 'k["id"]')\", \"file\": \"$1\"}"; }
    mark() { what "$1" 'a["mark"]'; }
    rename() { act rename "${KEY:-k}" "\"file\": \"$1\", \"mark\": \"${2-$(mark "$1")}\""; }
    lay() { printf '%s\n' '# k' 'Host a' "  IdentityFile   ~/.ssh/k   # k" ' identityfile="%d/.ssh/k.pub"' "IdentityFile $S/k" \
        'CertificateFile ~/.ssh/k-cert.pub' 'IdentityFile ~/.ssh/work/k' 'IdentityFile ~/.ssh/other' 'IdentityFile ~/.ssh/k%h' 'Match all' 'Include more' > "$S/config"
        printf 'Host b\r\n\tIdentityFile ~/.ssh/k\r\n' > "$S/more"; }
    lay; before="$(cat "$S/config")"
    check "a new name says which files it changes" "$(what new 'a["moves"]')" "[['k', 'new'], ['k.pub', 'new.pub'], ['k-cert.pub', 'new-cert.pub']]"
    check "and which lines" "$(what new '[(line["file"].split("/")[-1], line["numbers"]) for line in a["lines"]]')" \
        "[('config', [3]), ('config', [4]), ('config', [5]), ('config', [6]), ('more', [2])]"
    check "with what they become" "$(what new 'a["lines"][0]["was"] + "|" + a["lines"][0]["becomes"]')" \
        "IdentityFile   ~/.ssh/k   # k|IdentityFile   ~/.ssh/new   # k"
    check "asking changes nothing" "$(cat "$S/config" | md5sum) $(ls "$S" | grep -c new)" "$(md5sum <<< "$before") 0"
    old="$(mark new)"; echo "IdentityFile ~/.ssh/k" >> "$S/config"
    check "nor does a yes to something else than what it changes now" "$(rename new "$old") $(ls "$S" | grep -c new)" "resettled 0"
    check "a line that may name it is told, and stays" \
        "$(what new '[(line["number"], line["line"]) for line in a["doubtful"]], a["usual"]')" \
        "([(9, 'IdentityFile ~/.ssh/k%h')], False)"
    lay; secret="$(sum k)"
    check "it is renamed" "$(rename new) $(there)" "done config more new new-cert.pub new.pub other other.pub work"
    check "with the lines" "$(cat "$S/config")" "$(printf '%s\n' '# k' 'Host a' "  IdentityFile   ~/.ssh/new   # k" ' identityfile="%d/.ssh/new.pub"' \
        "IdentityFile $S/new" 'CertificateFile ~/.ssh/new-cert.pub' 'IdentityFile ~/.ssh/work/k' 'IdentityFile ~/.ssh/other' 'IdentityFile ~/.ssh/k%h' 'Match all' 'Include more')"
    check "and the ends of lines as they were" "$(od -c "$S/more" | grep -o '\\r' | wc -l)$(ssh -T -G b < /dev/null | grep -c 'identityfile ~/.ssh/new$')" 21
    check "the key is the same" "$(sum new) $(opens new "one word")" "$secret open"
    KEY=new
    check "a name with a blank and a sign is written so that ssh takes it" "$(rename "a 50% key") $(ssh -T -G b | grep -c "^identityfile ~/.ssh/a 50% key\$\|^identityfile ~/.ssh/a 50%% key\$")" "done 1"
    check "and is found by its lines again" "$(of "a 50% key" 'k["hosts"]')" "['a', 'b']"
    KEY="a 50% key"
    for one in other config known_hosts config_mgem "a/b" "-x" "" ".x" "x.pub"; do
        check "\"$one\" is refused" "$(what "$one" 'a.get("problem") is not None')" True
    done
    KEY=work/k
    check "a key in a folder stays in it" "$(rename z) $(ls "$S/work" | paste -sd' ') $(grep -c 'work/z' "$S/config")" "done z z.pub 1"
    # Links, and a public part of another key.
    KEY=l; mkdir "$HOME/kept"; new_ssh_key l Lee; mv "$S/l" "$S/l.pub" "$HOME/kept"; ln -s "$HOME/kept/l" "$S/l"; ln -s "$HOME/kept/l.pub" "$S/l.pub"
    printf 'IdentityFile ~/.ssh/l.pub\nIdentityFile ~/.ssh/l\nIdentityFile %s/kept/l\n' "$HOME" > "$S/config"
    check "links get the new name, both of them" "$(rename m) $(readlink "$S/m" "$S/m.pub" | xargs -n 1 basename | paste -sd' ') $(ls "$S" | grep -c '^l')" "done l l.pub 0"
    check "and the lines that name them" "$(cat "$S/config")" "$(printf 'IdentityFile ~/.ssh/m.pub\nIdentityFile ~/.ssh/m\nIdentityFile %s/kept/l' "$HOME")"
    KEY=p; new_ssh_key p Pia; cp "$S/other.pub" "$S/p.pub"; printf 'IdentityFile ~/.ssh/p.pub\nIdentityFile ~/.ssh/p\n' > "$S/config"
    check "the public part of another key keeps its name" "$(rename q) $(ls "$S" | grep '^[pq]' | paste -sd' ') $(paste -sd' ' "$S/config")" \
        "done p.pub q IdentityFile ~/.ssh/p.pub IdentityFile ~/.ssh/q"
    KEY=q; printf 'IdentityFile ~/.ssh/q.pub\nIdentityFile ~/.ssh/q\n' > "$S/config"
    check "a line for a public part that is not there stays" "$(rename p2) $(paste -sd' ' "$S/config")" "done IdentityFile ~/.ssh/q.pub IdentityFile ~/.ssh/p2"
    KEY=p2; ln -s p2 "$S/away"
    check "a key that a link here leads to is not renamed" "$(what p3 'a["problem"], a["name"]')" "('pointed', 'away')"
    rm "$S/away"; ln -s "$S/p2" "$HOME/kept/far"; echo "IdentityFile $HOME/kept/far" > "$S/config"
    check "nor one that the settings name by a link from elsewhere" "$(what p3 'a["problem"]') $(ls "$S" | grep -c p3)" "pointed 0"
    # What fails half way.
    rm "$S/config" "$S/more"; new_ssh_key k2 K; echo "IdentityFile ~/.ssh/k2" > "$S/config"; before="$(cd "$S" && md5sum k2 k2.pub config)"
    fails() { inside "$@" <<'PY'
real = getattr(os, sys.argv[2])
count = [0]
def once(*all, **more):
    count[0] += 1
    if count[0] == int(sys.argv[3]):
        raise OSError(5, "made up")
    return real(*all, **more)
pair = next(pair for pair in ssh.everything() if pair.name == "k2")
told = ssh.renaming(pair.id, "k3")
setattr(os, sys.argv[2], once)
try:
    ssh.rename(pair.id, "k3", told["mark"])
    print("done")
except keeping.Refused as error:
    print(error)
PY
    }
    for one in "link 1" "link 2" "replace 1" "replace 2" "unlink 1" "unlink 2"; do
        check "when \"$one\" fails all is as before" "$(fails $one) $(ls "$S" | grep -c k3) $(cd "$S" && md5sum k2 k2.pub config) $(leftovers)" "unwritten 0 $before 0"
    done
    # What is ended half way, at each call that changes a file, by a signal or outright.
    ended() { inside "$@" <<'PY' > /dev/null
import signal
wanted, how = int(sys.argv[2]), sys.argv[3]
count = [0]
def counted(real, after):
    def call(*all, **more):
        count[0] += 1
        here = count[0] == wanted
        answer = real(*all, **more) if after or not here else None
        if here and how == "outright":
            os.kill(os.getpid(), signal.SIGKILL)
        if here:
            sys.exit(1)
        return answer
    return call
pair = next(pair for pair in ssh.everything() if pair.name == "k2")
told = ssh.renaming(pair.id, "k3")
for name in ("link", "replace", "unlink"):
    setattr(os, name, counted(getattr(os, name), sys.argv[4] == "after"))
ssh.rename(pair.id, "k3", told["mark"])
PY
    }
    printf 'Include more\nIdentityFile ~/.ssh/k2\n' > "$S/config"; echo "IdentityFile ~/.ssh/k2.pub" > "$S/more"
    was="$(cat "$S/k2")"; mkdir "$HOME/before"; cp -a "$S/k2" "$S/k2.pub" "$S/config" "$S/more" "$HOME/before"
    for how in signal outright; do for when in before after; do
        found=""
        # A note, two links, two files of settings, and three files that go.
        for step in $(seq 8); do
            rm -f "$S"/k[23] "$S"/k[23].pub; cp -a "$HOME/before/." "$S"
            ended "$step" "$how" "$when" 2> /dev/null
            found+="$(ask '" ".join(k["file"] for k in a["keys"] if k["file"][:1] == "k")' '{"do": "list"}') $(
                cat "$S/config" "$S/more" | grep -o 'k[23].*' | paste -sd' ') $(ls -A "$S" | grep -c '^k[23]\|renaming')|"
        done
        first="k3 k3 k3.pub 2|"; [ $when = after ] || first="k2 k2 k2.pub 2|"
        check "a new name that is ended $how $when any step is given when keys are read next" "$found" \
            "$first$(printf 'k3 k3 k3.pub 2|%.0s' $(seq 7))"
    done; done
    check "and the key is the same" "$(cat "$S/k3")" "$was"
    # What is begun and cannot be finished.
    again() { rm -f "$S"/k[23] "$S"/k[23].pub "$S/.mgem-renaming"; cp -a "$HOME/before/." "$S"; ended "$@" 2> /dev/null; }
    # Why it is not finished, the files, and what the settings name.
    finished() { ask 'repr(a["unfinished"])' '{"do": "list"}' | tr '\n' ' '
        { ls -A "$S" | grep '^k[23]\|renaming'; cat "$S/config" "$S/more" | grep -o 'k[23].*'; } | paste -sd' '; }
    again 4 signal before; chmod 400 "$S/more"
    check "where the settings cannot be written it is taken back" \
        "$(ask 'len(a["keys"]) > 0' '{"do": "list"}') $(cat "$S/config" "$S/more" | grep -o 'k[23].*' | paste -sd' ') $(
            ls -A "$S" | grep '^k[23]\|renaming' | paste -sd' ')" "True k2 k2.pub k2 k2.pub"
    chmod 600 "$S/more"
    again 4 signal before; { echo "# mine"; cat "$HOME/before/config"; } > "$S/config"
    check "settings that were edited since keep that, and get the new name" \
        "$(ask 'len(a["keys"]) > 0' '{"do": "list"}') $(paste -sd'|' "$S/config")" \
        "True # mine|Include more|IdentityFile ~/.ssh/k3"
    again 4 signal before; rm "$S/k2" "$S/k2.pub"; cp "$S/other" "$S/k2"
    check "another key that got the old name meanwhile stays, and the settings name it" \
        "$(finished) $(cmp "$S/other" "$S/k2" && echo same)" "'' k2 k3 k3.pub k2 k2.pub same"
    again 2 signal before; cp "$S/k2" "$HOME/anew"; rm "$S/k2"; mv "$HOME/anew" "$S/k2"
    check "a file that was written anew since gets the name that the settings get" "$(finished)" "'' k3 k3.pub k3 k3.pub"
    again 2 signal before; rm "$S/k2" "$S/k2.pub"
    check "where the key was deleted since the settings stay" "$(finished)" "'' k2 k2.pub"
    again 8 signal before
    check "a name that was given is not taken back by what is written in the file since" \
        "$(cp "$S/k3" "$HOME/anew"; rm "$S/k3"; mv "$HOME/anew" "$S/k3"; finished)" "'' k3 k3.pub k3 k3.pub"
    # Notes of others, or that say something else.
    note() { rm -rf "$S/.mgem-renaming"; echo "$1" > "$S/.mgem-renaming"; }
    good='{"old": "k2", "new": "k3", "beside": [".pub"]}'
    fresh() { rm -rf "$S"/k[23] "$S"/k[23].pub "$S/.mgem-renaming"; cp -a "$HOME/before/." "$S"; }
    untouched="k2 k2.pub k2 k2.pub"
    fresh; note "$good"; chmod 777 "$S"
    check "where others can write in the folder a note is not followed" "$(finished)" "'halfway' .mgem-renaming $untouched"
    check "and that is told of a new name too" "$(KEY=k2 rename k4)" halfway
    chmod 700 "$S"; check "but is when that is closed" "$(finished)" "'' k3 k3.pub k3 k3.pub"
    bad() { # what, and what the note is made with
        fresh; rm -f "$HOME/.profile"; echo "# mine" > "$HOME/.profile"; : > "$S/authorized_keys"; "${@:2}"
        check "$1" "$(finished) $(cat "$HOME/.profile") $(ls "$S/authorized_keys")" \
            "'unfinished' .mgem-renaming $untouched # mine $S/authorized_keys"
    }
    linked() { echo "$good" > "$HOME/note"; ln -s "$HOME/note" "$S/.mgem-renaming"; }
    twice() { rm -f "$HOME/note"; note "$good"; ln "$S/.mgem-renaming" "$HOME/note"; }
    free_to_write() { note "$good"; chmod 666 "$S/.mgem-renaming"; }
    bad "a note that is a link is not followed" linked
    bad "nor one that has another name too" twice
    bad "nor one that others can write" free_to_write
    bad "nor a pipe, which is not waited for" mkfifo "$S/.mgem-renaming"
    bad "nor a folder" mkdir "$S/.mgem-renaming"
    held_open() { mkfifo "$S/.mgem-renaming"; exec 9<> "$S/.mgem-renaming"; }
    bad "nor one that somebody could still write to" held_open; exec 9>&-
    bad "nor one with more brackets than can be read" note "$(printf '[%.0s' $(seq 200000))"
    bad "nor a very long one" note "$good$(printf ' %.0s' $(seq 30000))x"
    bad "nor one with lines of its own" \
        note "{\"moves\": [[\"k2\", \"k9\", 1]], \"lines\": [[\"$HOME/.profile\", 2, \"\", \"id\"]]}"
    while IFS='|' read -r old new beside; do
        bad "nor from $old to $new with $beside" note "{\"old\": \"$old\", \"new\": \"$new\", \"beside\": $beside}"
    done <<'END'
authorized_keys|k9|[]
config|k9|[]
k2|known_hosts|[]
k2|../k9|[]
../k2|../k9|[]
work/../k2|work/../k9|[]
/k2|/k9|[]
.|k9|[]
k2|work/k9|[]
k2||[]
k2|k2|[]
k2|k9.pub|[]
k2|k9|["/../../.profile"]
k2|k9|7
END
    check "what stands in the way of a new name is told" "$(KEY=k2 rename k4)" unfinished
    # Another account's. Only root can give a file away, so what is asked of it is made up.
    fresh; note "$good"
    check "nor is one of another account" "$(inside <<'PY'
real = os.fstat
class Other:
    def __init__(self, facts):
        self.facts = facts
    st_uid = property(lambda self: self.facts.st_uid + 1)
    def __getattr__(self, name):
        return getattr(self.facts, name)
import sshrename
os.fstat = lambda number: Other(real(number))
print(sshrename.settle())
PY
) $(ls "$S/k2")" "unfinished $S/k2"
    rm -f "$S/.mgem-renaming" "$S/authorized_keys"
    # Names that are written in other ways.
    rm -f "$S"/k[23] "$S"/k[23].pub "$S/more"; KEY=dev; new_ssh_key dev Dev; new_ssh_key id_ed25519 Usual
    printf '%s\n' 'IdentityFile ~dev/.ssh/dev' 'IdentityFile ~/.ssh/%u' 'IdentityFile ${HOME}/.ssh/%%u' > "$S/config"
    check "the home folder by the name of its account is known, and what ssh fills in is told" \
        "$(what d2 '[line["becomes"] for line in a["lines"]], [line["line"] for line in a["doubtful"]]')" \
        "(['IdentityFile ~dev/.ssh/d2'], ['IdentityFile ~/.ssh/%u'])"
    check "that ssh does not try the key by itself any more is told" \
        "$(KEY=id_ed25519 what mine 'a["usual"]') $(KEY=id_ed25519 what id_rsa 'a["usual"]')" "True False"
    { echo "Include large"; } > "$S/config"; printf '# %01000d\n' $(seq 1100) > "$S/large"
    check "where a file of the settings is too large nothing is renamed" \
        "$(what d2 'a["problem"]') $(ls "$S" | grep -c '^d2')" "unsearched 0"
    rm "$S/large"; for n in $(seq 60); do echo "Port 22" > "$S/many_$n"; done; echo "Include many_*" > "$S/config"
    check "nor where they are too many" "$(what d2 'a["problem"]')" unsearched ;;
esac
exit "$failed"
