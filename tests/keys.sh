#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks how the keys for logging in by SSH are changed, in a home folder made for it.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
failed=0
check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
HOME="$(mktemp -d)"; export HOME
trap 'rm -r "$HOME"' EXIT
keys() { # what, and a line to add or the key to remove
    case "$1" in
    add | look) printf '%s' "$2" | python3 -I /mgem/qml/Mgem/Ssh/keys.py "$1" 2>&1 ;;
    *) python3 -I /mgem/qml/Mgem/Ssh/keys.py "$@" 2>&1 ;;
    esac
}
of_line() { keys look "$(cat "$HOME/$1.pub")" | python3 -c "import json, sys; print(json.load(sys.stdin)[sys.argv[1]])" "$2"; }
field() { keys list | python3 -c "import json, sys; print(*(key[sys.argv[1]] for key in json.load(sys.stdin)['keys']), sep=',')" "$1"; }
odd() { keys list | python3 -c "import json, sys; print(json.load(sys.stdin)['odd'])"; }
file="$HOME/.ssh/authorized_keys"
for name in one two three; do ssh-keygen -q -t ed25519 -N "" -C "$name's key" -f "$HOME/$name"; done
key() { cut -d ' ' -f 2 "$HOME/$1.pub"; }
names() { field name; }

check "no file, no keys" "$(names)" ""
check "a key is added" "$(keys add "$(cat "$HOME/one.pub")") $(names)" " one's key"
check "for nobody else to read" "$(stat -c %a "$HOME/.ssh" "$file" | xargs)" "700 600"
check "its fingerprint is shown" "$(field print)" "$(ssh-keygen -lf "$HOME/one.pub" | cut -d ' ' -f 2)"
check "the same is not added twice" "$(keys add "$(cat "$HOME/one.pub")") $(grep -c . "$file")" "That key is there already 1"
check "a private key is refused" "$(keys add "$(cat "$HOME/two")")" "That is no public key"
check "a line can be looked at first" \
    "$(of_line two name) $(of_line two print) $(names)" \
    "two's key $(ssh-keygen -lf "$HOME/two.pub" | cut -d ' ' -f 2) one's key"
check "a line can be as long as that of a large key" \
    "$(ssh-keygen -q -t rsa -b 8192 -N "" -C large -f "$HOME/large"; of_line large bits)" 8192
check "a broken one too" "$(keys add "ssh-ed25519 AAAAnonsense x")" "That is no public key"
check "and options before it" "$(keys add "command=\"rm -r x\" $(cat "$HOME/two.pub")")" "That is no public key"
check "and a second line" "$(keys add "$(cat "$HOME/two.pub")
$(cat "$HOME/three.pub")") $(grep -c . "$file")" "That is no public key 1"

printf '# a remark\nfrom="10.0.0.1",command="echo hi there" %s\n%s' "$(cat "$HOME/two.pub")" "#$(cat "$HOME/three.pub")" >> "$file"
chmod 640 "$file"
check "one with options is listed, one behind a # is not" "$(names)" "one's key,two's key"
keys add "$(cat "$HOME/three.pub")"
check "a last line without an end is no trouble" "$(names)" "one's key,two's key,three's key"
keys remove "$(key two)"
check "one is removed, with its options" "$(names) $(grep -c "echo hi" "$file")" "one's key,three's key 0"
check "remarks stay, and the rights" "$(grep -c '^#' "$file") $(stat -c %a "$file")" "2 640"
keys remove "$(key one)"; keys remove "$(key three)"
mkdir "$HOME/kept"; mv "$file" "$HOME/kept/keys"; ln -s "$HOME/kept/keys" "$file"
keys add "$(cat "$HOME/one.pub")"
check "a link stays a link" "$([ -L "$file" ] && names) $(ls -A "$HOME/.ssh" "$HOME/kept" | grep -c 'keys\..')" "one's key 0"
check "what is no key removes nothing" "$(keys remove "") $(names)" "That key is not there one's key"

rm -r "$HOME/.ssh" "$HOME/kept"; mkdir -m 700 "$HOME/.ssh"
printf 'command="echo #1 \\"x y\\"",no-pty %s\n%s %s\nnonsense here\n%s caf\xe9\r\n# %s\n' "$(cat "$HOME/one.pub")" \
    "$(cut -d ' ' -f 1,2 "$HOME/two.pub")" "$(cat "$HOME/three.pub")" "$(cut -d ' ' -f 1,2 "$HOME/three.pub")" "$(cat "$HOME/one.pub")" > "$file"
check "the first key of a line counts, also after a # between quotes" "$(field key)" "$(key one),$(key two),$(key three)"
check "a line that cannot be read is told of" "$(odd)" 1
check "options are told of" "$(field options)" 'command="echo #1 \"x y\"",no-pty,,'
keys remove "$(key three)"; keys remove "$(key one)"
check "a line of another system is removed, a remark with the key is not" "$(field key) $(grep -c "^# ssh" "$file") $(odd)" "$(key two) 1 1"
if [ "$(id -u)" != 0 ]; then
    before="$(sha256sum < "$file")"; chmod 000 "$file"
    said="$(keys add "$(cat "$HOME/one.pub")"; keys remove "$(key two)"; keys list)"; chmod 600 "$file"
    check "a file that cannot be read is not lost" "$(sort -u <<< "$said") $([ "$before" = "$(sha256sum < "$file")" ] && echo whole)" \
        "The file with the keys cannot be used: Permission denied whole"
    chmod 400 "$file"; said="$(keys add "$(cat "$HOME/one.pub")"; keys remove "$(key two)")"
    check "nor is one written that has no right to be" "$(sort -u <<< "$said") $([ "$before" = "$(sha256sum < "$file")" ] && echo whole)" \
        "The file with the keys has no right to be written whole"
    chmod 600 "$file"
fi
printf 'command="%s %s\n' "$(printf '\\"%.0s' $(seq 200))" "$(cat "$HOME/one.pub")" > "$file"
check "a quote without an end holds nothing up" "$(timeout 3 python3 -I /mgem/qml/Mgem/Ssh/keys.py list)" '{"keys": [], "odd": 1, "more": false, "account": "dev"}'
rm "$file"
for name in one two three; do keys add "$(cat "$HOME/$name.pub")" & done; wait
check "changes at the same time are all made" "$(names | tr , '\n' | sort | paste -sd,)" "one's key,three's key,two's key"
exit "$failed"
