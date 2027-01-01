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
#   change.sh on UUID copy|bring ...      the same, only while FOLDER is the top of the drive with
#                                         this UUID; its files are named once they are written out
#   change.sh tidy                        takes away what copies have left that were killed
#   change.sh undo                        takes back the last change of this login session
# It prints the URI of each file it has made or put back. When something is not done it ends with 1, and
# the reason is the last line of the errors. Among those are lines such as "% 40", how much of
# a long copy is done; the first is always "% 0". "= move" is
# what "undo" has taken back. Nothing is ever written over: a copy is made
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
# What makes a file the same one under another name or in the trash.
id_of() { stat -c '%d:%i %w' -- "$1" 2> /dev/null; }
# The same, with the folder it is in.
place_of() { echo "$(id_of "$1")|$(id_of "${1%/*}/")"; }

# Each change is noted for "undo", oldest first, in a file of its own: for each file what was
# done, which file it is and in which folder it was, where it was and where it is now. An empty one says that nothing
# before it can be taken back.
undos="${XDG_RUNTIME_DIR:-/nowhere}/mgem-undo"
did=()
undoing=""
note_change() {
    local new old
    new="$(date +%s%N)"
    (umask 077; mkdir -p -- "$undos" && { [ $# = 0 ] || printf '%s\0' "$@"; } > "$undos/.$new" \
        && mv -- "$undos/.$new" "$undos/$new") 2> /dev/null
    ls "$undos" 2> /dev/null | head -n -20 | while read -r old; do unlink "$undos/$old"; done
}
save() {
    # What came before a change that could not be taken back rests on it.
    [ -z "$undoing" ] || note_change
    # Each is noted before it is done, so that one that is stopped is not forgotten. What did
    # not come about is left out.
    local place done=()
    for ((place = 0; place < ${#did[@]}; place += 4)); do
        if [ "${did[place]}" = trash ]; then
            ! there "${did[place + 2]}" || continue
        else
            [ "$(id_of "${did[place + 3]}")" = "${did[place + 1]%%|*}" ] || continue
        fi
        done+=("${did[@]:place:4}")
    done
    [ "${#done[@]}" = 0 ] || note_change "${done[@]}"
    did=()
}
trap save EXIT
# A command that is running is waited for.
trap 'exit 1' TERM HUP INT

# Takes back one part of a change, or fails. What it moves is where the change has put it, or it
# is left alone. Nothing is removed for good but a folder that is empty.
take_back() { # what was done, which file, where it was, where it is
    local file="${2%%|*}" folder="${2#*|}" from="$4" number=1
    if [ "$1" = trash ]; then
        # Two names of one file are the same file twice.
        while from="${trashed[$file $number]:-}" && [ -n "$from" ] && ! there "$from"; do number=$((number + 1)); done
        [ -n "$from" ] || fail "The file is no longer in the trash"
    fi
    there "$from" || fail "The file is gone"
    [ "$(id_of "$from")" = "$file" ] || fail "There is another file in its place now"
    case "$1" in
    rename | move | trash)
        # In a shared folder others may have put another folder, or a link, in the place of the old one.
        cd -P -- "${3%/*}/" 2> /dev/null && [ "$(id_of .)" = "$folder" ] || fail "The folder it was in is gone"
        local name="./${3##*/}"
        put "$from" "$name"
        # And another file in the place of this one since it was looked at.
        [ "$(id_of "$name")" = "$file" ] || { put "$name" "$from"; fail "There is another file in its place now"; }
        [ "$1" != trash ] || unlink "${from%/files/*}/info/${from##*/}.trashinfo" 2> /dev/null
        uri_of "$3" ;;
    copy) gio_does trash "$from" ;;
    folder) rmdir -- "$from" 2> /dev/null || fail "There is something in the folder" ;;
    esac
}
# Finds the files in the trash folders by what they are, since two can have the same name and place.
# GIO's list of the trash can be old, and a trash's own word for where a file was is not needed.
read_trash() { # the parts of the change
    local place top dir id file number
    local -A tops=()
    for ((place = 2; place < $#; place += 4)); do
        top="$(stat -c %m -- "${@:place + 1:1}" 2> /dev/null || stat -c %m -- "$(dirname -- "${@:place + 1:1}")" 2> /dev/null)"
        [ -z "$top" ] || tops["${top%/}/.Trash-$UID"]=yes tops["${top%/}/.Trash/$UID"]=yes
    done
    for dir in "${XDG_DATA_HOME:-$HOME/.local/share}/Trash" "${!tops[@]}"; do
        [ -d "$dir/files" ] && [ -O "$dir" ] && [ ! -L "$dir" ] || continue
        while IFS=$'\t' read -r -d '' id file; do
            number=1
            while [ -n "${trashed[$id $number]:-}" ]; do number=$((number + 1)); done
            trashed["$id $number"]="$file"
        done < <(find "$dir/files" -mindepth 1 -maxdepth 1 -print0 | xargs -0 -r stat --printf '%d:%i %w\t%n\0' --)
    done
}
undo() {
    local last parts place why="" said
    # A copy is noted when it is whole, so the last change is not known yet.
    { exec 9> "${XDG_RUNTIME_DIR:-/nowhere}/mgem-copying"; } 2> /dev/null \
        && { flock --nonblock 9 || fail "Files are still being copied"; exec 9>&-; }
    last="$(ls "$undos" 2> /dev/null | tail -n 1)"
    # Moved away first, so that two windows do not take back the same change.
    [ -n "$last" ] && [ -s "$undos/$last" ] && mv -- "$undos/$last" "$undos/.now-$$" 2> /dev/null \
        || fail "There is nothing to undo"
    mapfile -d '' -t parts < "$undos/.now-$$"
    unlink "$undos/.now-$$"
    declare -A trashed=()
    [ "${parts[0]}" != trash ] || read_trash "${parts[@]}"
    undoing=yes
    for ((place = ${#parts[@]} - 4; place >= 0; place -= 4)); do
        # One that cannot be taken back does not hold up the others.
        { said="$(take_back "${parts[@]:place:4}" 2>&1 >&3)" || why="$said"; } 3>&1
    done
    [ -z "$why" ] || fail "$why"
    undoing=""
    echo "= ${parts[0]}" >&2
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
# change what its name leads to between two looks. What it is called comes from the system: bash
# finds $PWD by looking at names.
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
                if [ -O . ] && [ "$(readlink "/proc/$BASHPID/fd/8")" = "$old" ] && { [[ $now == "$noted" && $now != *- ]] \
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

onto="" drive=""
if [ "${1:-}" = on ]; then
    onto=yes drive="$2"
    shift 2
    [[ ${1:-} == copy || ${1:-} == bring ]] || fail "Nothing to do"
fi
case "${1:-}" in
rename)
    [[ -n $3 && $3 != . && $3 != .. && $3 != */* ]] || fail "That is no name for a file"
    to_path "$2"
    there "$path" || fail "The file is gone"
    if [ "${path##*/}" != "$3" ]; then
        did=(rename "$(place_of "$path")" "$path" "${path%/*}/$3")
        put "$path" "${path%/*}/$3"
    fi
    uri_of "${path%/*}/$3"
    exit 0 ;;
folder)
    [[ -n $3 && $3 != . && $3 != .. && $3 != */* ]] || fail "That is no name for a folder"
    to_path "$2"
    for number in "" $(seq 2 99); do
        made="$path/$3${number:+ $number}"
        there "$made" && continue
        said="$(LC_ALL=C mkdir -- "$made" 2>&1)" || fail "${said##*: }"
        did=(folder "$(id_of "$made")" "" "$made")
        uri_of "$made"
        exit 0
    done
    fail "There are too many folders with that name" ;;
trash)
    shift
    are_uris "$@"
    for uri in "$@"; do
        [[ $uri == file:///* ]] || continue
        to_path "$uri"
        ! there "$path" || did+=(trash "$(place_of "$path")" "$path" "")
    done
    gio_does trash "$@"
    exit 0 ;;
undo) undo; exit 0 ;;
restore)
    shift
    are_uris "$@"
    for uri in "$@"; do goes_home "$uri"; done
    # This cannot be taken back, and "undo" must not take back what came before it instead.
    note_change
    gio_does trash --restore "$@"
    exit 0 ;;
empty) note_change; gio_does trash --empty; exit 0 ;;
tidy) tidy; exit 0 ;;
copy | bring) ;;
*) fail "Nothing to do" ;;
esac

how="$1"
to_path "$2"
folder="$path"
[ -d "$folder" ] || fail "The folder is gone"
# A drive can be taken out, or another one come in its place, while a copy waits for its turn. Held
# open, it is not unmounted between two files; one that is pulled out goes all the same.
if [ -n "$onto" ]; then
    { exec 6< "$folder/"; } 2> /dev/null || fail "The drive cannot be used"
    mounted="$(findmnt --noheadings --output UUID --mountpoint "$folder" 2> /dev/null)" \
        && [ "$(tail -n 1 <<< "$mounted")" = "$drive" ] || fail "The drive is no longer there"
fi
on_drive() { [ -z "$onto" ] || [ "$folder/" -ef "/proc/$$/fd/6" ] || fail "The drive is no longer there"; }
shift 2
part="" record=""
work=""
many=$# left=0 first="" why=""
notes="$(mktemp -d)" || fail "There is no room for notes"
errors="$notes/errors" watcher="" index=0
[ -z "$onto" ] || exec 5>&1 > "$notes/made"
# Works in the folder that was entered and not by its name, which someone else may have given
# to another one meanwhile.
clean() {
    # Being told twice to stop must not end this in the middle.
    trap '' TERM HUP INT
    save
    [ -z "$watcher" ] || kill "$watcher" 2> /dev/null
    rm -rf -- "$notes"
    [ -n "$part" ] && [ . -ef "$own" ] || return
    empty_here
    cd /
    rmdir -- "$part" 2> /dev/null && forget
}
forget() { [ -z "$record" ] || rm -f -- "$record"; record=""; }
stop() {
    trap '' TERM HUP INT
    [ -z "$work" ] || { kill "$work"; wait "$work"; } 2> /dev/null
    exit 1
}
trap clean EXIT
trap stop TERM HUP INT
# Between these two, being told to stop waits: something is made that "clean" or "stop" does not know of yet.
stopped=""
hold() { trap 'stopped=yes' TERM HUP INT; }
release() {
    trap stop TERM HUP INT
    [ -z "$stopped" ] || stop
}
# Makes a hidden folder in "$folder" and enters it. "$part" is set last: what it names is emptied
# when the script is stopped, so it must be known to be our own.
enter_part() {
    local made
    part=""
    hold
    made="$(LC_ALL=C mktemp -d -- "$folder/.mgem-part-XXXXXX" 2>&1)" || fail "${made##*: }"
    exec 8< "$made" || fail "The folder cannot be used"
    own="/proc/$$/fd/8"
    cd -P -- "$own" || fail "The folder cannot be used"
    # In a folder that others can write to, another one could be in its place by now. A drive
    # without owners shows every folder as the person's own and open to all.
    [ -O . ] && [ -z "$(ls -A)" ] && [ ! -L "$made" ] && [ . -ef "$made" ] || fail "Somebody else is changing this folder"
    # The drive may have gone since it was looked at, and the plain folder under it is no drive.
    [ -z "$onto" ] || [ .. -ef "/proc/$$/fd/6" ] || { cd /; rmdir -- "$made"; fail "The drive is no longer there"; }
    # cp holds it too, so it is not taken for left over while one still writes.
    local held=yes
    flock --nonblock 8 || held=""
    part="$made"
    release
    record="$records/$$-${made##*-}"
    # Under its own name only once it is whole. A copy does not fail for want of a note, and
    # without the lock there is none, or it could be tidied away while it goes on.
    (umask 077; [ -n "$held" ] && mkdir -p -- "$records" && printf '%s\0%s\0' "$(identity)" "$(readlink "$own")" \
        > "$records/.$$" && mv -- "$records/.$$" "$record") 2> /dev/null || record=""
}
# Copies "$from" into the folder that was entered, in the background, or it could not be stopped
# before it is done.
copy_with() { # what is kept
    hold
    LC_ALL=C cp --recursive --no-dereference --preserve="$1" --update=none-fail -- "$from" ./ 2> "$errors" &
    work=$!
    release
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
    on_drive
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
        did+=(move "$(place_of "$from")" "$from" "$to")
        on_drive
        put "$from" "$to"
        uri_of "$to"
        continue
    fi
    if [ -z "$watcher" ]; then
        tidy
        watch "$@" 5>&- 6<&- &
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
    did+=(copy "$(id_of "./$name")" "" "$to")
    put "./$name" "$to"
    [ -z "$rights" ] || chmod "$rights" "/proc/$$/fd/7"
    cd /
    rmdir -- "$part" && part="" && forget
    uri_of "$to"
done
if [ -n "$onto" ]; then
    # Until then a stick that is pulled out has only half of them.
    sync --file-system "/proc/$$/fd/6" 2> /dev/null &
    work=$!
    wait "$work" || fail "The drive could not be written to"
    work=""
    on_drive
    cat "$notes/made" >&5
fi
[ "$left" = 0 ] || fail "$left of $many were left out, such as ${first//$'\n'/ }: $why"
exit 0
