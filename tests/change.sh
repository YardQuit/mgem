#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Checks qml/Mgem/Files/change.sh, which changes files, in folders made for it. /dev/shm
# stands for another drive. Runs in the container without a session.
set -uo pipefail
failed=0
. "$(dirname "${BASH_SOURCE[0]}")/container.sh" || exit 2
change="${CHANGE:-/mgem/qml/Mgem/Files/change.sh}"
here="$(mktemp -d)" away="$(mktemp -d -p /dev/shm)"

check() {
    if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: $2, not $3"; failed=1; fi
}
uri() { python3 -I -c 'import os, sys, urllib.parse; print("file://" + urllib.parse.quote(os.fsencode(sys.argv[1])))' "$1"; }
# Runs it and says how it ended and what for.
try() { bash "$change" "$@" > /tmp/made 2> /tmp/errors; echo "$?$(grep -v '^[%=] ' /tmp/errors | tail -n 1 | sed 's/^/ /')"; }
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

# /run/user/dev and /dev/shm are mounted in the container, without a UUID.
fresh
echo one > "$here/a/letter.txt"; top=/dev/shm
check "a folder where no drive is mounted gets nothing" \
    "$(try on "" bring "$(uri "$here/b")" "$(uri "$here/a/letter.txt")") $(ls "$here/a" "$here/b" | xargs)" \
    "1 The drive is no longer there $here/a: letter.txt $here/b:"
check "nor does another drive" "$(try on 12AB-34CD bring "$(uri "$top")" "$(uri "$here/a/letter.txt")") $(ls "$top" | grep -c letter)" \
    "1 The drive is no longer there 0"
check "the right one does" "$(try on "" bring "$(uri "$top")" "$(uri "$here/a/letter.txt")") $(cat "$top/letter.txt" /tmp/made | xargs)" \
    "0 one file://$top/letter.txt"
check "without hidden folders" "$(ls -A "$top" | grep -c mgem-part)" 0
rm "$top/letter.txt"; mkdir "$here/bin"; printf '#!/bin/sh\nexit 1\n' > "$here/bin/sync"; chmod +x "$here/bin/sync"
check "what is not written out is not said to be there" \
    "$(PATH="$here/bin:$PATH" try on "" bring "$(uri "$top")" "$(uri "$here/a/letter.txt")") $(wc -c < /tmp/made)" \
    "1 The drive could not be written to 0"
rm "$top/letter.txt"

# A drive that is pulled out in the middle: another folder is there in its place.
for how in bring copy; do
    fresh
    echo one > "$here/a/letter.txt"; mkdir "$here/bin"
    printf '#!/bin/sh\necho\n' > "$here/bin/findmnt"
    printf '#!/bin/sh\ncase "$*" in *%s*) [ -e "$HERE/gone" ] || { mv "$HERE/b" "$HERE/gone"; mkdir "$HERE/b"; } ;; esac\nexec /usr/bin/%s "$@"\n' \
        "$([ "$how" = bring ] && echo '%w' || echo mgem-part)" "$([ "$how" = bring ] && echo stat || echo mktemp)" \
        > "$here/bin/$([ "$how" = bring ] && echo stat || echo mktemp)"
    chmod +x "$here"/bin/*
    check "a drive pulled out in the middle of $how leaves the file" \
        "$(HERE="$here" PATH="$here/bin:$PATH" try on "" "$how" "$(uri "$here/b")" "$(uri "$here/a/letter.txt")") $(ls "$here/a") $(ls -A "$here/b" "$here/gone" | grep -vc ':$\|^$')" \
        "1 The drive is no longer there letter.txt 0"
done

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
sleep 0.5; flock -n "$XDG_RUNTIME_DIR/mgem-copying" true && seen=no || seen=yes
before=$SECONDS; kill "$job"; wait "$job" 2> /dev/null
check "it can be seen that files are copied" "$seen" yes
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

# Told to stop right after the hidden folder is made, before the script has its name.
mkdir -p "$here/bin"; echo small > "$here/a/small"
printf '#!/usr/bin/bash\n/usr/bin/mktemp "$@" || exit\n[[ $* != *mgem-part* ]] || { touch "%s"; sleep 0.5; }\n' "$here/made" > "$here/bin/mktemp"
chmod +x "$here/bin/mktemp"
PATH="$here/bin:$PATH" bash "$change" copy "$(uri "$here/b")" "$(uri "$here/a/small")" 2> /dev/null & job=$!
for _ in $(seq 300); do [ -e "$here/made" ] && break; sleep 0.01; done
seen="$(ls -A "$here/b" | grep -c part)"
kill "$job"; wait "$job" 2> /dev/null; code=$?
check "nor one that is stopped as it begins" "$seen $code $(ls -A "$here/b")" "1 1 "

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

fresh
# What a copy that is killed leaves behind.
mkdir "$here/bin"; echo x > "$here/a/f"
printf '#!/bin/bash\necho half > ./f; echo go > "$READY"; exec sleep 30\n' > "$here/bin/cp"; chmod +x "$here/bin/cp"
export READY="$here/ready"
notes=~/.local/state/mgem/parts
parts() { find "$here/b" "$away" -mindepth 1 -maxdepth 1 -name '.mgem-part-*' | wc -l; }
slow() { # folder
    rm -f "$READY"
    PATH="$here/bin:$PATH" bash "$change" copy "$(uri "$1")" "$(uri "$here/a/f")" > /dev/null 2>&1 & job=$!
    for _ in $(seq 50); do [ -e "$READY" ] && break; sleep 0.05; done
}
# Without its cp it holds nothing any more.
killed() { local cp; cp="$(cat "/proc/$job/task/$job/children")"; kill -9 "$job" $cp; wait "$job" 2> /dev/null; sleep 0.2; }
slow "$here/b"
try tidy > /dev/null
check "a copy that goes on is not tidied away" "$(parts)" 1
killed
check "one that is killed leaves its folder" "$(parts)" 1
check "which is tidied away" "$(try tidy) $(parts) $(ls -A "$notes" | wc -l)" "0 0 0"
slow "$here/b"; killed
try copy "$(uri "$away")" "$(uri "$here/a/f")" > /dev/null
check "or goes with the next copy" "$(parts) $(ls -A "$notes" | wc -l) $(cat "$away/f")" "0 0 x"
slow "$here/b"; killed
mv "$here/b" "$here/unplugged"; try tidy > /dev/null; mv "$here/unplugged" "$here/b"
check "it waits for a drive that is not there" "$(try tidy) $(parts)" "0 0"
renumber() { local note; note="$(echo "$notes"/*)"; { printf '1\0'; tail -z -n +2 "$note"; } > "$here/note"; cp "$here/note" "$note"; }
slow "$here/b"; killed; renumber
check "a drive may number its files anew" "$(try tidy) $(parts)" "0 0"
chmod 777 "$here/b"
slow "$here/b"; killed
part="$(ls -d "$here/b"/.mgem-part-*)"; mv "$part" "$here/b/aside"; mkdir "$here/own"; echo mine > "$here/own/letter"; mv "$here/own" "$part"
check "a folder of one's own with that name is left alone" "$(try tidy) $(cat "$part/letter")" "0 mine"
rm -rf "$part"
slow "$here/b"; killed; renumber
check "in a shared folder it must be the same one" "$(try tidy) $(parts)" "0 1"

fresh
# What somebody else in a shared folder can try.
rm -f "$notes"/*
mkdir "$here/bin"; echo x > "$here/a/f"; chmod 777 "$here/b"
printf '#!/bin/bash\necho half > ./f; echo go > "$READY"; exec sleep 30\n' > "$here/bin/cp"; chmod +x "$here/bin/cp"
own_as_part() { part="$(ls -d "$here/b"/.mgem-part-*)"; rm -r "$part"; mkdir "$part"; echo mine > "$part/letter"; }
slow "$here/b"; killed; own_as_part
note="$(echo "$notes"/*)"; sed -z "1s/^[0-9]*/$(stat -c %i "$part")/" "$note" > "$here/note"; cp "$here/note" "$note"
check "an inode that is used again is not the same folder" "$(try tidy) $(cat "$part/letter")" "0 mine"
rm -rf "$part" "$notes"/*
slow "$here/b"; killed; own_as_part
mkdir "$here/find"; printf '#!/bin/bash\ncase "$*" in *"-maxdepth 0"*) mv "$SHARED" "$SHARED-gone" ;; esac\nexec /usr/bin/find "$@"\n' > "$here/find/find"
chmod +x "$here/find/find"
check "nor is one whose parent is moved away meanwhile" \
    "$(SHARED="$here/b" PATH="$here/find:$PATH" try tidy) $(cat "$here/b-gone/${part##*/}/letter")" "0 mine"
rm -rf "$here/b-gone" "$here/b" "$notes"/*; mkdir "$here/b"
printf '#!/bin/bash\ncase "$*" in "--nonblock 8") exit 1 ;; esac\nexec /usr/bin/flock "$@"\n' > "$here/bin/flock"; chmod +x "$here/bin/flock"
slow "$here/b"
check "without its lock a copy is not noted" "$(ls "$notes" | wc -l)" 0
killed; rm -rf "$here/bin/flock" "$here/b" "$notes"/*; mkdir "$here/b"
flock "$XDG_RUNTIME_DIR/mgem-copying" sleep 0.5 & sleep 0.1
slow "$here/b"; sleep 0.7
check "a look at the lock does not hide a copy" "$(flock -n "$XDG_RUNTIME_DIR/mgem-copying" true && echo hidden)" ""
killed; try tidy > /dev/null
odd="$here/b/line"$'\n'; mkdir "$odd"; slow "$odd"; killed
check "a folder with a line end in its name is tidied" "$(try tidy) $(ls -A "$odd" | wc -l)" "0 0"
echo broken > "$notes/1"
check "a broken note goes" "$(try tidy) $(ls "$notes" | wc -l)" "0 0"
slow "$here/b"; killed
part="$(ls -d "$here/b"/.mgem-part-*)"; mkdir "$part/drive"
check "what is mounted in it is spared" "$(unshare --map-root-user --mount bash -c 'mount -t tmpfs none "$1/drive" \
    && echo mine > "$1/drive/letter" && bash "$2" tidy 2> /dev/null; cat "$1/drive/letter"' - "$part" "$change" 2>&1)" mine

fresh
# Undo.
XDG_RUNTIME_DIR="$(mktemp -d)"
undos="$XDG_RUNTIME_DIR/mgem-undo"
nothing="1 There is nothing to undo"
check "there is nothing to undo at first" "$(try undo)" "$nothing"
echo one > "$here/a/letter"; echo two > "$here/a/note"; odd=$'odd\nna me\xff'; echo three > "$here/a/$odd"
try rename "$(uri "$here/a/letter")" mail > /dev/null
try bring "$(uri "$here/b")" "$(uri "$here/a/mail")" "$(uri "$here/a/$odd")" > /dev/null
try folder "$(uri "$here/b")" new > /dev/null
check "a new folder is taken back" "$(try undo) $(ls -d "$here/b/new" 2> /dev/null) $(grep '^=' /tmp/errors)" "0  = folder"
check "then a move of several" "$(try undo) $(ls -A "$here/b") $(cat "$here/a/mail" "$here/a/$odd" | xargs)" "0  one three"
check "and they are named" "$(grep -c "^file://$here/a/" /tmp/made)" 2
check "then a name" "$(try undo) $(cat "$here/a/letter") $(ls "$here/a" | grep -c mail)" "0 one 0"
check "and that was all" "$(try undo) $(ls -A "$undos" | wc -l)" "$nothing 0"
try rename "$(uri "$here/a/letter")" mail > /dev/null; echo other > "$here/a/letter"
check "it does not write over" "$(try undo) $(cat "$here/a/mail" "$here/a/letter" | xargs)" "$taken one other"
try rename "$(uri "$here/a/note")" old > /dev/null
try bring "$(uri "$here/b")" "$(uri "$here/a/mail")" > /dev/null; mv "$here/b/mail" "$here/b/aside"; echo else > "$here/b/mail"
check "another file in its place is left alone" "$(try undo) $(cat "$here/b/mail")" "1 There is another file in its place now else"
check "and nothing before it is taken back" "$(try undo) $(cat "$here/a/old")" "$nothing two"
try folder "$(uri "$here/b")" new > /dev/null; echo in > "$here/b/new/in"
check "a folder with something in it stays" "$(try undo) $(cat "$here/b/new/in")" "1 There is something in the folder in"
echo x > "$here/a/x"; echo y > "$here/a/y"; echo y > "$here/b/y"
try bring "$(uri "$here/b")" "$(uri "$here/a/x")" "$(uri "$here/a/y")" > /dev/null
check "of a change done in part, that part is undone" "$(try undo) $(cat "$here/a/x" "$here/a/y" | xargs) $(ls "$here/b" | xargs)" \
    "0 x y aside mail new y"
odd=$'odd\tna\nme'
# GIO keeps no trash in /dev/shm, so this one does as it does on a drive.
mkdir "$here/bin"
cat > "$here/bin/gio" <<'SH'
#!/bin/bash
[ "$1" = trash ] && [[ $2 == *"/dev/shm/"* ]] || exec /usr/bin/gio "$@"
trash="/dev/shm/.Trash-$(id -u)"; mkdir -p "$trash/files" "$trash/info"
for file in "${@:2}"; do
    file="${file#file://}"; printf -v file '%b' "${file//%/\\x}"
    name="${file##*/}"; while [ -e "$trash/files/$name" ]; do name="$name.2"; done
    mv "$file" "$trash/files/$name"; echo "[Trash Info]" > "$trash/info/$name.trashinfo"
done
SH
chmod +x "$here/bin/gio"; before="$PATH"; PATH="$here/bin:$PATH"
for drive in "$here/a" "$away"; do
    mkdir "$drive/box"; echo in > "$drive/box/in"; echo mine > "$drive/$odd"; echo hidden > "$drive/.hidden"
    check "three are thrown away" "$(try trash "$(uri "$drive/box")" "$(uri "$drive/$odd")" "$(uri "$drive/.hidden")") $(ls -d "$drive/box" 2> /dev/null)" "0 "
    # Another one with the same name and place.
    echo other > "$drive/$odd"; gio trash "$drive/$odd"
    check "and taken back, the right ones" "$(try undo) $(cat "$drive/box/in" "$drive/$odd" "$drive/.hidden" | xargs)" "0 in mine hidden"
done
PATH="$before"
check "with their notes" "$(find ~/.local/share/Trash/info "$away" /dev/shm/.Trash-"$(id -u)" -name '*hidden*.trashinfo' 2> /dev/null | wc -l)" 0
fresh
# What somebody else can do in a shared folder between a change and its undo.
gone="1 The folder it was in is gone"
swap_sub() { mv "$here/a/sub" "$here/a/aside"; ln -s "$here/own" "$here/a/sub"; }
mkdir "$here/a/sub" "$here/own"; echo x > "$here/a/sub/x"
try bring "$(uri "$here/b")" "$(uri "$here/a/sub/x")" > /dev/null; swap_sub
check "a move is not undone through a link" "$(try undo) $(ls "$here/own") $(cat "$here/b/x")" "$gone  x"
unlink "$here/a/sub"; mv "$here/a/aside" "$here/a/sub"; echo y > "$here/a/sub/y"
try trash "$(uri "$here/a/sub/y")" > /dev/null; swap_sub
check "nor is what was thrown away" "$(try undo) $(ls "$here/own")" "$gone "
try rename "$(uri "$here/b/x")" z > /dev/null
mkdir "$here/bin"; echo theirs > "$here/theirs"
printf '#!/bin/bash\n[ -e "$DONE" ] || { touch "$DONE"; /usr/bin/mv "$MINE" "$MINE.aside"; /usr/bin/cp "$THEIRS" "$MINE"; }\nexec /usr/bin/mv "$@"\n' > "$here/bin/mv"
chmod +x "$here/bin/mv"
# The first use of mv is for the note.
printf '#!/bin/bash\ncase "$*" in *mgem-undo*) exec /usr/bin/mv "$@" ;; esac\n%s\n' "$(tail -n +2 "$here/bin/mv")" > "$here/bin/mv2"
/usr/bin/mv "$here/bin/mv2" "$here/bin/mv"; chmod +x "$here/bin/mv"
check "a file that is swapped as it is moved goes back" \
    "$(DONE="$here/done" MINE="$here/b/z" THEIRS="$here/theirs" PATH="$here/bin:$PATH" try undo) $(ls "$here/b" | xargs) $(cat "$here/b/z")" \
    "1 There is another file in its place now z z.aside theirs"

fresh
mkdir "$here/bin"; echo x > "$here/a/f"; echo x > "$here/a/g"
printf '#!/bin/bash\necho half > ./f; echo go > "$READY"; exec sleep 30\n' > "$here/bin/cp"; chmod +x "$here/bin/cp"
try rename "$(uri "$here/a/g")" h > /dev/null
slow "$here/b"
check "nothing is undone during a copy" "$(try undo) $(ls "$here/a" | xargs)" "1 Files are still being copied f h"
kill "$job"; wait "$job" 2> /dev/null
check "and after it, again" "$(try undo) $(ls "$here/a" | xargs)" "0 f g"
unlink "$here/bin/cp"
try rename "$(uri "$here/a/g")" h > /dev/null
printf '#!/bin/bash\n/usr/bin/mv "$@"; case "$*" in *mgem-undo*) ;; *) kill "$PPID"; sleep 0.2 ;; esac\n' > "$here/bin/mv"; chmod +x "$here/bin/mv"
PATH="$here/bin:$PATH" try bring "$(uri "$here/b")" "$(uri "$here/a/f")" > /dev/null
check "a move that is stopped is the last change" "$(ls "$here/b") $(try undo) $(ls "$here/a" | xargs)" "f 0 f h"
echo x > "$here/a/one"; ln "$here/a/one" "$here/a/two"
try trash "$(uri "$here/a/one")" "$(uri "$here/a/two")" > /dev/null
check "two names of one file both come back" "$(try undo) $(cat "$here/a/one" "$here/a/two" | xargs)" "0 x x"
for n in $(seq 23); do try folder "$(uri "$here/b")" "n$n" > /dev/null; done
check "it keeps the last twenty" "$(ls "$undos" | wc -l) $(stat -c %a "$undos")" "20 700"
rm -rf "$here" "$away"
exit "$failed"
