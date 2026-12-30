#!/usr/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Gives other programs the look, for ProgramsLook.qml:
#   look.sh DATA STATE GTK ICONS OTHER_GTK OTHER_ICONS [SCHEMA KEY VALUE]...
# Writes the themes GTK and ICONS in the folder DATA, unless they are there. Then it sets the choices, each a key of
# org.gnome.desktop.SCHEMA. An empty value gives back what was there before one was chosen. The themes of earlier looks
# are taken away last, but for these two and the OTHER ones; without a name for those nothing is.
#
# For a theme that is missing it prints "themes" or "icons" and reads its files from standard input: the path of
# each in DATA, a line feed and the text, ended by the character 1E. One that is empty ends the list. The last file is
# index.theme, with which a theme is complete: one without it is written again. One that cannot be written is not
# chosen, and programs keep the one they have.
[ $# -ge 6 ] || exit 2
state=$2 gtk=$3 icons=$4 other_gtk=$5 other_icons=$6
mkdir -p "$1" "$state" && cd "$1" || exit
shift 6

for theme in "themes/$gtk" "icons/$icons"; do
    [ -f "$theme/index.theme" ] && continue
    echo "${theme%%/*}"
    # After a failure the rest of the list is still read, or it would be taken for the next theme's. The paths have only
    # letters, digits and ".", "-", "+", "/".
    awk 'BEGIN { RS = "\036"; PROCINFO["NONFATAL"] = 1 }
        $0 == "" { whole = 1; exit }
        bad { next }
        {
            end = index($0, "\n"); path = substr($0, 1, end - 1); folder = path; sub("/[^/]*$", "", folder)
            if (!(folder in made)) { bad = system("mkdir -p \"" folder "\"") != 0; made[folder] = 1 }
            if (bad) next
            printf "%s", substr($0, end + 1) > path
            # On a full disk only this fails, and close() does not.
            if (fflush(path) != 0) bad = 1
            close(path)
        }
        END { exit bad || !whole }' || echo "cannot write $theme" >&2
done

while [ $# -gt 0 ]; do
    if { [ "$2" = gtk-theme ] && [ ! -f "themes/$3/index.theme" ]; } ||
        { [ "$2" = icon-theme ] && [ ! -f "icons/$3/index.theme" ]; }; then
        :
    elif [ -n "$3" ]; then
        if [ "$2" = document-font-name ]; then
            # A session begun by an mgem-session that did not save this key: save it before it is set.
            if [ -e "$state/interface.before" ] && [ ! -e "$state/$2.chosen" ] &&
                ! grep -q "^$2 " "$state/interface.before"; then
                echo "$2 $(gsettings get "org.gnome.desktop.$1" "$2")" >> "$state/interface.before"
            fi
            : > "$state/$2.chosen"
        fi
        gsettings set "org.gnome.desktop.$1" "$2" "$3" || echo "cannot set $2" >&2
    elif [ -e "$state/$2.chosen" ]; then
        before=$(sed -n "s/^$2 //p" "$state/interface.before")
        gsettings reset "org.gnome.desktop.$1" "$2"
        [ -z "$before" ] || [ "$(gsettings get "org.gnome.desktop.$1" "$2")" = "$before" ] ||
            gsettings set "org.gnome.desktop.$1" "$2" "$before"
        rm "$state/$2.chosen"
    fi
    shift 3
done

[ -n "$other_gtk" ] || exit 0
# Programs still have an earlier theme when the new one could not be written.
used_gtk='' used_icons=''
if [ ! -f "themes/$gtk/index.theme" ] || [ ! -f "icons/$icons/index.theme" ]; then
    used_gtk=$(gsettings get org.gnome.desktop.interface gtk-theme | tr -d "'")
    used_icons=$(gsettings get org.gnome.desktop.interface icon-theme | tr -d "'")
fi
hex='[0-9a-f][0-9a-f][0-9a-f][0-9a-f]'
for old in themes/MGEM-$hex$hex icons/MGEM-$hex$hex; do
    case "$old" in
        "themes/$gtk" | "icons/$icons" | "themes/$other_gtk" | "icons/$other_icons") ;;
        "themes/$used_gtk" | "icons/$used_icons") ;;
        # Incomplete from the start, should this be cut off.
        *) rm -f "$old/index.theme"; rm -rf "$old" ;;
    esac
done
