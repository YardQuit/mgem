#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Asks the system about kinds of files and the programs for them:
#   kinds.sh of TYPE...        prints lines for each TYPE, the first of which is "type TYPE":
#     name TEXT                  the kind in words
#     usual ID                   the program that opens it, by its .desktop file
#     fits ID                    one that says it opens it, or a kind that it belongs to
#     says ID                    one that says it opens this very kind, unless gio would take its name for an option
#   kinds.sh keep ID TYPE...   makes a program the usual one and prints the same, with these lines too:
#     failed                     the choice could not be written
#     before FILE                a list in the same folder that goes before the one that was written
# An address such as https is a kind too, x-scheme-handler/https, and so is "terminal", of which only the usual
# program is told.
# The choice is kept by GIO in the person's mimeapps.list, and that of the terminal in xdg-terminals.list. All
# desktops read the first, and GIO and xdg-terminal-exec the second.
set -uo pipefail
# The answers are read, so they are to be in English.
export LC_ALL=C.UTF-8
unset LANGUAGE
source "$(dirname "$0")/folders.sh"

programs() {
    if [ "$1" = terminal ]; then
        mgem terminal --print-id | sed -nE 's/^(.+)\.desktop(:.*)?$/usual \1/p'
        return
    fi
    gio mime "$1" | sed -nE -e '1s/^Default application .*: (.+)\.desktop$/usual \1/p' \
        -e '/^Recommended/,$s/^\t([^-].*)\.desktop$/says \1/p' -e 's/^\t(.+)\.desktop$/fits \1/p' | sort -u
}

# Says what the system's list of kinds calls one.
name() {
    local folder
    for folder in "${folders[@]}"; do
        [ -f "${folder%/}/mime/$1.xml" ] || continue
        sed -n '/^ *<comment>.*<\/comment>/{s/^ *<comment>\(.*\)<\/comment>.*/name \1/
            s/&lt;/</g; s/&gt;/>/g; s/&quot;/"/g; s/&apos;/'\''/g; s/&amp;/\&/g; p; q}' "${folder%/}/mime/$1.xml"
        return
    done
}

about() {
    echo "type $1"; name "$1"; programs "$1"
}

# Puts a terminal in the place of the first one in a list. What else is in the list stays.
keep_terminal() { # id, list
    local new
    new="$(mktemp "$2.XXXXXX")" || return 1
    { [ ! -e "$2" ] || cat "$2"; } | chosen="$1.desktop" awk '
        !done && /^[ \t]*[A-Za-z0-9_][A-Za-z0-9_.-]*\.desktop(:[A-Za-z0-9-]*)?[ \t]*$/ { print ENVIRON["chosen"]; done = 1; next }
        { print }
        END { if (!done) print ENVIRON["chosen"] }' > "$new" \
        && chmod "$(stat -c %a "$2" 2> /dev/null || echo 644)" "$new" \
        && mv -f "$new" "$2" || { rm -f "$new"; return 1; }
    # It knows a changed list by its size and the minute only, so what it remembers may be from before the change.
    rm -f "${XDG_CACHE_HOME:-$HOME/.cache}/xdg-terminal-exec"
}

# Writes a choice in the person's list, unless that is not to be written or is a link that leads nowhere but to itself.
keep() { # id, type
    local list=mimeapps.list
    [ "$2" != terminal ] || list=xdg-terminals.list
    list="$(realpath -m -- "$config/$list")"
    [ ! -L "$list" ] && { [ ! -e "$list" ] || [ -w "$list" ]; } && mkdir -p "$(dirname "$list")" || return 1
    if [ "$2" = terminal ]; then keep_terminal "$1" "$list"; else gio mime "$2" "$1.desktop" > /dev/null; fi
}

# Names the person's list for this desktop alone that has something for a kind, if there is one.
before() {
    local list=mimeapps.list line="$1=" desktop desktops
    [ "$1" != terminal ] || { list=xdg-terminals.list line=.desktop; }
    IFS=: read -ra desktops <<< "${XDG_CURRENT_DESKTOP:-}"
    for desktop in "${desktops[@],,}"; do
        ! grep -qsF -- "$line" "$config/$desktop-$list" || { echo "before $desktop-$list"; return; }
    done
}

config="${XDG_CONFIG_HOME:-$HOME/.config}"
case "$1" in
of) for type in "${@:2}"; do about "$type"; done ;;
keep)
    # All is written in a process beside this one, which goes on when whoever asked is gone and this one with it.
    failed="$(trap '' HUP INT TERM PIPE; for type in "${@:3}"; do keep "$2" "$type" || echo "$type"; done)"
    for type in "${@:3}"; do
        about "$type"
        if [[ $'\n'"$failed"$'\n' == *$'\n'"$type"$'\n'* ]]; then echo failed; else before "$type"; fi
    done ;;
esac
