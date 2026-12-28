#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Asks the system about a kind of files and the programs for it:
#   kinds.sh of TYPE        prints a line for each thing that is known:
#     name TEXT               the kind in words
#     usual ID                the program that opens it, by its .desktop file
#     fits ID                 one that says it opens it
#   kinds.sh keep TYPE ID   makes a program the usual one and prints which one it is then, as above, or nothing when
#                           that could not be written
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
    source "$(dirname "$0")/folders.sh"
    for folder in "${folders[@]}"; do
        [ -f "${folder%/}/mime/$1.xml" ] || continue
        sed -n '/^ *<comment>.*<\/comment>/{s/^ *<comment>\(.*\)<\/comment>.*/name \1/
            s/&lt;/</g; s/&gt;/>/g; s/&quot;/"/g; s/&apos;/'\''/g; s/&amp;/\&/g; p; q}' "${folder%/}/mime/$1.xml"
        return
    done
}

case "$1" in
of) name "$2"; programs "$2" ;;
keep) gio mime "$2" "$3.desktop" > /dev/null && programs "$2" ;;
esac
