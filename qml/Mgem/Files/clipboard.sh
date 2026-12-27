#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Files on the clipboard, for the file window and the desktop. Files are given as URIs.
#   clipboard.sh copy FILE...   offers them, and stays for as long as nothing else is copied
#   clipboard.sh cut FILE...    the same, and MGEM moves them when they are pasted
#   clipboard.sh paste          prints "copy" or "move", and then each file on a line of its own;
#                               nothing when there are no files
#   clipboard.sh used           what was cut has been moved, and is not to be pasted again
# It ends with 1 when the clipboard could not be read to its end.
# Other programs are given a plain list of files. That they were cut is noted beside the
# clipboard, since a page in a browser can put a list there too, and is not to have files moved.
# The note is locked for as long as wl-copy offers the files; one that is not is left over.
set -uo pipefail
umask 077
note="${XDG_RUNTIME_DIR:?}/mgem-cut"
list() { printf '%s\r\n' "$@"; }
# Prints the list, or fails. A program can offer without an end, or stop in the middle of a
# name, which could then be the name of something else. So it is the whole list or nothing.
offered() {
    local LC_ALL=C found
    found="$(timeout -k 1 5 wl-paste --no-newline --type text/uri-list 2> /dev/null | head -c 200000 | tr '\0' '\n')" || return 1
    [ "${#found}" -lt 190000 ] && printf '%s\n' "$found"
}
# Whether this list is the one that was cut, and is still offered by its wl-copy.
is_cut() {
    { exec 8< "$note"; } 2> /dev/null && ! flock --nonblock --shared 8 && [ "$(tail -n +2 <&8)" = "$1" ]
}

case "${1:-}" in
copy | cut)
    how="$1"
    shift
    if [ "$how" = cut ]; then
        exec 9> "$note.$$" && flock 9 && { echo "$$"; list "$@"; } >&9 && mv -fT -- "$note.$$" "$note" || exit 1
    else
        rm -f -- "$note"
    fi
    list "$@" | wl-copy --foreground --type text/uri-list
    # Something else was copied. A later cut has written a note of its own.
    [ "$(head -n 1 "$note" 2> /dev/null)" != "$$" ] || rm -f -- "$note" ;;
paste)
    timeout -k 1 3 wl-paste --list-types 2> /dev/null | grep -qx text/uri-list || exit 0
    found="$(offered)" || exit 1
    [ -n "$found" ] || exit 0
    if is_cut "$found"; then echo move; else echo copy; fi
    printf '%s\n' "$found" ;;
used)
    is_cut "$(offered)" || exit 0
    rm -f -- "$note"
    timeout -k 1 3 wl-copy --clear ;;
*) exit 2 ;;
esac
