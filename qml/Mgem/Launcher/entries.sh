#!/usr/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Says what Quickshell does not look at in .desktop files, a line for each thing:
#   hide ID     it asks not to be shown on this desktop, or its program is not there
#   icon PATH   an icon named by its path that is a file. Opening something else could take for ever.
#   terminal ID it is a terminal that can be the usual one
set -uo pipefail
export LC_ALL=C
IFS=: read -ra desktops <<< "${XDG_CURRENT_DESKTOP:-}"
source "$(dirname "$0")/folders.sh"
declare -A seen
# Those that are none to choose, such as a server without a window, by the lists of xdg-terminal-exec and MGEM's own.
aside="$(sed -n 's/^-\(.*\)\.desktop *$/ \1 /p' "${folders[@]/%//xdg-terminal-exec/xdg-terminals.list}" \
    "${folders[@]/%//xdg-terminal-exec/mgem-xdg-terminals.list}" 2> /dev/null)"
# xdg-terminal-exec takes no terminal whose file has another name.
taken='^[A-Za-z0-9_][A-Za-z0-9_.-]*$'

# Whether this desktop is in a list such as "GNOME;KDE;".
listed() {
    local desktop
    for desktop in "${desktops[@]}"; do [[ ";$1;" != *";$desktop;"* ]] || return 0; done
    return 1
}

for folder in "${folders[@]}"; do
    folder="${folder%/}/applications"
    [ -d "$folder" ] || continue
    file=""
    # grep prints the name of the file, a zero byte and the line. Each file has a first group, so
    # one without any of the keys is known too: it hides one of the same name in a later folder.
    while IFS= read -r -d '' path && IFS= read -r line; do
        if [ "$path" != "$file" ]; then
            file="$path" main="" id="${path#"$folder"/}"
            id="${id%.desktop}" id="${id//\//-}"
            known="${seen[$id]:-}" seen[$id]=yes
        fi
        [ -z "$known" ] || continue
        value="${line#*=}"
        case "$line" in
            "[Desktop Entry]"*) main=yes; continue ;;
            "["*) main=""; continue ;;
            OnlyShowIn=*) ! listed "$value" ;;
            NotShowIn=*) listed "$value" ;;
            Icon=/*) [ -z "$main" ] || [ ! -f "$value" ] || echo "icon $value"; false ;;
            Categories=*)
                [ -z "$main" ] || [[ ";$value;" != *";TerminalEmulator;"* || "$aside" == *" $id "* || ! "$id" =~ $taken ]] \
                    || echo "terminal $id"
                false ;;
            TryExec=*) ! command -v -- "$value" > /dev/null ;;
        esac && [ -n "$main" ] && echo "hide $id"
    done < <(find -L "$folder" -name '?*.desktop' ! -name $'*\n*' -type f -exec grep -ZHE '^(\[|OnlyShowIn=|NotShowIn=|TryExec=|Categories=|Icon=/)' {} + 2> /dev/null)
done | sort -u
