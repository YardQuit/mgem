#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Says what Quickshell does not look at in .desktop files, a line for each thing:
#   hide ID     it asks not to be shown on this desktop, or its program is not there
#   terminal ID it is a terminal that can be the usual one
# "entries.sh ids" prints instead the id of each program that can be started, a line each, for completion.
set -uo pipefail
export LC_ALL=C
source "$(dirname "$0")/folders.sh"
# The lines of a .desktop file that are looked at, besides the names of its groups.
keys='OnlyShowIn=|NotShowIn=|TryExec='
aside=""
if [ "${1:-}" = ids ]; then
    keys+='|Exec=|NoDisplay=|Hidden='
else
    keys+='|Categories='
    # Those that are none to choose, such as a server without a window, by the lists of xdg-terminal-exec and MGEM's
    # own.
    aside="$(sed -n 's/^-\(.*\)\.desktop *$/ \1 /p' "${folders[@]/%//xdg-terminal-exec/xdg-terminals.list}" \
        "${folders[@]/%//xdg-terminal-exec/mgem-xdg-terminals.list}" 2> /dev/null)"
fi

# Prints for each folder a line with a byte 1 and its name, and after it the lines that are looked at, each after the
# name of its file and a byte 1.
lines() {
    local folder
    for folder in "${folders[@]}"; do
        folder="${folder%/}/applications"
        [ -d "$folder" ] || continue
        printf '\1%s\n' "$folder"
        # grep prints the name of the file, a zero byte and the line. Each file has a first group, so
        # one without any of the keys is known too: it hides one of the same name in a later folder.
        find -L "$folder" -name '?*.desktop' ! -name $'*[\x01\n]*' -type f -exec grep -ZHE "^(\[|$keys)" {} + 2> /dev/null |
            tr '\0' '\1'
    done
}

# Prints "hide ID", "terminal ID", "start ID" for a program that has a command, and "try ID", a byte 1 and the
# program that has to be there. One program does it all, as a loop of the shell takes long for hundreds of files.
entries() {
    lines | desktops="${XDG_CURRENT_DESKTOP:-}" aside="$aside" awk -F '\1' '
        # Whether this desktop is in a list such as "GNOME;KDE;".
        function listed(list,    n) {
            for (n in desktops)
                if (index(";" list ";", ";" desktops[n] ";"))
                    return 1
            return 0
        }
        BEGIN { split(ENVIRON["desktops"], desktops, ":") }
        $1 == "" { folder = $2; file = ""; next }
        {
            line = substr($0, length($1) + 2)
            if ($1 != file) {
                file = $1
                main = 0
                id = substr(file, length(folder) + 2)
                sub(/\.desktop$/, "", id)
                gsub(/\//, "-", id)
                known = id in seen
                seen[id]
            }
            if (known)
                next
            if (line ~ /^\[/) {
                main = index(line, "[Desktop Entry]") == 1
                next
            }
            if (!main)
                next
            key = substr(line, 1, index(line, "=") - 1)
            value = substr(line, length(key) + 2)
            if (key == "OnlyShowIn" && !listed(value) || key == "NotShowIn" && listed(value) ||
                (key == "NoDisplay" || key == "Hidden") && value == "true")
                print "hide " id
            # xdg-terminal-exec takes no terminal whose file has another name.
            else if (key == "Categories" && index(";" value ";", ";TerminalEmulator;") &&
                !index(ENVIRON["aside"], " " id " ") && id ~ /^[A-Za-z0-9_][A-Za-z0-9_.-]*$/)
                print "terminal " id
            else if (key == "TryExec")
                print "try " id "\1" value
            else if (key == "Exec" && value != "")
                print "start " id
        }'
}

mapfile -t found < <(entries)
declare -A hidden
for entry in "${found[@]}"; do
    case "$entry" in
        "hide "*) hidden[${entry#hide }]=yes ;;
        "try "*)
            id="${entry#try }"
            command -v -- "${id#*$'\x01'}" > /dev/null || hidden[${id%%$'\x01'*}]=yes ;;
    esac
done
if [ "${1:-}" = ids ]; then
    # Completion sorts them itself.
    for entry in "${found[@]}"; do
        case "$entry" in
            "start "*) [ -n "${hidden[${entry#start }]:-}" ] || printf '%s\n' "${entry#start }" ;;
        esac
    done
else
    {
        for id in "${!hidden[@]}"; do printf 'hide %s\n' "$id"; done
        for entry in "${found[@]}"; do
            case "$entry" in "terminal "*) printf '%s\n' "$entry" ;; esac
        done
    } | sort -u
fi
