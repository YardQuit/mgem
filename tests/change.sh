#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks qml/Mgem/Files/change.sh, which changes files, in folders made for it. /dev/shm
# stands for another drive. Runs in the container without a session.
set -uo pipefail
failed=0
[ -e /run/.containerenv ] || { echo "This makes and removes files, so it runs only in the container." >&2; exit 2; }
change="${CHANGE:-/mgem/qml/Mgem/Files/change.sh}"
here="$(mktemp -d)" away="$(mktemp -d -p /dev/shm)"

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
uri() { python3 -I -c 'import os, sys, urllib.parse; print("file://" + urllib.parse.quote(os.fsencode(sys.argv[1])))' "$1"; }
# Runs it and says how it ended and what for.
try() { bash "$change" "$@" > /tmp/made 2> /tmp/errors; echo "$?$(grep -v '^%' /tmp/errors | tail -n 1 | sed 's/^/ /')"; }
fresh() { rm -rf "$here" "$away"; mkdir -p "$here/a" "$here/b" "$away"; }
taken="1 There is something with that name already"

fresh
echo one > "$here/a/letter.txt"; echo two > "$here/b/letter.txt"
check "a move never writes over" "$(try bring "$(uri "$here/b")" "$(uri "$here/a/letter.txt")")" "$taken"
check "nor does a copy" "$(try copy "$(uri "$here/b")" "$(uri "$here/a/letter.txt")")" "$taken"
check "nor a new name" "$(cp "$here/a/letter.txt" "$here/b/old"; try rename "$(uri "$here/b/old")" letter.txt | cut -c1)" 1
check "all are as they were" "$(cat "$here/a/letter.txt" "$here/b/letter.txt" "$here/b/old" | xargs)" "one two one"
ln -s /nowhere "$here/b/link"; echo three > "$here/a/link"
check "a link to nothing is not written through" "$(try copy "$(uri "$here/b")" "$(uri "$here/a/link")")" "$taken"
mkdir "$here/a/box" "$here/b/box"; echo four > "$here/a/box/in"
check "folders are not mixed" "$(try bring "$(uri "$here/b")" "$(uri "$here/a/box")") $(ls "$here/b/box")" "$taken "

fresh
mkdir -p "$here/a/box/deep"; echo one > "$here/a/box/deep/in"; ln -s ../in "$here/a/box/deep/link"; chmod 555 "$here/a/box/deep"
check "a folder is brought to another drive" "$(try bring "$(uri "$away")" "$(uri "$here/a/box")")" 0
check "as a copy, links as links" "$(cat "$away/box/deep/in") $(readlink "$away/box/deep/link") $(ls "$here/a")" "one ../in box"
check "it is named" "$(cat /tmp/made)" "file://$away/box"
check "nothing else is left there" "$(ls -A "$away")" box
check "on the same drive it is moved" "$(try bring "$(uri "$here/b")" "$(uri "$here/a/box")") $(ls "$here/a") $(ls "$here/b")" "0  box"
chmod 755 "$here/b/box/deep"; chmod -R u+w "$away/box"
check "a folder does not go into itself" "$(try copy "$(uri "$away/box/deep")" "$(uri "$away/box")")" \
    "1 A folder cannot be put into itself"
ln -s "$away/box/deep" "$here/way"
check "nor by a link" "$(try bring "$(uri "$here/way")" "$(uri "$away/box")")" "1 A folder cannot be put into itself"
mkdir "$away/box2"
check "a name that only begins the same is no hindrance" "$(try bring "$(uri "$away/box2")" "$(uri "$away/box")")" 0

fresh
echo one > "$here/a/letter.txt"; mkdir "$here/a/v1.2"
check "in its own folder it stays" "$(try bring "$(uri "$here/a")" "$(uri "$here/a/letter.txt")") $(ls "$here/a" | xargs)" "0 letter.txt v1.2"
try copy "$(uri "$here/a")" "$(uri "$here/a/letter.txt")" "$(uri "$here/a/v1.2")" "$(uri "$here/a/letter.txt")" > /dev/null
check "a copy there gets a number" "$(ls "$here/a" | paste -sd,)" "letter (2).txt,letter (3).txt,letter.txt,v1.2,v1.2 (2)"

fresh
names=(-rf "a b  c" 'q"u'\''o$te`d`' '%41%' 'back\x41slash\n' $'line\nend\n' "smörgås" $'\xff\xfe' '*' '~' '#1?a=b' ' ' .hidden '$(touch owned)' ';x')
for name in "${names[@]}"; do echo "$name" > "$here/a/$name"; done
good=0
for name in "${names[@]}"; do
    [ "$(try bring "$(uri "$here/b")" "$(uri "$here/a/$name")")" = 0 ] && [ -f "$here/b/$name" ] && [ ! -e "$here/a/$name" ] \
        && [ "$(try copy "$(uri "$away")" "$(uri "$here/b/$name")")" = 0 ] && cmp -s "$here/b/$name" "$away/$name" \
        && good=$((good + 1)) || echo "not: $name"
done
check "odd names" "$good" "${#names[@]}"
check "a name that looks like an option" "$(try rename "$(uri "$here/b/a b  c")" "--help") $(ls "$here/b/--help" | xargs basename -a --)" "0 --help"
check "names with a path in them are refused" "$(try rename "$(uri "$here/b/~")" "../x" | cut -c1)$(try rename "$(uri "$here/b/~")" ".." | cut -c1)$(try rename "$(uri "$here/b/~")" "" | cut -c1)" 111

fresh
check "a new folder" "$(try folder "$(uri "$here/a")" "New folder") $(cat /tmp/made)" "0 file://$here/a/New%20folder"
try folder "$(uri "$here/a")" "New folder" > /dev/null
check "a second one gets a number" "$(ls "$here/a" | paste -sd,)" "New folder,New folder 2"
echo one > "$here/a/f"; chmod 555 "$here/b"
check "a folder that is closed says so" "$(try copy "$(uri "$here/b")" "$(uri "$here/a/f")") / $(try folder "$(uri "$here/b")" x)" \
    "1 Permission denied / 1 Permission denied"
chmod 755 "$here/b"; chmod 555 "$here/a"
check "a move that may not is no copy" "$(try bring "$(uri "$here/b")" "$(uri "$here/a/f")") $(ls "$here/b")" "1 Permission denied "
chmod 755 "$here/a"
mkdir "$here/a/closed"; echo x > "$here/a/closed/one"; echo y > "$here/a/closed/two"; chmod 000 "$here/a/closed/two"
check "a copy that fails leaves nothing" "$(try copy "$(uri "$away")" "$(uri "$here/a/closed")") $(ls -A "$away")" "1 Permission denied "
check "other places are refused" "$(try copy "$(uri "$here/b")" "https://example.org/x" | cut -c1)$(try copy "$(uri "$here/b")" "file:///etc/%00" | cut -c1)$(try copy "$(uri "$here/b")" "file://host/etc/passwd" | cut -c1)" 111
check "an option is no file" "$(try trash --empty)$(try restore --help)" "1 That is no file1 That is no file"
check "a full or closed drive is named" "$(try copy "file:///sys" "$(uri "$here/a")" | cut -c1-2)" "1 "
check "a file that is gone" "$(try bring "$(uri "$here/b")" "$(uri "$here/a/none")")" "1 The file is gone"

fresh
# Somebody else in a shared folder puts a link to the person's own folder in the place of the hidden one.
swap='part="$(ls -d "$FOLDER"/.mgem-part-*)"; mv "$part" "$FOLDER/aside"; ln -s "$VICTIM" "$part"'
mkdir "$here/bin" "$here/own"; echo mine > "$here/own/letter.txt"; echo key > "$here/own/key"; chmod 400 "$here/own/key"
echo theirs > "$here/a/letter.txt"
export FOLDER="$away" VICTIM="$here/own"
mine() { echo "$(cat "$here/own/letter.txt") $(stat -c %a "$here/own/key") $(ls "$here/own" | xargs)"; }
printf '#!/bin/bash\n/usr/bin/mktemp "$@" || exit; case "$*" in *mgem-part*) %s ;; esac\n' "$swap" > "$here/bin/mktemp"
chmod +x "$here/bin/mktemp"
PATH="$here/bin:$PATH" bash "$change" copy "$(uri "$away")" "$(uri "$here/a/letter.txt")" > /dev/null 2>&1
check "a hidden folder that was swapped at once" "$? $(mine)" "1 mine 400 key letter.txt"
for ending in "exec /usr/bin/cp" "exit 1; :"; do
    rm -rf "$away" "$here/bin"; mkdir "$away" "$here/bin"
    printf '#!/bin/bash\n%s\n%s "$@"\n' "$swap" "$ending" > "$here/bin/cp"; chmod +x "$here/bin/cp"
    PATH="$here/bin:$PATH" bash "$change" copy "$(uri "$away")" "$(uri "$here/a/letter.txt")" > /dev/null 2>&1
    check "or during the copy ($ending)" "$(mine)" "mine 400 key letter.txt"
done

fresh
mkdir "$here/bin" "$here/own"; echo mine > "$here/own/letter.txt"; echo key > "$here/own/key"; chmod 400 "$here/own/key"
printf '#!/bin/bash\n/usr/bin/mktemp "$@" || exit; case "$*" in *mgem-part*) PATH=/usr/bin; %s ;; esac\n' "$swap" > "$here/bin/mktemp"
printf '#!/bin/bash\nkill "$PPID"\n' > "$here/bin/ls"; chmod +x "$here"/bin/*
echo theirs > "$here/a/f"
PATH="$here/bin:$PATH" bash "$change" copy "$(uri "$away")" "$(uri "$here/a/f")" > /dev/null 2>&1
check "stopped as it finds out, it empties nothing" "$(mine)" "mine 400 key letter.txt"

fresh
mkdir "$here/bin"; echo x > "$here/a/f"; chmod 644 "$here/a/f"
printf '#!/bin/bash\ncase "$*" in *=mode*) echo half > f; echo "cp: preserving permissions for f: Operation not supported" >&2; exit 1 ;; esac\nexec /usr/bin/cp "$@"\n' > "$here/bin/cp"
chmod +x "$here/bin/cp"
PATH="$here/bin:$PATH" bash "$change" copy "$(uri "$here/b")" "$(uri "$here/a/f")" > /dev/null
check "a drive without lists of who may gets it for the owner" "$? $(cat "$here/b/f") $(stat -c %a "$here/b/f")" "0 x 600"

fresh
mkdir -m 555 "$here/a/closed"; echo x > "$here/a/secret"; chmod 4710 "$here/a/secret"
check "rights are kept but for setuid" "$(try bring "$(uri "$away")" "$(uri "$here/a/closed")" "$(uri "$here/a/secret")") $(stat -c %a "$away/closed" "$away/secret" | xargs)" "0 555 710"
if command -v setfacl > /dev/null && setfacl -m u:1:r "$here/a/secret" 2> /dev/null; then
    rm "$away/secret"; try copy "$(uri "$away")" "$(uri "$here/a/secret")" > /dev/null
    check "and so are lists of who may" "$(getfacl -c "$away/secret" 2> /dev/null | xargs)" "$(getfacl -c "$here/a/secret" 2> /dev/null | xargs)"
fi

fresh
echo one > "$here/a/f"; mkdir "$here/bin"; printf '#!/bin/bash\nexec sleep 5\n' > "$here/bin/cp"; chmod +x "$here/bin/cp"
PATH="$here/bin:$PATH" bash "$change" copy "$(uri "$here/b")" "$(uri "$here/a/f")" & job=$!
sleep 0.5; before=$SECONDS; kill "$job"; wait "$job" 2> /dev/null
check "a slow copy stops at once" "$([ $((SECONDS - before)) -lt 3 ] && echo yes) $(ls -A "$here/b")" "yes "

fresh
# What a trash says of itself. The one of a stick can say anything.
mkdir -p "$here/bin" "$away/.Trash/files"
printf '#!/bin/bash\ncase "$1" in info) cat "$SAID" ;; *) echo "$@" >> "$SAID.done" ;; esac\n' > "$here/bin/gio"; chmod +x "$here/bin/gio"
export SAID="$here/said"
back() { printf 'uri: x\n  standard::target-uri: %s\n  trash::orig-path: %s\n' "$1" "$2" > "$SAID"; rm -f "$SAID.done"
    PATH="$here/bin:$PATH" bash "$change" restore trash:///x 2>&1 | grep -v "^%"; [ -e "$SAID.done" ] && echo restored; }
other="It says it was on another drive, so it is not put back"
check "a file goes back on its own drive" "$(back "$(uri "$away/.Trash/files/x")" "$away/gone/sm\\xc3\\xb6r/x")" restored
check "but a stick puts none in the home folder" "$(back "$(uri "$away/.Trash/files/x")" "$here/.config/autostart/x")" "$other"
ln -s "$here" "$away/way"
check "nor by a link" "$(back "$(uri "$away/.Trash/files/x")" "$away/way/x") $(back "$(uri "$away/.Trash/files/x")" "$away/../..$here/x")" "$other $other"

fresh
echo one > "$here/a/one.txt"; echo two > "$here/a/two.txt"; echo mine > "$here/b/one.txt"
check "a name that is taken does not hold up the others" "$(try bring "$(uri "$here/b")" "$(uri "$here/a/one.txt")" "$(uri "$here/a/two.txt")") $(cat "$here/a/one.txt" "$here/b/one.txt" "$here/b/two.txt" | xargs)" \
    "1 1 of 2 were left out, such as one.txt: There is something with that name already one mine two"
echo three > "$here/a/three.txt"
check "nor one that is gone, nor a folder into itself" "$(try bring "$(uri "$here/b")" "$(uri "$here/a/gone")" "$(uri "$here/b")" "$(uri "$here/a/three.txt")") $(ls "$here/b" | xargs)" \
    "1 2 of 3 were left out, such as gone: The file is gone one.txt three.txt two.txt"

fresh
head -c 1500M /dev/zero > "$here/a/big" 2> /dev/null
bash "$change" copy "$(uri "$here/b")" "$(uri "$here/a/big")" & job=$!
for _ in $(seq 100); do ls -A "$here/b" | grep -q part && break; sleep 0.01; done
seen="$(ls -A "$here/b" | grep -c part)"
kill "$job"; wait "$job" 2> /dev/null; sleep 0.3
check "a copy that is stopped leaves nothing" "$seen $(ls -A "$here/b") $(stat -c %s "$here/a/big")" "1  1572864000"

mkdir "$here/a/many"; (cd "$here/a/many" && seq 40000 | xargs touch)
bash "$change" copy "$(uri "$here/b")" "$(uri "$here/a/many")" 2> /dev/null & job=$!
for _ in $(seq 200); do [ "$(find "$here/b" 2> /dev/null | wc -l)" -gt 15000 ] && break; sleep 0.01; done
kill "$job"; sleep 0.02; kill "$job" 2> /dev/null; wait "$job" 2> /dev/null
check "nor one that is stopped twice" "$(find "$here/b" -mindepth 1 | wc -l)" 0
rm -rf "$here/a/many" "$here/b"; mkdir "$here/b"

# A cp that writes as slowly as a stick does.
mkdir "$here/bin"
cat > "$here/bin/cp" <<'SH'
#!/bin/bash
from="${@: -2:1}"
for _ in 1 2 3 4; do head -c 2500000 "$from" >> "./${from##*/}"; cat "$from" | head -c 2500000; sleep 0.7; done > /dev/null
SH
chmod +x "$here/bin/cp"; rm -rf "$here/a/big"
for name in one two; do head -c 10000000 /dev/zero > "$here/a/$name"; done
PATH="$here/bin:$PATH" bash "$change" copy "$(uri "$here/b")" "$(uri "$here/a/one")" "$(uri "$here/a/two")" > "$here/said" 2> "$here/progress"
grep -o '^% [0-9]*' "$here/progress" | cut -c3- > "$here/percent"
check "a long copy says how far it is" "$([ "$(wc -l < "$here/percent")" -ge 3 ] && sort -nc "$here/percent" && [ "$(tail -n 1 "$here/percent")" -le 99 ] && echo yes)" yes
check "apart from the files it has made" "$(wc -l < "$here/said") $(tail -n 1 "$here/said")" "2 file://$here/b/two"
check "and leaves no notes and no watcher" "$(ls -d /tmp/tmp.*/errors 2> /dev/null) $(cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ' | grep -c 'Files/[c]hange.sh')" " 0"
PATH="$here/bin:$PATH" bash "$change" copy "$(uri "$here/a")" "$(uri "$here/a/one")" > /dev/null 2>&1 & job=$!
sleep 1.5; kill -9 "$job"; wait "$job" 2> /dev/null; sleep 3
check "nor a watcher when it is killed outright" "$(cat /proc/[0-9]*/cmdline 2> /dev/null | tr '\0' ' ' | grep -c 'Files/[c]hange.sh')" 0
rm -rf "$here" "$away"
exit "$failed"
