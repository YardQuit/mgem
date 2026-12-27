#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Changes files for the file window and the desktop. Files and folders are given as URIs.
#   change.sh rename FILE NAME
#   change.sh folder FOLDER NAME          makes a folder; a number is added if there is one
#   change.sh trash FILE...
#   change.sh restore FILE...             puts files of the trash back where they were
#   change.sh empty                       empties the trash
#   change.sh copy|bring FOLDER FILE...   "bring" moves within a drive and copies to another
#   change.sh tidy                        takes away what copies have left that were killed
# It prints the URI of each file it has made. When something is not done it ends with 1, and
# the reason is the last line of the errors. Among those are lines such as "% 40", how much of
# a long copy is done; the first is always "% 0". Nothing is ever written over: a copy is made
# under another name beside its place and gets its own only once it is whole.
# While it copies it holds a lock on $XDG_RUNTIME_DIR/mgem-copying, for those who want to know.
set -uo pipefail
export LC_MESSAGES=C LANGUAGE=
echo "% 0" >&2

fail() { echo "$1" >&2; exit 1; }
# GIO's message ends with the reason: "gio: URI: Error ...: Permission denied".
gio_does() {
    local said
    said="$(gio "$@" 2>&1 > /dev/null)" || fail "${said##*: }"
}
# So none of them can be taken for an option.
are_uris() {
    local uri
    for uri in "$@"; do [[ $uri =~ ^[a-z]+:/// ]] || fail "That is no file"; done
}
# Sets "path" to the path of a URI. A name can have any byte in it but the zero.
to_path() {
    [[ $1 == file:///* && $1 != *%00* ]] || fail "Only files on this computer and its drives can be changed"
    local coded="${1#file://}"
    printf -v path '%b' "$(sed 's/\\/\\\\/g; s/%\([0-9A-Fa-f][0-9A-Fa-f]\)/\\x\1/g' <<< "$coded")."
    path="${path%.}"
    [ "$path" = / ] || path="${path%/}"
}
there() { [ -e "$1" ] || [ -L "$1" ]; }
# Puts a file in a place that is free on the same drive, or fails.
put() {
    local said
    said="$(LC_ALL=C mv --no-copy --update=none-fail --no-target-directory -- "$1" "$2" 2>&1)" && return
    there "$2" && fail "There is something with that name already"
    fail "${said##*: }"
}
uri_of() { gio info --attributes=standard::name "$1" 2> /dev/null | sed -n '/^uri: /{s///p;q}'; }

# A stick can bring a trash of its own that says of a file it came from anywhere, such as the
# folder of programs that start at login. It may only go back to a place on its own drive.
goes_home() {
    local said real origin
    said="$(gio info --attributes=trash::orig-path,standard::target-uri "$1" 2> /dev/null)"
    to_path "$(sed -n 's/^  standard::target-uri: //p' <<< "$said" | tail -n 1)"
    real="$path"
    # GIO writes the letters that are not ASCII as \xc3\xa5.
    printf -v origin '%b' "$(sed -n 's/^  trash::orig-path: //p' <<< "$said" | tail -n 1 \
        | sed 's/\\/\\\\/g; s/\\\\x\([0-9a-f][0-9a-f]\)/\\x\1/g')"
    [[ $origin == /* ]] || fail "It is not known where the file was"
    origin="$(realpath -m -- "${origin%/*}/")"
    while [ ! -d "$origin" ]; do origin="${origin%/*}/"; origin="${origin%/}"; origin="${origin:-/}"; done
    [ "$(stat -c %d -- "$origin")" = "$(stat -c %d -- "$(dirname -- "$real")")" ] \
        || fail "It says it was on another drive, so it is not put back"
}

# Empties the folder that was entered.
empty_here() {
    chmod -R u+rwX . 2> /dev/null
    # Nor what is mounted right in it, which --one-file-system alone would not spare.
    find . -mindepth 1 -maxdepth 1 -exec rm -rf --one-file-system --preserve-root=all -- {} +
}
# Each hidden folder of a copy is noted here with its inode and time of birth, since a copy that
# is killed, as when the power goes, cannot take it away itself.
records="${XDG_STATE_HOME:-$HOME/.local/state}/mgem/parts"
# Takes away the hidden folders that are noted and that no copy holds any more. In a folder that
# others can write to, one of the person's own could have been given that name, so there it must
# be the very same one, and an inode alone can be used again. Elsewhere it need not: a FAT drive
# has new inodes each time. Only the folder that was entered is looked at, since others could
# change what its name leads to between two looks.
identity() { stat -c '%i %w' .; }
tidy() {
    local note noted="" old="" now
    for note in "$records"/*; do
        [ -f "$note" ] || continue
        (
            { IFS= read -r -d '' noted && IFS= read -r -d '' old; } < "$note"
            [[ $old == /*/.mgem-part-?????? ]] || { rm -f -- "$note"; exit; }
            # Its drive may come back.
            [ -d "${old%/*}/" ] || exit
            if [ -d "$old" ] && [ ! -L "$old" ]; then
                exec 8< "$old/" && flock --nonblock 8 && cd -P -- "/proc/$BASHPID/fd/8" || exit
                now="$(identity)"
                # A drive that knows no time of birth says "-".
                if [ -O . ] && [ "$PWD" = "$old" ] && { [[ $now == "$noted" && $now != *- ]] \
                    || [ -n "$(find .. -maxdepth 0 -user "$UID" ! -perm /022)" ]; }; then
                    empty_here
                    cd /
                    rmdir -- "$old" || exit
                fi
            fi
            rm -f -- "$note"
        ) 2> /dev/null
    done
}

case "${1:-}" in
rename)
    [[ -n $3 && $3 != . && $3 != .. && $3 != */* ]] || fail "That is no name for a file"
    to_path "$2"
    there "$path" || fail "The file is gone"
    [ "${path##*/}" = "$3" ] || put "$path" "${path%/*}/$3"
    uri_of "${path%/*}/$3"
    exit 0 ;;
folder)
    [[ -n $3 && $3 != . && $3 != .. && $3 != */* ]] || fail "That is no name for a folder"
    to_path "$2"
    for number in "" $(seq 2 99); do
        made="$path/$3${number:+ $number}"
        there "$made" && continue
        said="$(LC_ALL=C mkdir -- "$made" 2>&1)" || fail "${said##*: }"
        uri_of "$made"
        exit 0
    done
    fail "There are too many folders with that name" ;;
trash) shift; are_uris "$@"; gio_does trash "$@"; exit 0 ;;
restore)
    shift
    are_uris "$@"
    for uri in "$@"; do goes_home "$uri"; done
    gio_does trash --restore "$@"; exit 0 ;;
empty) gio_does trash --empty; exit 0 ;;
tidy) tidy; exit 0 ;;
copy | bring) ;;
*) fail "Nothing to do" ;;
esac

how="$1"
to_path "$2"
folder="$path"
[ -d "$folder" ] || fail "The folder is gone"
shift 2
part="" record=""
work=""
many=$# left=0 first="" why=""
notes="$(mktemp -d)" || fail "There is no room for notes"
errors="$notes/errors" watcher="" index=0
# Works in the folder that was entered and not by its name, which someone else may have given
# to another one meanwhile.
clean() {
    # Being told twice to stop must not end this in the middle.
    trap '' TERM HUP INT
    [ -z "$watcher" ] || kill "$watcher" 2> /dev/null
    rm -rf -- "$notes"
    [ -n "$part" ] && [ . -ef "$own" ] || return
    empty_here
    cd /
    rmdir -- "$part" 2> /dev/null && forget
}
forget() { [ -z "$record" ] || rm -f -- "$record"; record=""; }
trap clean EXIT
trap 'trap "" TERM HUP INT; [ -z "$work" ] || { kill "$work"; wait "$work"; } 2> /dev/null; exit 1' TERM HUP INT
# Makes a hidden folder in "$folder" and enters it. "$part" is set last: what it names is emptied
# when the script is stopped, so it must be known to be our own.
enter_part() {
    local made
    part=""
    made="$(LC_ALL=C mktemp -d -- "$folder/.mgem-part-XXXXXX" 2>&1)" || fail "${made##*: }"
    exec 8< "$made" || fail "The folder cannot be used"
    own="/proc/$$/fd/8"
    cd -P -- "$own" || fail "The folder cannot be used"
    # In a folder that others can write to, another one could be in its place by now. A drive
    # without owners shows every folder as the person's own and open to all.
    [ -O . ] && [ -z "$(ls -A)" ] && [ ! -L "$made" ] && [ . -ef "$made" ] || fail "Somebody else is changing this folder"
    # cp holds it too, so it is not taken for left over while one still writes.
    local held=yes
    flock --nonblock 8 || held=""
    part="$made"
    record="$records/$$-${made##*-}"
    # Under its own name only once it is whole. A copy does not fail for want of a note, and
    # without the lock there is none, or it could be tidied away while it goes on.
    (umask 077; [ -n "$held" ] && mkdir -p -- "$records" && printf '%s\0%s\0' "$(identity)" "$PWD" \
        > "$records/.$$" && mv -- "$records/.$$" "$record") 2> /dev/null || record=""
}
# Copies "$from" into the folder that was entered, in the background, or it could not be stopped
# before it is done.
copy_with() { # what is kept
    LC_ALL=C cp --recursive --no-dereference --preserve="$1" --update=none-fail -- "$from" ./ 2> "$errors" &
    work=$!
    echo "$index $work" > "$notes/at"
    wait "$work"
    local code=$?
    work=""
    return "$code"
}

# Prints how much of the files is copied, in percent, from the bytes that cp has written by the
# system's own count. It says nothing in the first second, nor before it knows all sizes.
watch() {
    local uri size sizes=() total=0 at pid written before percent shown=0
    # What it starts does not hold the errors open when the script is done.
    exec 3>&2 > /dev/null 2>&1
    trap 'kill $(jobs -p); exit' TERM
    for uri; do
        to_path "$uri"
        du --summarize --bytes -- "$path" > "$notes/size" 3>&- & wait $!
        read -r size _ < "$notes/size"
        sizes+=("${size:-0}")
        total=$((total + ${size:-0}))
    done
    # Killed outright, the script cannot end this one, so it looks for itself.
    while kill -0 $$; do
        sleep 1 3>&- & wait $!
        # It can be read while it is being written.
        read -r at pid < "$notes/at" && [ -n "$pid" ] || continue
        written="$(sed -n 's/^wchar: //p' "/proc/$pid/io" 3>&-)"
        [ -n "$written" ] && [ "$total" -gt 0 ] || continue
        before=0
        for size in "${sizes[@]:0:at-1}"; do before=$((before + size)); done
        percent=$(((before + written) * 100 / total))
        [ "$percent" -le 99 ] || percent=99
        [ "$percent" -le "$shown" ] || { shown=$percent; echo "% $percent" >&3; }
    done
}

# Leaves out a file. The others are not held up by it.
skip() {
    [ "$many" = 1 ] && fail "$1"
    left=$((left + 1))
    [ "$left" = 1 ] && first="$name" why="$1"
}

for uri in "$@"; do
    index=$((index + 1))
    to_path "$uri"
    from="$path"
    name="${from##*/}"
    [ -n "$name" ] && there "$from" || { skip "The file is gone"; continue; }
    if [ -d "$from" ] && [ ! -L "$from" ]; then
        inner="$(realpath -z -- "$folder" | tr '\0' '/'; echo .)" outer="$(realpath -z -- "$from" | tr '\0' '/'; echo .)"
        [[ ${inner%.} != "${outer%.}"* ]] || { skip "A folder cannot be put into itself"; continue; }
    fi
    does=copy
    [ "$how" = bring ] && [ "$(stat -c %d -- "$from")" = "$(stat -c %d -- "$folder/.")" ] && does=move
    to="$folder/$name"
    if there "$to"; then
        if [ "${from%/*}/." -ef "$folder/." ]; then
            [ "$does" = move ] && continue
            # A copy beside the file: "letter (2).txt".
            stem="$name" ending=""
            [[ -f $from && $name == ?*.* ]] && stem="${name%.*}" ending=".${name##*.}"
            for number in $(seq 2 99); do
                to="$folder/$stem ($number)$ending"
                there "$to" || break
            done
        fi
        if there "$to"; then
            skip "There is something with that name already"
            continue
        fi
    fi
    if [ "$does" = move ]; then
        put "$from" "$to"
        uri_of "$to"
        continue
    fi
    if [ -z "$watcher" ]; then
        tidy
        watch "$@" &
        watcher=$!
        { exec 9> "${XDG_RUNTIME_DIR:-/nowhere}/mgem-copying"; } 2> /dev/null && flock --shared --timeout 1 9
    fi
    enter_part
    # Rights are kept, since a copy must not be open to more people than the file, but not setuid
    # and setgid. A drive that has no lists of who may gets a copy for its owner alone.
    if ! copy_with mode,timestamps,links; then
        grep -q "preserving permissions.*not supported" "$errors" || fail "$(head -n 1 "$errors" | sed 's/.*: //')"
        empty_here
        copy_with timestamps,links || fail "$(head -n 1 "$errors" | sed 's/.*: //')"
        chmod -R go-rwx . 2> /dev/null
    fi
    find . -mindepth 1 -type f -perm /6000 -exec chmod ug-s {} +
    [ "$(find . -mindepth 1 -maxdepth 1 -printf x)" = x ] || fail "The copy is not whole"
    # A folder that may not be changed cannot get another place either.
    exec 7< /dev/null
    [ -d "./$name" ] && [ ! -L "./$name" ] && [ ! -w "./$name" ] && rights="$(stat -c %a -- "./$name")" \
        && chmod u+rwx "./$name" && exec 7< "./$name" || rights=""
    put "./$name" "$to"
    [ -z "$rights" ] || chmod "$rights" "/proc/$$/fd/7"
    cd /
    rmdir -- "$part" && part="" && forget
    uri_of "$to"
done
[ "$left" = 0 ] || fail "$left of $many were left out, such as ${first//$'\n'/ }: $why"
exit 0
