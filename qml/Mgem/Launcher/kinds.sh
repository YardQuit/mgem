#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Asks the system about kinds of files and the programs for them:
#   kinds.sh of URI...      a line for each sort of file among these, and when all are of one kind, what is known of it:
#     file TYPE RUNS PLACE    RUNS is FALSE when it is not marked as a program, PLACE is "here" when it has a path
#                             and else "away". TYPE is "none" for what is gone or no file.
#     name TEXT               the kind in words
#     usual ID                the program that opens it, by its .desktop file
#     fits ID                 one that says it opens it
#   kinds.sh keep TYPE ID   makes a program the usual one and tells which one it is then, as above
# The choice is kept by GIO in the person's mimeapps.list, which all desktops read.
set -uo pipefail
# The answers are read, so they are to be in English.
export LC_ALL=C.UTF-8
unset LANGUAGE

programs() {
    gio mime "$1" | sed -nE '1s/^Default application .*: (.+)\.desktop$/usual \1/p; s/^\t(.+)\.desktop$/fits \1/p' | sort -u
}

# Says what the system's list of kinds calls one.
name() {
    local folder folders
    IFS=: read -ra folders <<< "${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
    for folder in "${folders[@]}"; do
        [ -f "${folder%/}/mime/$1.xml" ] || continue
        sed -n '/^ *<comment>.*<\/comment>/{s/^ *<comment>\(.*\)<\/comment>.*/name \1/
            s/&lt;/</g; s/&gt;/>/g; s/&quot;/"/g; s/&apos;/'\''/g; s/&amp;/\&/g; p; q}' "${folder%/}/mime/$1.xml"
        return
    done
}

case "$1" in
of)
    declare -A types sorts
    line=$'\n'
    for uri in "${@:2}"; do
        told="$(gio info --attributes=standard::content-type,access::can-execute "$uri" 2> /dev/null)"
        # The path comes first and could hold lines that look like answers, so the last ones count.
        type=none runs=TRUE place=away
        # A server can say anything of its files.
        [[ "$told$line" =~ .*"$line  standard::content-type: "([a-z][a-z-]*/[A-Za-z0-9][A-Za-z0-9.+_-]*)"$line" ]] && type="${BASH_REMATCH[1]}"
        [[ "$type" != inode/* && "$type" != x-scheme-handler/* ]] || type=none
        [[ "$told$line" =~ .*"$line  access::can-execute: "([A-Z]+)"$line" ]] && runs="${BASH_REMATCH[1]}"
        [[ "$told" == *"${line}local path: "* ]] && place=here
        types[$type]=yes sorts["$type $runs $place"]=yes
    done
    printf 'file %s\n' "${!sorts[@]}"
    if [ "${#types[@]}" = 1 ] && [ -z "${types[none]:-}" ]; then
        name "${!types[@]}"
        programs "${!types[@]}"
    fi ;;
keep)
    gio mime "$2" "$3.desktop" > /dev/null
    programs "$2" ;;
esac
